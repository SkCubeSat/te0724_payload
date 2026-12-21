#!/usr/bin/env bash
set -eu
src=$(cd "$(dirname "$0")" && pwd)
root=$(dirname "$src")
core=$(realpath "${CONV1_SOURCE:-$root/patch_lab/conv1_patch.vhd}")
args=()
case "${1:-}" in
  fixture) ;;
  frame) args=(--weights "$root/outputs3_conv1_bias/ann_weights.npz" --image "$root/cnn_nunet_cloud_data/Data/Train_data/4864_4864/valid/image/58.png");;
  *) echo "Usage: bash mask_patch/run.sh fixture|frame" >&2; exit 2;;
esac
out="$src/runs/$1"
PYTHONPATH="$root:$root/two_layer_patch" python3 "$src/oracle.py" "$out" "${args[@]}"
cd "$out"
xvhdl --2008 --work work parameters.vhd conv2_parameters.vhd head_parameters.vhd "$root/patch_lab/if_update.vhd" "$core" "$root/two_layer_patch/conv_pair.vhd" "$src/readout.vhd" "$src/mask_top.vhd" "$src/tb_mask.vhd"
xelab work.tb_mask -s mask_sim
xsim mask_sim -runall -log mask.log
grep 'PASS patch_mask' mask.log
