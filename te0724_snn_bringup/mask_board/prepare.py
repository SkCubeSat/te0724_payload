"""Convert the passing mask_patch run's commands to a synthesizable ROM."""
import sys
from pathlib import Path

run = Path(sys.argv[1])
commands = []
in_tick = False
ticks = 0
for line in (run / "commands.txt").read_text().splitlines():
    op, c, y, x = map(int, line.split())
    if op not in (0,1,2) or not (0 <= c < 3 and 0 <= y < 4 and 0 <= x < 4):
        raise ValueError(f"Invalid command: {line}")
    if (op == 0) == in_tick:
        raise ValueError(f"Unexpected tick boundary: {line}")
    in_tick = op != 2
    ticks += int(op == 2)
    commands.append(f'{len(commands)} => "{op:02b}{c:02b}{y:02b}{x:02b}"')
if in_tick or not ticks or ticks > 255:
    raise ValueError("Expected 1 to 255 complete ticks")
scores = (run / "scores.txt").read_text().splitlines()
if len(scores) != 16*ticks:
    raise ValueError("scores.txt and commands.txt disagree on tick count")
last = [row.split() for row in scores[-16:]]
mask = sum(int(bit) << i for i, (_, bit) in enumerate(last))
body = ",\n    ".join(commands)
(run / "mask_commands.vhd").write_text(f"""library ieee;
use ieee.std_logic_1164.all;
package mask_commands is
  type rom_t is array(natural range <>) of std_logic_vector(7 downto 0);
  constant rom : rom_t(0 to {len(commands)-1}) := (
    {body});
end package;
""")
print(f"commands={len(commands)}, ticks={ticks}, mask={mask:04X}, pixel5_score_hex={last[5][0]}")
