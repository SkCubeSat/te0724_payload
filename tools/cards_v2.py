#!/usr/bin/env python3
"""Offline TE0724 SD copier for Arch Linux. No QSPI access."""
import argparse, os, json, stat, subprocess, shutil, hashlib, fcntl, struct, sys, time
from pathlib import Path
CHUNK=4*1024*1024
def require(ok,msg):
    if not ok: raise ValueError(msg)
def table():
    subprocess.run(['udevadm','settle'],check=True)
    return json.loads(subprocess.check_output(['lsblk','-bJ','--tree','-o','NAME,PATH,TYPE,SIZE,MODEL,SERIAL,TRAN,RM,RO,LOG-SEC,FSTYPE,PTTYPE,MOUNTPOINTS,MAJ:MIN']))['blockdevices']
def is_card(d):
    if d['type']!='disk':return False
    t=Path('/sys/class/block')/Path(d['path']).name/'device/type'
    return (d['tran']=='usb' and bool(d['rm'])) or (t.exists() and t.read_text().strip()=='SD')
def pick():
    cards=[d for d in table() if is_card(d) and d['size']]
    require(len(cards)==1,'Connect exactly one removable USB card or native SD. Disconnect other removable drives.')
    d=cards[0]
    print(d['path'],d['model'],d['serial'],d['size'],'bytes',d['pttype'],flush=True)
    require(d['log-sec']==512,'Only 512-byte logical sectors supported')
    children=d.get('children') or []
    disk=Path('/sys/class/block')/Path(d['path']).name
    numbers={p.name:int((p/'partition').read_text()) for p in disk.iterdir() if (p/'partition').is_file()}
    seen={Path(p['path']).name for p in children}
    require(seen==set(numbers) and len(seen)==len(children),
            f'Device tree mismatch: lsblk={sorted(seen)}, sysfs={sorted(numbers)}. Refusing to proceed.')
    children.sort(key=lambda p:numbers[Path(p['path']).name])
    d['children']=children
    d['partition_numbers']=sorted(numbers.values())
    for node in [d]+children:
        if node!=d:print(' ',node['path'],node['fstype'],node['size'],node['mountpoints'])
        require(node==d or (node['type']=='part' and not node.get('children')),'Unexpected child device')
        require(not any(node.get('mountpoints') or []),'Unmount first. In KDE use Unmount, or udisksctl unmount -b '+node['path']+' for each mounted partition.')
        require(not any((Path('/sys/class/block')/Path(node['path']).name/'holders').iterdir()),'In-use block device')
    return d
def open_card(d,write=False):
    fd=os.open(d['path'],(os.O_RDWR if write else os.O_RDONLY)|os.O_EXCL|os.O_NOFOLLOW)
    st=os.fstat(fd)
    require(stat.S_ISBLK(st.st_mode) and '%d:%d'%(os.major(st.st_rdev),os.minor(st.st_rdev))==d['maj:min'],'Device changed')
    require(os.lseek(fd,0,2)==d['size'],'Card size changed')
    os.lseek(fd,0,0)
    return os.fdopen(fd,'r+b' if write else 'rb',buffering=0)
def geometry(d,mbr):
    parts=d.get('children',[])
    require(d.get('partition_numbers',[1,2])==[1,2],'Expected partitions 1 and 2')
    require(len(parts)==2 and [p['fstype'] for p in parts]==['vfat','ext4'],'Expected FAT p1 and ext4 p2 only')
    require(mbr[510:512]==b'\x55\xaa','Missing partition signature')
    if d['pttype']=='gpt':
        return d['size']
    require(d['pttype']=='dos','Expected DOS/MBR or GPT')
    rows=[struct.unpack_from('<B3xB3xII',mbr,446+16*i) for i in range(4)]
    last=1
    for i,(_,kind,start,count) in enumerate(rows[:2]):
        require(kind in ((1,4,6,11,12,14) if i==0 else (131,)) and start>=last and count>0,'Unexpected MBR layout')
        require(count*512==parts[i]['size'],'Kernel partition size disagrees with MBR')
        last=start+count
    require(not any(row[1:]!=(0,0,0) for row in rows[2:]) and last*512<=d['size'],'Invalid last sector')
    return last*512
