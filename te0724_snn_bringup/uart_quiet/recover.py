"""Fetch one saved mask from the original camera run after the quiet reboot."""
import argparse,fcntl,os,sys,termios,tty,zlib
from pathlib import Path
base=Path(__file__).resolve().parents[1]/'uart_snn'
sys.path.insert(0,str(base))
from send import line,read,write

def fetch(fd,i,expected):
    def cmd(s):write(fd,(s+'\r\n').encode())
    def expect(s):
        if line(fd)!=s:raise RuntimeError('Unexpected response. Stop and inspect UART.')
    cmd('PING')
    expect('PONG')
    cmd('STATUS')
    if line(fd) not in ('IDLE',f'RESULT_READY {i}'):raise RuntimeError('Other job pending')
    cmd(f'GET_RESULT_INFO {i}')
    expect(f'RESULT_INFO {i} READY 384 BF7D29E7')
    cmd(f'GET_RESULT {i}')
    expect(f'RESULT_READY {i} 384 BF7D29E7')
    cmd('READY')
    mask=read(fd,384)
    if mask!=expected or zlib.crc32(mask)!=0xbf7d29e7:raise RuntimeError('Bad mask, ACK withheld')
    cmd(f'RESULT_RX_OK {i}')
    expect('IDLE')
    return mask

if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('--port',default='/dev/ttyUSB1')
    a=p.parse_args()
    i=1797047532
    expected=(base/'out/expected.mask').read_bytes()
    if len(expected)!=384 or zlib.crc32(expected)!=0xbf7d29e7:sys.exit('Wrong local camera reference')
    fd=os.open(a.port,os.O_RDWR|os.O_NOCTTY)
    try:
        fcntl.flock(fd,fcntl.LOCK_EX|fcntl.LOCK_NB)
        tty.setraw(fd)
        t=termios.tcgetattr(fd)
        t[2]=(t[2]&~termios.CRTSCTS)|termios.CLOCAL|termios.CREAD
        t[4]=t[5]=termios.B115200
        termios.tcsetattr(fd,termios.TCSAFLUSH,t)
        mask=fetch(fd,i,expected)
        (base/f'out/{i}.recovered.mask').write_bytes(mask)
        print('PASS recovered',i,'CRC32 BF7D29E7')
    finally:os.close(fd)
