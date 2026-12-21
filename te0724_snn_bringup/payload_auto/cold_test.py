"""Run before power-up using a USB UART adapter that remains enumerated."""
import argparse, os, time, fcntl, tty, termios, sys, select
from pathlib import Path
kit=Path(__file__).resolve().parent
sys.path.insert(0,str(kit.parent/'uart_snn'))
from send import transfer

def wait(fd,seconds):
    end=time.monotonic()+seconds
    data=b''
    ok=False
    while time.monotonic()<end:
        if not select.select([fd],[],[],max(0,end-time.monotonic()))[0]:break
        b=os.read(fd,1)
        if not b:raise SystemExit('UART disconnected')
        data=(data+b)[-1024:]
        if b!=b'\n':continue
        line=data.strip()
        print(line.decode(errors='replace'),flush=True)
        data=b''
        if line==b'SNN_FPGA_OK':ok=True
        if line in (b'SNN_READ_FAILED',b'SNN_FPGA_FAILED',b'SNN_SIZE_FAILED'):
            raise SystemExit('FPGA startup failed. No transmission.')
        if line==b'PAYLOAD_READY':
            if not ok:raise SystemExit('No preceding SNN_FPGA_OK. No transmission.')
            return
    raise SystemExit('No complete boot sequence in time. No transmission.')
if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('--port',default='/dev/ttyUSB1')
    a=p.parse_args()
    fd=os.open(a.port,os.O_RDWR|os.O_NOCTTY)
    try:
        fcntl.flock(fd,fcntl.LOCK_EX|fcntl.LOCK_NB)
        tty.setraw(fd)
        t=termios.tcgetattr(fd)
        t[2]=(t[2]&~termios.CRTSCTS)|termios.CLOCAL|termios.CREAD
        t[4]=t[5]=termios.B115200
        termios.tcsetattr(fd,termios.TCSAFLUSH,t)
        print('Power on now. Listening for up to 180 seconds.',flush=True)
        wait(fd,180)
        d=kit/'out'
        i=int(time.time())
        mask=transfer(fd,(d/'input.jpg').read_bytes(),i,(d/'expected.mask').read_bytes())
        (d/f'cold-{i}.mask').write_bytes(mask)
        print('PASS cold boot + UART camera regression',i)
    finally:os.close(fd)