def transfer(src,n,dst=None):
    h=hashlib.sha256(); start=time.monotonic();done=0;last=start
    while done<n:
        b=src.read(min(n-done,CHUNK))
        require(b,'Short read')
        h.update(b)
        if dst is not None:
            view=memoryview(b)
            while view:
                w=dst.write(view)
                require(w,'Short write')
                view=view[w:]
        done+=len(b)
        if time.monotonic()-last>3 or done==n:
            print(f'{done/n:5.1%}  {done/1048576:.1f} MiB  {time.monotonic()-start:.1f}s',flush=True)
            last=time.monotonic()
    return h.hexdigest()
def capture(d,img,meta):
    require(not img.exists() and not meta.exists(),'Use a new release directory. Existing image will not be overwritten.')
    with open_card(d) as src:
        n=geometry(d,os.pread(src.fileno(),512,0))
        print('Required card bytes:',n,'(GPT requires exact size)' if d['pttype']=='gpt' else '')
        require(shutil.disk_usage('.').free>n+134217728,'Not enough free space on host')
        require(input('Confirm this is the powered-down master. Type CAPTURE: ')=='CAPTURE','Cancelled')
        with img.open('xb') as f:
            digest=transfer(src,n,f)
            f.flush();os.fsync(f.fileno())
    with img.open('rb') as f:require(transfer(f,n)==digest,'Image verification failed')
    with meta.open('x') as f:
        json.dump(dict(bytes=n,sha256=digest,table=d['pttype'],source_size=d['size']),f,indent=2)
    print('CAPTURE VERIFIED',digest,'Remove and set aside the original now.')
def target_ok(d,m,head,tail,master):
    n=m['bytes']
    require(d['size']>=n and (m['table']=='dos' or d['size']==n),'Card too small or GPT size mismatch')
    require(not d['ro'],'Write protected')
    require(head[:512]!=master[:512],'Matching partition sector. Protecting original or existing clone. Use verify.')
    require(d['pttype'] in (None,'dos','') and head[512:520]!=b'EFI PART' and tail[:8]!=b'EFI PART','Use a blank or factory MBR card, not a GPT target')
    require(not any(x['fstype']=='ext4' for x in d.get('children',[])),'Existing Linux card protected. Use a fresh target.')
def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode',choices=['capture','write','verify'])
    parser.add_argument('role',nargs='?',choices=['engineering','flight','spare'])
    a=parser.parse_args()
    require(os.geteuid()==0,'Run via sudo')
    os.umask(0o077)
    d=pick()
    img=Path('payload.img');meta=Path('payload.json')
    if a.mode=='capture':return capture(d,img,meta)
    require(a.role,'Provide engineering, flight or spare')
    m=json.loads(meta.read_text());n=m['bytes']
    require(n==img.stat().st_size and 0<n<=d['size'] and m['table'] in ['gpt','dos'],'Image or capacity mismatch')
    with img.open('rb') as f,open_card(d,a.mode=='write') as card:
        if a.mode=='write':
            fd=card.fileno()
            target_ok(d,m,os.pread(fd,1024,0),os.pread(fd,512,d['size']-512),os.pread(f.fileno(),512,0))
            print('Checking image before erase...')
            require(transfer(f,n)==m['sha256'],'Image damaged')
            f.seek(0)
            prompt='ERASE '+d['path']+' '+a.role
            require(input('ALL TARGET DATA WILL BE LOST. Type '+prompt+': ')==prompt,'Cancelled')
            print('Writing',a.role)
            require(transfer(f,n,card)==m['sha256'],'Image changed while writing')
            os.fsync(fd)
            fcntl.ioctl(fd,0x1261,0) # Linux BLKFLSBUF (x86_64)
            card.seek(0)
        print('Reading card back...')
        require(transfer(card,n)==m['sha256'],'Readback mismatch. Quarantine this card.')
    record=dict(utc=time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime()),role=a.role,mode=a.mode,
                device=d['path'],capacity=d['size'],bytes=n,sha256=m['sha256'])
    with open('deployment.jsonl','a') as log: print(json.dumps(record),file=log)
    print('VERIFIED',a.role,m['sha256'],'Remove card before inserting another.')
if __name__=='__main__':
    try:main()
    except (OSError,ValueError,KeyError,subprocess.CalledProcessError,KeyboardInterrupt,EOFError) as e:
        sys.exit('STOP: '+str(e)+(' No verified write. Do not boot an interrupted write.' if 'write' in sys.argv else ' Read-only card operation.'))
