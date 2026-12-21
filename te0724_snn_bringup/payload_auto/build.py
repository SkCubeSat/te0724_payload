"""Package existing ARM executables without recompiling them."""
from pathlib import Path
import hashlib, tarfile, zlib, shutil
here=Path(__file__).resolve().parent
base=here.parent
out=here/'out'
out.mkdir(exist_ok=True)
def sha(b):return hashlib.sha256(b).hexdigest()
def require(ok,msg):
    if not ok:raise SystemExit(msg)
bit='snn-14bc44a6d595.bin'
bits=[p for p in base.glob('snn-stage.*/snn.bit.bin') if p.stat().st_size==956832 and sha(p.read_bytes()).startswith('14bc44a6d595')]
if bits: digest=sha(bits[0].read_bytes())
else:
    print('No local FPGA binary. Installer will record the board copy after checking size and hash prefix.')
    digest='board'
checks=[]
with tarfile.open(base/'uart_snn/out/uart-test.tar.gz') as t:
    for name in ['uart-snn','snn_infer','input.jpg','expected.rgb','expected.mask']:
        b=t.extractfile(name).read()
        if name in ('uart-snn','snn_infer'):
            require(b[:6]==b'\x7fELF\x01\x01' and b[18:20]==b'\x28\x00',name+' must be 32-bit little endian ARM')
        elif name=='input.jpg':
            require(len(b)==177533 and b[:2]==b'\xff\xd8','Use your passing camera archive')
        else:
            require((len(b),zlib.crc32(b))=={'expected.mask':(384,0xbf7d29e7),'expected.rgb':(9216,0xbb62cb2b)}[name],'Wrong reference '+name)
        (out/name).write_bytes(b)
        checks.append(sha(b)+'  '+name)
for name in ('start.sh','original.env','auto.env','snn.conf','manage.sh'):
    shutil.copyfile(here/name,out/name)
    checks.append(sha((out/name).read_bytes())+'  '+name)
(out/'checksums').write_text('\n'.join(checks)+'\n')
(out/'bit.sha').write_text(digest+'\n')
with tarfile.open(here/'auto.tar.gz','w:gz') as t:
    for name in [x.split('  ')[1] for x in checks]+['checksums','bit.sha']:
        t.add(out/name,arcname=name)
print('Ready:',here/'auto.tar.gz')
