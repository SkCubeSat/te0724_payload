from pathlib import Path
import sys, zlib
import numpy as np
from PIL import Image
root = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root))
from evaluate_full_snn import load, quantize, snn
d=Path(sys.argv[1])
q=[quantize(w) for w in load(root/'outputs3_conv1_bias/ann_weights.npz')]
for name,path in [('A',root/'linux_replay/payload/A.rgb'),('JPEG',d/'expected.rgb')]:
    rgb=np.frombuffer(path.read_bytes(),np.uint8).reshape(48,64,3).copy()
    scores=snn(rgb,q,10,256,256)[0]
    mask=scores>=0
    packed=np.packbits(mask,axis=1,bitorder='little').tobytes()
    print(f'{name}: cloud={mask.sum()} score={scores.ravel()[1568]} CRC32={zlib.crc32(packed):08X}')
    if name=='A':
        if zlib.crc32(packed)!=0x642b41df or scores.ravel()[1568]!=-1241:
            raise ValueError("Frame 58 reference mismatch")
    else:
        (d/'expected.mask').write_bytes(packed)
        Image.fromarray(rgb).save(d/'decoded.png')
        Image.fromarray(mask.astype('uint8')*255).save(d/'expected.png')
