"""Generate one patch experiment in a separate output directory."""
import argparse
from pathlib import Path
import numpy as np
from PIL import Image

p = argparse.ArgumentParser(description=__doc__)
p.add_argument("case", choices=["bias", "corner", "frame"])
p.add_argument("out", type=Path)
p.add_argument("--weights", type=Path)
p.add_argument("--image", type=Path)
a = p.parse_args()
a.out.mkdir(parents=True, exist_ok=True)
b = np.array([37, 34, 34, 27, -29, 34])
w = np.zeros((6, 3, 3, 3), dtype=int)
patch = np.zeros((4, 4, 3), dtype=int)
ticks = 2
if a.case == "corner":
    ticks = 1
    b[:] = 0
    for oc in range(6):
        w[oc, 0] = 10 * oc + np.arange(1, 10).reshape(3, 3)
    patch[0, 0, 0] = 255
elif a.case == "frame":
    if not (a.weights and a.image):
        p.error("frame requires --weights and --image")
    def quantize(x):
        if not np.isfinite(x).all():
            raise ValueError("Nonfinite parameter")
        return np.clip(np.rint(x.astype(float)*256), -32768, 32767).astype(int)
    with np.load(a.weights) as data:
        w = quantize(data["conv1.weight"])
        b = quantize(data["conv1.bias"])
    if w.shape != (6,3,3,3) or b.shape != (6,):
        p.error("Expected conv1 weights (6,3,3,3) and six biases")
    with Image.open(a.image) as im:
        patch = np.asarray(im.convert("RGB"), dtype=int)[23:27,31:35].copy()
    if patch.shape != (4,4,3):
        p.error("Image too small for the frame 58 crop")
    ticks = 10

def literal(values):
    return ", ".join(str(v) for v in values.flat)

(a.out/"parameters.vhd").write_text(f"""package parameters is
  type rom is array(natural range <>) of integer range -32768 to 32767;
  constant biases : rom(0 to 5) := ({literal(b)});
  constant weights : rom(0 to 161) := ({literal(w)});
end package;
""")
v = [0]*96
spikes = [0]*96
writes = 0
with (a.out/"commands.txt").open("w") as commands, (a.out/"expected.txt").open("w") as expected:
    def command(bias, c, y, x, updates):
        global writes
        print(int(bias), c, y, x, len(updates), file=commands)
        for addr, delta in sorted(updates):
            total = v[addr] + int(delta)
            fire = int(total > 256)
            v[addr] = 0 if fire else max(-32768, total)
            spikes[addr] += fire
            print(addr, v[addr], fire, file=expected)
            writes += 1
    for t in range(ticks):
        command(True, 0, 0, 0, [(n, b[n//16]) for n in range(96)])
        for y, x, c in np.ndindex(patch.shape):
            intensity = patch[y,x,c]
            if (t+1)*intensity//255 == t*intensity//255:
                continue
            updates = []
            for oc, ky, kx in np.ndindex((6,3,3)):
                oy, ox = y + 1 - ky, x + 1 - kx
                if 0 <= oy < 4 and 0 <= ox < 4:
                    updates.append((16*oc + 4*oy + ox, w[oc,c,ky,kx]))
            command(False, c, y, x, updates)
print(f"{writes} expected writes; address 5: membrane={v[5]}, spikes={spikes[5]}")
