"""Linux USB-UART client. Needs only Python 3."""
import argparse, fcntl, os, select, termios, time, tty, zlib
from pathlib import Path

def read(fd,n,timeout=15):
    until=time.monotonic()+timeout
    data=bytearray()
    while len(data)<n:
        if not select.select([fd],[],[],max(0,until-time.monotonic()))[0]:
            raise TimeoutError(bytes(data[:80]))
        part=os.read(fd,n-len(data))
        if not part: raise EOFError
        data.extend(part)
    return bytes(data)

def line(fd):
    data=b''
    while len(data)<512:
        b=read(fd,1)
        if b==b'\n':
            msg=data.rstrip(b'\r').decode()
            print('<',msg,flush=True)
            return msg
        data+=b
    raise ValueError('Overlong response')

def write(fd,b):
    while b:
        n=os.write(fd,b[:4096])
        if not n: raise EOFError
        b=b[n:]

def transfer(fd,jpg,i,ref,eol=b'\r\n'):
    if not 0<len(jpg)<=8388608 or len(ref)!=384: raise ValueError('Invalid sizes')
    def cmd(s): write(fd,s.encode()+eol)
    def expect(s):
        got=line(fd)
        if got!=s: raise ValueError(f'Expected {s}, got {got}')
    cmd('PING')
    expect('PONG')
    cmd('STATUS')
    expect('IDLE')
    cmd(f'SEND {i} {len(jpg)} {zlib.crc32(jpg):08X}')
    expect('READY')
    print(f'Sending {len(jpg)} bytes, wire time at least {len(jpg)/11520:.1f} s',flush=True)
    write(fd,jpg)
    expect(f'RX_OK {i}')
    expect(f'PROCESSING {i}')
    expect(f'RESULT_READY {i}')
    cmd(f'GET_RESULT_INFO {i}')
    info=line(fd).split()
    if len(info)!=5 or info[:4]!=['RESULT_INFO',str(i),'READY','384']:
        raise ValueError(info)
    cmd(f'GET_RESULT {i}')
    expect(f'RESULT_READY {i} 384 {info[-1]}')
    cmd('READY')
    mask=read(fd,384)
    if zlib.crc32(mask)!=int(info[-1],16): raise ValueError('Transport CRC mismatch')
    cmd(f'RESULT_RX_OK {i}')
    expect('IDLE')
    if mask!=ref: raise ValueError('Transport OK but output differs from Python')
    print(f'PASS UART JPEG -> 384 bytes CRC32={info[-1]} cloud={sum(bin(x).count("1") for x in mask)}/3072')
    return mask

if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('--port',default='/dev/ttyUSB1')
    p.add_argument('--id',type=int,default=int(time.time()))
    a=p.parse_args()
    if not 1<=a.id<=0xffffffff: p.error('id out of range')
    d=Path(__file__).resolve().parent/'out'
    fd=os.open(a.port,os.O_RDWR|os.O_NOCTTY)
    try:
        fcntl.flock(fd,fcntl.LOCK_EX|fcntl.LOCK_NB)
        tty.setraw(fd)
        t=termios.tcgetattr(fd)
        t[2]=(t[2]&~termios.CRTSCTS)|termios.CLOCAL|termios.CREAD
        t[4]=t[5]=termios.B115200
        termios.tcsetattr(fd,termios.TCSAFLUSH,t)
        m=transfer(fd,(d/'input.jpg').read_bytes(),a.id,(d/'expected.mask').read_bytes())
        (d/f'{a.id}.mask').write_bytes(m)
    finally: os.close(fd)
