#!/usr/bin/env bash
set -eu
src=$(cd "$(dirname "$0")" && pwd)
if [ "$#" -lt 1 ]; then
    echo "Usage: bash run.sh bias|corner|frame [--weights path --image path]" >&2
    exit 2
fi
experiment=$1
shift
run="$src/runs/$experiment"
python3 "$src/generate.py" "$experiment" "$run" "$@"
cd "$run"
xvhdl --2008 --work work parameters.vhd "$src/if_update.vhd" "$src/conv1_patch.vhd" "$src/tb_patch.vhd"
xelab work.tb_patch -s patch_sim
xsim patch_sim -runall
