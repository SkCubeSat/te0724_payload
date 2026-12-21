import subprocess
import tempfile
from test import ROOT, KIT, inputs, load_words

rgb, mask, scores = inputs()
out = tempfile.mkdtemp(prefix="sim_",dir=KIT)
print("Bridge run:",out,flush=True)
from pathlib import Path
with (Path(out)/"gpio.txt").open("w") as f:
    for word in load_words(rgb):
        print(f"{word:08X}",file=f)
    print(f"{scores[1568] % (1<<40):010X}",file=f)
    for b in mask:
        print(f"{b:02X}",file=f)
a=ROOT/"mask_patch/runs/frame"
files=[a/name for name in ("parameters.vhd","conv2_parameters.vhd","head_parameters.vhd")]
files.extend([ROOT/"patch_lab/if_update.vhd",ROOT/"full_snn_bram/snn_ram.vhd",
              ROOT/"full_snn_bram/frame_engine.vhd",KIT/"full_bridge.vhd",KIT/"tb_bridge.vhd"])
for cmd in [["xvhdl","--2008","--work","work",*files],
            ["xelab","-L","xpm","work.tb_bridge","-s","bridge_sim"],
            ["xsim","bridge_sim","-runall","-log","bridge.log"]]:
    subprocess.run(cmd,cwd=out,check=True)
if "PASS bridge frame58" not in (Path(out)/"bridge.log").read_text():
    raise SystemExit("Missing bridge pass. Check bridge.log.")
