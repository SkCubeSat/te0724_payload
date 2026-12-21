"""Build independent patch commands and expected tick-by-tick output records."""
import argparse
from pathlib import Path
import numpy as np
from PIL import Image
from evaluate_full_snn import layer, load, quantize


def generate(out, weights, image):
    if weights is None:
        # Two coincident colours force repeated spikes. A dark frame first
        # tick would not exercise this; include a separate empty fixture.
        rgb = np.zeros((4,4,3), dtype=int)
        rgb[0,0,:2] = 255
        rgb[3,3,2] = 127
        w1 = np.zeros((6,3,3,3), dtype=int)
        w1[0,:2,1,1] = 300
        w1[5,:,1,1] = 150
        b1 = np.zeros(6, dtype=int)
        w2 = np.random.default_rng(58).integers(-350, 351, size=(6,6,3,3))
        ticks = 3
    else:
        w1,b1,w2,_ = map(quantize, load(weights))
        with Image.open(image) as im:
            rgb = np.array(im.convert("RGB"),dtype=int)[23:27,31:35]
        if rgb.shape != (4,4,3):
            raise ValueError("Cannot extract frame 58 crop at y=23, x=31")
        ticks = 10
    out.mkdir(parents=True, exist_ok=True)
    def rom(a):
        return ", ".join(map(str,a.flat))
    (out/"parameters.vhd").write_text(f"""package parameters is
  type rom is array(natural range <>) of integer range -32768 to 32767;
  constant biases : rom(0 to 5) := ({rom(b1)});
  constant weights : rom(0 to 161) := ({rom(w1)});
end package;
""")
    (out/"conv2_parameters.vhd").write_text(f"""package conv2_parameters is
  type rom is array(natural range <>) of integer range -32768 to 32767;
  constant w2 : rom(0 to 323) := ({rom(w2)});
end package;
""")
    v1 = np.zeros((4,4,6), dtype=np.int32)
    v2 = np.zeros_like(v1)
    total1 = np.zeros_like(v1)
    events = writes = 0
    with (out/"commands.txt").open("w") as cmd, (out/"trace.txt").open("w") as trace:
        for t in range(ticks):
            e = ((t+1)*rgb//255 - t*rgb//255)
            if weights is None and t==0:
                e[:] = 0
            print(0,0,0,0,file=cmd)
            for y,x,c in np.argwhere(e):
                print(1,c,y,x,file=cmd)
            print(2,0,0,0,file=cmd)
            s1 = layer(e,v1,w1,b1,256)
            total1 += s1
            verify = v2.copy()
            expected_spikes = layer(s1,verify,w2,None,256)
            actual_spikes = np.zeros_like(v2)
            for iy,ix,ic in np.ndindex(s1.shape):
                for _ in range(s1[iy,ix,ic]):
                    print(1,(iy*4+ix)*6+ic,0,0,file=trace)
                    events += 1
                    for oc,oy,ox in np.ndindex((6,4,4)):
                        ky,kx = iy-oy+1, ix-ox+1
                        if 0 <= ky < 3 and 0 <= kx < 3:
                            n = int(v2[oy,ox,oc])+int(w2[oc,ic,ky,kx])
                            fired = int(n>256)
                            v2[oy,ox,oc] = 0 if fired else max(-32768,n)
                            actual_spikes[oy,ox,oc] += fired
                            print(2,oc*16+oy*4+ox,v2[oy,ox,oc],fired,file=trace)
                            writes += 1
            np.testing.assert_array_equal(v2,verify)
            np.testing.assert_array_equal(actual_spikes,expected_spikes)
            print(3,0,0,0,file=trace)
    print(f"{ticks} ticks, {events} conv1 events, {writes} conv2 writes; "
          f"conv1 addr 5: membrane={v1[1,1,0]}, spikes={total1[1,1,0]}")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("out",type=Path)
    p.add_argument("--weights",type=Path)
    p.add_argument("--image",type=Path)
    args = p.parse_args()
    if bool(args.weights) != bool(args.image):
        p.error("Supply both --weights and --image, or neither for the fixture")
    generate(args.out,args.weights,args.image)
