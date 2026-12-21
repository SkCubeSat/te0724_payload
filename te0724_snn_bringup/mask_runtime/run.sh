#!/usr/bin/env bash
set -euo pipefail
src=$(cd "$(dirname "$0")" && pwd)
root=$(dirname "$src")
a="$root/mask_patch/runs/frame"
b=$(realpath -m "${1:-$root/mask_patch/runs/crop_b}")
core=$(realpath -m "${CONV1_SOURCE:-$root/patch_lab/conv1_patch.vhd}")
for prog in xvhdl xelab xsim; do
    command -v "$prog" >/dev/null || { echo "Source the Vivado settings64.sh first ($prog missing)." >&2; exit 1; }
done
packages=(parameters.vhd conv2_parameters.vhd head_parameters.vhd)
sources=()
for name in "${packages[@]}"; do
    cmp "$a/$name" "$b/$name" || { echo "A and B need the same trained parameters: $name" >&2; exit 1; }
    sources+=("$a/$name")
done
sources+=("$root/patch_lab/if_update.vhd" "$core" "$root/two_layer_patch/conv_pair.vhd"
          "$root/mask_patch/readout.vhd" "$root/mask_patch/mask_top.vhd"
          "$src/mask_runtime_top.vhd" "$src/tb_mask_runtime.vhd")
sim=$(mktemp -d "$src/sim.XXXXXX")
echo "Simulation and logs: $sim"
cd "$sim"
for f in commands scores; do
    cp "$a/$f.txt" "A_$f.txt"
    cp "$b/$f.txt" "B_$f.txt"
done
xvhdl --2008 --work work "${sources[@]}"
xelab work.tb_mask_runtime -s runtime_sim
xsim runtime_sim -runall -log runtime.log
grep -F 'PASS runtime A-B-A' runtime.log
