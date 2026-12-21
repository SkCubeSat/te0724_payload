"""Build independent XSim runs using the project fixed-point Python reference."""
import argparse
import shutil
import subprocess
import sys
import tempfile
import zlib
from pathlib import Path

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(ROOT))
from evaluate_full_snn import load, quantize, snn

A = ROOT/"mask_patch/runs/frame"
B = ROOT/"mask_patch/runs/crop_b"
REF = ROOT/"full_frame_runs/frame58"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def packed(scores):
    return np.packbits(scores.reshape(-1) >= 0, bitorder="little").tobytes()


def packages(out, q):
    w1, b1, w2, head = q
    defs = {"parameters": [("biases", b1), ("weights", w1)],
            "conv2_parameters": [("w2", w2)], "head_parameters": [("head", head)]}
    files = []
    for name, arrays in defs.items():
        path = out/(name+".vhd")
        with path.open("w") as f:
            print(f"package {name} is", file=f)
            print(f"  type {name}_array is array(natural range <>) of integer range -32768 to 32767;", file=f)
            for key, arr in arrays:
                literal = ", ".join(str(int(v)) for v in arr.flat)
                print(f"  constant {key} : {name}_array(0 to {arr.size-1}) := ({literal});", file=f)
            print("end package;", file=f)
        files.append(path)
    return files


def cases(mode):
    rgb = np.frombuffer((REF/"rgb.bin").read_bytes(),np.uint8).reshape(48,64,3)
    if mode == "frame":
        yield "frame58", rgb
        return
    corner = np.zeros((4,4,3),np.uint8)
    corner[0,0,0] = 26  # exactly one event across ten ticks
    yield "corner", corner
    with Image.open(B/"crop.png") as img:
        b = np.array(img.convert("RGB"))
    a = rgb[23:27,31:35]
    yield "A", a
    yield "B", b
    yield "A", a


def validate(name, rgb, scores):
    mask = packed(scores)
    if name == "frame58":
        require(np.array_equal(scores,np.loadtxt(REF/"scores.txt",dtype=np.int64)),
                "Full scores differ from reference. Check weights, image and evaluator.")
        require(mask == (REF/"mask.bin").read_bytes() and zlib.crc32(mask)==0x642B41DF
                and int((scores>=0).sum())==1070, "Frame 58 mask or CRC differs")
    if name in ("A","B"):
        expected = (86,0,-1140) if name=="A" else (238,0x3331,265)
        lines = []
        image = rgb.astype(np.int64)
        for tick in range(10):
            lines.append((0,0,0,0))
            events = (tick+1)*image//255 - tick*image//255
            lines.extend((1,int(c),int(y),int(x)) for y,x,c in np.argwhere(events))
            lines.append((2,0,0,0))
        folder = A if name=="A" else B
        require(lines==[tuple(map(int,line.split())) for line in (folder/"commands.txt").read_text().splitlines()],
                f"{name} event stream differs from the board run")
        require((len(lines),int.from_bytes(mask,"little"),int(scores.flat[5]))==expected,
                f"{name} regression differs from board run")
    return mask


def prepare(mode, out, q):
    jobs = list(cases(mode))
    masks = []
    h,w = jobs[0][1].shape[:2]
    with (out/"vectors.txt").open("w") as f:
        print(len(jobs),file=f)
        for name, rgb in jobs:
            require(rgb.shape==(h,w,3), "Unexpected RGB dimensions")
            scores = snn(rgb,q,10,256,256)[0]
            mask = validate(name,rgb,scores)
            masks.append(mask)
            # Each input event affects 2 or 3 rows, 2 or 3 columns and six channels.
            rows,cols = np.full(h,3),np.full(w,3)
            rows[[0,-1]]=2
            cols[[0,-1]]=2
            occurrences = (10*rgb.astype(np.int64)//255).sum(axis=2)
            writes = int((occurrences*np.outer(rows,cols)*6).sum())
            if name=="corner":
                require(writes==24, "Corner count mismatch")
            print(writes,file=f)
            for v in rgb.flat:
                print(int(v),file=f)
            for v in scores.flat:
                print(f"{int(v) % (1<<40):010X}",file=f)
            print(f"Prepared {name}: scores={scores.size} RGB writes={writes} CRC32={zlib.crc32(mask):08X}",flush=True)
    return w,h,b"".join(masks)


def run(mode, check_only):
    q = [quantize(w) for w in load(ROOT/"outputs3_conv1_bias/ann_weights.npz")]
    out = Path(tempfile.mkdtemp(prefix=mode+"_",dir=HERE))
    print(f"Run directory: {out}",flush=True)
    w,h,masks = prepare(mode,out,q)
    files = packages(out,q)+[ROOT/"patch_lab/if_update.vhd",HERE/"snn_ram.vhd",HERE/"frame_engine.vhd",HERE/"tb_frame.vhd"]
    # Fix dimensions at elaboration without simulator-specific generic overrides.
    top = out/"sim_top.vhd"
    top.write_text(f"""entity sim_top is end entity;
architecture sim of sim_top is
begin
  test: entity work.tb_frame generic map (width => {w}, height => {h});
end architecture;
""")
    files.append(top)
    if check_only:
        print("PASS Python inputs only")
        return
    for tool in ("xvhdl","xelab","xsim"):
        require(shutil.which(tool),f"Missing {tool}. Source Vivado settings64.sh.")
    subprocess.run(["xvhdl","--2008","--work","work",*files],cwd=out,check=True)
    subprocess.run(["xelab","-L","xpm","work.sim_top",
                    "-s","frame_sim"],cwd=out,check=True)
    subprocess.run(["xsim","frame_sim","-runall","-log","frame.log"],cwd=out,check=True)
    require("PASS RTL score checks" in (out/"frame.log").read_text(),"Simulation did not finish its checks")
    actual = bytes.fromhex((out/"actual.txt").read_text())
    (out/"rtl_mask.bin").write_bytes(actual)
    require(len(actual)==len(masks),"Unexpected number of mask bytes")
    for i,(got,expected) in enumerate(zip(actual,masks)):
        require(got==expected,f"Byte {i}: expected {expected:02X}, got {got:02X}")
    if mode=="frame":
        print(f"PASS frame58: 3072 scores, 384 bytes, 1070 cloud pixels, CRC32 {zlib.crc32(actual):08X}")
    else:
        print("PASS corner + A-B-A scores and masks")


if __name__=="__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode",choices=["small","frame","all"])
    parser.add_argument("--check-only",action="store_true")
    args = parser.parse_args()
    for test in (["small","frame"] if args.mode=="all" else [args.mode]):
        run(test,args.check_only)
