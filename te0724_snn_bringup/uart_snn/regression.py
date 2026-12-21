import os, tempfile, pty, subprocess
from pathlib import Path
from send import read,write,line,transfer,zlib
with tempfile.TemporaryDirectory() as tmp:
    d=Path(tmp)
    ref=bytes(range(192))*2
    jpg=b'\xff\xd8'+bytes(range(256))*60+b'\xff\xd9'
    (d/'ref').write_bytes(ref)
    w=d/'snn_infer'
    w.write_text('#!/bin/sh\nif [ "$1" = decode ]; then cp "$2" "$3"; else cp ref "$3"; fi\n')
    w.chmod(0o755)
    fd,slave=pty.openpty()
    p=subprocess.Popen([str(Path('out/host').resolve()),os.ttyname(slave)],cwd=d)
    try:
        assert line(fd)=='PAYLOAD_READY'
        write(fd,b'SEND 1 6 00000000\r\n')
        assert line(fd)=='READY'
        write(fd,b'abcdef')
        assert line(fd)=='RX_FAIL 1 CRC'
        write(fd,f'SEND 2 6 {zlib.crc32(b"abcdef"):08X}\n'.encode())
        assert line(fd)=='READY'
        write(fd,b'abcdef')
        assert [line(fd) for _ in range(3)]==['RX_OK 2','PROCESSING 2','PROCESS_FAIL 2 FORMAT']
        for i,eol in enumerate([b'\r\n',b'\n',b'\r'],3):
            transfer(fd,jpg,i,ref,eol)
            assert (d/f'data/inbox/frame_{i}.jpg').read_bytes()==jpg
        write(fd,b'SEND 3 6 00000000\r\n')
        assert line(fd)=='ERR 3 DUPLICATE'
        print('PASS virtual UART with mock inference')
    finally:
        p.terminate()
        p.wait()
