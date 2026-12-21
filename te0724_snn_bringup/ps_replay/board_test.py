"""Run the patch test through U-Boot's md.l and mw.l at the stopped prompt."""
import argparse
import re
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CASES = {"frame": (86, 0x0000, 0xFFFFFFFB8C), "crop_b": (238, 0x3331, 0x109)}


def vectors(directory, expected):
    commands = []
    ended = 0
    opened = False
    for line in (directory / "commands.txt").read_text().splitlines():
        op, c, y, x = map(int, line.split())
        if op not in (0, 1, 2) or not (0 <= c < 3 and 0 <= x < 4 and 0 <= y < 4):
            raise ValueError(f"Invalid command {line}")
        if (op == 0) == opened:
            raise ValueError(f"Invalid tick boundary {line}")
        opened = op != 2
        ended += op == 2
        commands.append(op << 6 | c << 4 | y << 2 | x)
    rows = (directory / "scores.txt").read_text().splitlines()
    if len(rows) != 160 or ended != 10 or opened:
        raise ValueError(f"Expected ten ticks in {directory}")
    last = [row.split() for row in rows[-16:]]
    mask = sum(int(bit) << i for i, (_, bit) in enumerate(last))
    if (len(commands), mask, int(last[5][0], 16)) != expected:
        raise ValueError(f"{directory} differs from the reported passing XSim run")
    return commands


class Console:
    def __init__(self, port):
        self.port = port
        port.reset_input_buffer()
        port.write(b'\r')
        self.prompt = self.receive(re.compile(rb'(?:^|[\r\n])([^\r\n]{0,64}(?:=>|Zynq>)) *$'))[1].strip()

    def receive(self, pattern):
        buf = bytearray()
        deadline = time.monotonic() + 4
        while time.monotonic() < deadline:
            buf.extend(self.port.read(self.port.in_waiting or 1))
            match = pattern.search(bytes(buf))
            if match:
                return bytes(buf), match.group(1)
        raise RuntimeError(f"U-Boot prompt timed out. Last response: {bytes(buf[-240:])!r}")

    def command(self, text):
        self.port.write(text.encode() + b'\r')
        reply, _ = self.receive(re.compile(rb'(?:^|[\r\n])(' + re.escape(self.prompt) + rb') *$'))
        if any(word in reply.lower() for word in (b'unknown command', b'usage:', b'abort', b'error')):
            raise RuntimeError(repr(reply))
        return reply

    def read(self, address):
        reply = self.command(f'md.l {address:x} 1')
        match = re.search(rb'(?im)^0*' + f'{address:x}'.encode() + rb':\s+([a-f0-9]{8})\b', reply)
        if not match:
            raise RuntimeError(f"Unexpected memory read: {reply!r}")
        return int(match.group(1), 16)

    def write(self, address, value):
        self.command(f'mw.l {address:x} {value:08x} 1')


def replay(bus, base, cases):
    status = bus.read(base + 8)
    if status >> 16 != 0x534E or status & 2:
        raise RuntimeError(f"Expected idle bridge signature 534E at readback; got {status:08X}. Check bitstream, base and reset.")
    for name in ("frame", "crop_b", "frame"):
        stream = cases[name]
        old_job = (status >> 8) & 255
        for addr, byte in enumerate(stream):
            bus.write(base, (1 << 27) | addr << 8 | byte)
        count_word = len(stream) << 17
        bus.write(base, count_word)
        bus.write(base, (1 << 31) | count_word)
        bus.write(base, 0)
        deadline = time.monotonic() + 3
        while time.monotonic() < deadline:
            status = bus.read(base + 8)
            if status >> 16 == 0x534E and ((status >> 8) & 255) == ((old_job + 1) & 255) and status & 3 == 1:
                break
        else:
            raise RuntimeError(f"{name}: timed out, status={status:08X}")
        pages = []
        try:
            for page in (1, 2, 3):
                bus.write(base, page << 28)
                pages.append(bus.read(base + 8))
        finally:
            bus.write(base, 0)
        count, mask = pages[0] >> 16, pages[0] & 65535
        ticks, score = pages[2] >> 8, (pages[2] & 255) << 32 | pages[1]
        print(f"{name}: commands={count} ticks={ticks} mask={mask:04X} score5={score:010X}", flush=True)
        if (count, mask, score) != CASES[name] or ticks != 10:
            raise RuntimeError(f"{name}: mismatch against XSim")
    print("PASS PS-to-PL A-B-A")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--port", default="/dev/ttyUSB1")
    p.add_argument("--base", type=lambda s: int(s, 0))
    p.add_argument("--check-only", action="store_true")
    args = p.parse_args()
    cases = {name: vectors(ROOT/"mask_patch"/"runs"/name, spec) for name, spec in CASES.items()}
    if args.check_only:
        print("PASS local A/B input files")
        return
    if args.base is None or not (0x40000000 <= args.base < 0xC0000000 and args.base % 4096 == 0):
        p.error("Supply the PS GP peripheral base assigned to snn_gpio, e.g. --base 0x... from Address Editor")
    import serial
    with serial.Serial(args.port, 115200, timeout=0.02, write_timeout=2, exclusive=True) as port:
        replay(Console(port), args.base, cases)


if __name__ == "__main__":
    main()
