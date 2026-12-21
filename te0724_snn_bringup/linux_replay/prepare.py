"""Assemble two full-frame cases for Linux and optional U-Boot replay."""
import argparse
import json
import sys
import zlib
from pathlib import Path
import numpy as np
from PIL import Image

kit = Path(__file__).resolve().parent
root = kit.parent
sys.path.insert(0, str(root))
from evaluate_full_snn import load, quantize, snn, index
from full_board.test import inputs, run, Console

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--uboot", action="store_true", help="Also run A-B-A through the stopped U-Boot prompt")
parser.add_argument("--port", default="/dev/ttyUSB1")
args = parser.parse_args()
out = kit/"payload"
out.mkdir(exist_ok=True)
base = int((root/"full_board/base.txt").read_text().strip(),0)
if not (0x40000000 <= base < 0xc0000000 and base%4096==0):
    raise ValueError("Unexpected snn_gpio base")
q = [quantize(w) for w in load(root/"outputs3_conv1_bias/ann_weights.npz")]
a = inputs()
def evaluate(rgb):
    score = snn(rgb,q,10,256,256)[0]
    return rgb.tobytes(), np.packbits(score>=0,axis=1,bitorder='little').tobytes(), score.ravel().tolist()
if evaluate(np.frombuffer(a[0],dtype=np.uint8).reshape(48,64,3))!=a or a[2][1568]!=-1241:
    raise ValueError("Frame 58 or weights differ from the board reference")
paths=index(root/"cnn_nunet_cloud_data/Data/Train_data/4864_4864/valid/image")
for stem, path in paths.items():
    if stem=="58":
        continue
    with Image.open(path) as image:
        rgb=np.array(image.convert('RGB'))
    if rgb.shape!=(48,64,3):
        continue
    b=evaluate(rgb)
    if b[1]!=a[1] and any(b[1]) and min(b[1])<255 and b[2][1568]!=a[2][1568]:
        break
else:
    raise ValueError("No distinct mixed full-frame B found")
manifest={}
for tag,name,case in (("A","58",a),("B",stem,b)):
    data,mask,scores=case
    (out/(tag+".rgb")).write_bytes(data)
    (out/(tag+".mask")).write_bytes(mask)
    (out/(tag+".score")).write_text(str(scores[1568])+"\n")
    manifest[tag]=dict(frame=name, crc32=f"{zlib.crc32(mask):08X}", score1568=scores[1568])
    print(tag,manifest[tag])
(out/"manifest.json").write_text(json.dumps(manifest,indent=2))
(out/"base.txt").write_text(hex(base)+"\n")
if args.uboot:
    import serial
    with serial.Serial(args.port,115200,timeout=0.02,write_timeout=2,exclusive=True) as port:
        bus=Console(port)
        for label,case in (("A1",a),("B",b),("A2",a)):
            run(bus,base,case,1568,kit/(label+".uboot.bin"))
    print("PASS U-Boot full-frame A-B-A")
