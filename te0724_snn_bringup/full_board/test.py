"""Run frame 58 over the existing U-Boot/AXI GPIO path."""
import argparse
import time
import sys
import zlib
from pathlib import Path

KIT = Path(__file__).resolve().parent
ROOT = KIT.parent
sys.path.insert(0, str(ROOT/"ps_replay"))
from board_test import Console


def inputs():
    ref = ROOT/"full_frame_runs/frame58"
    rgb = (ref/"rgb.bin").read_bytes()
    mask = (ref/"mask.bin").read_bytes()
    scores = [int(v) for v in (ref/"scores.txt").read_text().split()]
    if len(rgb)!=9216 or len(scores)!=3072 or len(mask)!=384 or zlib.crc32(mask)!=0x642B41DF:
        raise ValueError("Frame 58 reference length or CRC mismatch")
    for i, score in enumerate(scores):
        if ((mask[i//8] >> (i%8)) & 1) != (score >= 0):
            raise ValueError(f"Score disagrees with mask at pixel {i}")
    return rgb, mask, scores


def load_words(rgb):
    for i in range(3072):
        yield ((1+i%2)<<28) | int.from_bytes(rgb[3*i:3*i+3], "little")


def run(bus, base, vectors, pixel, output):
    rgb, expected, scores = vectors
    def send(word):
        bus.write(base, word)

    def read():
        return bus.read(base+8)

    def page(word):
        send(word)
        return read()

    status = read()
    if status>>16 != 0x5346 or status & 2:
        raise RuntimeError(f"Need idle full bridge 5346, got {status:08X}. Verify address and bitstream.")
    job = ((status >> 8)+1) & 255
    send(0xF0000000)
    send(0)
    for i, word in enumerate(load_words(rgb),1):
        send(word)
        if i % 512 == 0:
            print(f"Loaded {i}/3072 pixels", flush=True)
    if (page(0x80000000) & 65535) != 9216 or page(0) & 4:
        raise RuntimeError("RGB count or loading fault. Repeat from the idle status page.")
    send(0x30000000 | pixel)
    send(0)
    deadline = time.monotonic()+10
    while True:
        status = read()
        if status>>16 != 0x5346 or status & 4:
            raise RuntimeError(f"Bridge fault: {status:08X}")
        if (status>>8)&255 == job and status&3 == 1:
            break
        if time.monotonic()>deadline:
            raise TimeoutError(f"Job {job} timed out: {status:08X}")
    try:
        counts = page(0x80000000)
        cycles = page(0x50000000)
        low = page(0x60000000)
        high = page(0x70000000)
        score = ((high & 255)<<32) | low
        if score >= 1<<39:
            score -= 1<<40
        actual = bytes(page(0x40000000 | i) for i in range(384))
    finally:
        send(0)
    output.write_bytes(actual)
    print(f"Job {job}, input={counts&65535}, output={counts>>16}, ticks={high>>8}, "
          f"cycles={cycles}, score[{pixel}]={score}, CRC32={zlib.crc32(actual):08X}")
    if counts!=(384<<16 | 9216) or high>>8 != 10 or cycles==0:
        raise RuntimeError("Invalid job counters")
    if actual != expected:
        bad = [i for i in range(3072) if ((actual[i//8]^expected[i//8]) >> (i%8)) & 1]
        raise RuntimeError(f"{len(bad)} wrong bits, first row/column {divmod(bad[0],64)}")
    if score!=scores[pixel]:
        raise RuntimeError(f"Expected score {scores[pixel]} at pixel {pixel}")
    print(f"PASS hardware frame58: 3072/3072 pixels, 384 bytes, CRC32 {zlib.crc32(actual):08X}")


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--port", default="/dev/ttyUSB1")
    p.add_argument("--pixel",type=int,default=24*64+32)
    p.add_argument("--check-only",action="store_true")
    args=p.parse_args()
    if not 0<=args.pixel<3072:
        p.error("Pixel must be in 0..3071")
    vectors=inputs()
    if args.check_only:
        print("PASS reference inputs, expected CRC32 642B41DF")
        sys.exit()
    import serial
    base=int((KIT/"base.txt").read_text().strip(),0)
    if base%4096 or not 0x40000000<=base<0xC0000000:
        p.error("Invalid GPIO base")
    with serial.Serial(args.port,115200,timeout=0.02,write_timeout=2,exclusive=True) as port:
        run(Console(port),base,vectors,args.pixel,KIT/"hardware_mask.bin")
