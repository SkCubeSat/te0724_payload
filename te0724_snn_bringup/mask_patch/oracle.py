"""Generate scores from conv2 spike counts and check frame-crop parity independently."""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image

from evaluate_full_snn import load, quantize, snn
from reference import generate


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    parser.add_argument("--weights", type=Path)
    parser.add_argument("--image", type=Path)
    args = parser.parse_args()
    if bool(args.weights) != bool(args.image):
        parser.error("Provide both weights and image for a trained run")
    generate(args.out, args.weights, args.image)
    if args.weights:
        q = [quantize(a) for a in load(args.weights)]
        head = q[3].reshape(6)
    else:
        head = np.array([-128, 64, -32, 128, -256, 64])
    literal = ", ".join(map(str, head))
    (args.out/"head_parameters.vhd").write_text(f"""package head_parameters is
  type head_array is array(0 to 5) of integer range -32768 to 32767;
  constant head : head_array := ({literal});
end package;
""")
    counts = np.zeros((6,16), dtype=np.int64)
    ticks = 0
    with (args.out/"trace.txt").open() as trace, (args.out/"scores.txt").open("w") as scores:
        for row in trace:
            kind, index, _, fire = map(int, row.split())
            if kind == 2 and fire:
                counts[index//16, index%16] += 1
            if kind == 3:
                ticks += 1
                score = head.astype(np.int64) @ counts
                for n in score:
                    print(f"{int(n) % (1<<40):010X} {int(n>=0)}", file=scores)
    mask = (score >= 0).reshape(4,4)
    if args.weights:
        with Image.open(args.image) as im:
            crop = np.asarray(im.convert("RGB"))[23:27,31:35].copy()
        reference_scores, *_ = snn(crop,q,ticks,256,256)
        np.testing.assert_array_equal(score.reshape(4,4), reference_scores)
    Image.fromarray(mask.astype("uint8")*255).save(args.out/"reference_mask.png")
    print(f"{ticks} ticks; final reference mask (row by row):")
    for row in mask:
        print(" ".join(map(str,row.astype(int))))


if __name__ == "__main__":
    main()
