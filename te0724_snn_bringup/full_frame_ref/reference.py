"""Generate and compare ten-tick, row-major SNN reference masks."""
import argparse
import hashlib
import json
import sys
import tempfile
import zlib
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
from evaluate_full_snn import load, quantize, snn

SHAPE = (48, 64)


def generate(image, weights, out, verify58):
    if out.exists():
        raise ValueError(f"Output already exists at {out}; choose a new --out directory.")
    with Image.open(image) as im:
        rgb = np.array(im.convert("RGB"))
    if rgb.shape != (*SHAPE, 3):
        raise ValueError(f"Expected 48 rows, 64 columns, 3 channels; got {rgb.shape}.")
    q = [quantize(w) for w in load(weights)]
    scores, membrane, spikes, _ = snn(rgb, q, 10, 256, 256)
    if verify58:
        check = (int(membrane[24,32,0]), int(spikes[24,32,0]))
        if check != (38, 1):
            raise ValueError(f"Frame 58 conv1 checkpoint {check} differs from (38, 1).")
        crop_scores = snn(rgb[23:27,31:35], q, 10, 256, 256)[0]
        if (crop_scores >= 0).any() or int(crop_scores.flat[5]) != -1140:
            raise ValueError("Isolated frame A regression differs from mask=0000, score5=FFFFFFFB8C.")
    mask = scores >= 0
    packed = np.packbits(mask, axis=1, bitorder="little").tobytes()
    report = dict(image=str(image), weights=str(weights), weights_sha256=hashlib.sha256(weights.read_bytes()).hexdigest(),
                  width=64, height=48, ticks=10, thresholds=[256,256], cloud_pixels=int(mask.sum()),
                  packed_bytes=len(packed), bit_order="LSB first within each row", crc32=f"{zlib.crc32(packed):08X}")
    out.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=out.parent) as temp:
        dest = Path(temp)/"reference"
        dest.mkdir()
        (dest/"rgb.bin").write_bytes(rgb.tobytes())
        (dest/"mask.bin").write_bytes(packed)
        Image.fromarray(mask.astype(np.uint8)*255).save(dest/"mask.png")
        np.savetxt(dest/"scores.txt", scores, fmt="%d")
        (dest/"manifest.json").write_text(json.dumps(report, indent=2)+"\n")
        dest.rename(out)
    print(f"{out}: {report['cloud_pixels']}/3072 cloud, 384 bytes, CRC32 {report['crc32']}")


def compare(ref, actual):
    expected = (ref/"mask.bin").read_bytes()
    observed = actual.read_bytes()
    if len(expected) != 384 or len(observed) != 384:
        raise ValueError(f"Expected two 384-byte masks; got {len(expected)} and {len(observed)}.")
    delta = np.bitwise_xor(np.frombuffer(expected,np.uint8), np.frombuffer(observed,np.uint8))
    errors = np.argwhere(np.unpackbits(delta,bitorder="little").reshape(SHAPE))
    if len(errors):
        y,x = map(int,errors[0])
        i, bit = y*8+x//8, x%8
        raise ValueError(f"{len(errors)} mismatched pixels. First at row={y} col={x}: "
                         f"expected={(expected[i]>>bit)&1} actual={(observed[i]>>bit)&1}.")
    print(f"PASS full mask: 3072/3072 pixels, CRC32 {zlib.crc32(observed):08X}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    cmd = parser.add_subparsers(dest="action", required=True)
    gen = cmd.add_parser("generate")
    gen.add_argument("--image", type=Path)
    gen.add_argument("--weights", type=Path, default=ROOT/"outputs3_conv1_bias/ann_weights.npz")
    gen.add_argument("--out", type=Path, required=True)
    cmp = cmd.add_parser("compare")
    cmp.add_argument("--ref", type=Path, required=True)
    cmp.add_argument("--actual", type=Path, required=True)
    args = parser.parse_args()
    if args.action == "generate":
        default_image = ROOT/"cnn_nunet_cloud_data/Data/Train_data/4864_4864/valid/image/58.png"
        generate(args.image or default_image, args.weights, args.out, args.image is None)
    else:
        compare(args.ref, args.actual)
