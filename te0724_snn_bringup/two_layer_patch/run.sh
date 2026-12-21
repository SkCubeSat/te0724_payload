#!/usr/bin/env bash
set -eu
src=$(cd "$(dirname "$0")" && pwd)
root=$(dirname "$src")
core=${CONV1_SOURCE:-"$root/patch_lab/conv1_patch.vhd"}
core=$(realpath "$core")
case "${1:-}" in
  fixture|frame) experiment=$1 ;;
  *) echo "Usage: bash two_layer_patch/run.sh fixture|frame" >&2; exit 2 ;;
esac
out="$src/runs/$experiment"
args=()
if [[ $experiment == frame ]]; then
  args=(--weights "$root/outputs3_conv1_bias/ann_weights.npz"
        --image "$root/cnn_nunet_cloud_data/Data/Train_data/4864_4864/valid/image/58.png")
fi
PYTHONPATH="$root${PYTHONPATH:+:$PYTHONPATH}" python3 "$src/reference.py" "$out" "${args[@]}"
cd "$out"
xvhdl --2008 --work work parameters.vhd conv2_parameters.vhd "$root/patch_lab/if_update.vhd" "$core" "$src/conv_pair.vhd" "$src/tb_conv_pair.vhd"
xelab work.tb_conv_pair -s pair_sim
xsim pair_sim -runall -log pair.log
grep 'PASS conv_pair' pair.log
