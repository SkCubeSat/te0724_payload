#!/usr/bin/env bash
set -eu
src=$(cd "$(dirname "$0")" && pwd)
root=$(dirname "$src")
case "${1:-}" in fixture|frame) ;; *) echo 'Usage: bash mask_board/check.sh fixture|frame' >&2; exit 2;; esac
run="$root/mask_patch/runs/$1"
core=$(realpath "${CONV1_SOURCE:-$root/patch_lab/conv1_patch.vhd}")
python3 "$src/prepare.py" "$run"
mkdir -p "$run/board_sim"
cd "$run/board_sim"
cp "$run/scores.txt" .
xvhdl --2008 --work work "$run/parameters.vhd" "$run/conv2_parameters.vhd" "$run/head_parameters.vhd" "$run/mask_commands.vhd" "$root/patch_lab/if_update.vhd" "$core" "$root/two_layer_patch/conv_pair.vhd" "$root/mask_patch/readout.vhd" "$root/mask_patch/mask_top.vhd" "$src/mask_board_top.vhd" "$src/tb_board.vhd"
xelab work.tb_board -s board_sim
xsim board_sim -runall -log board.log
grep 'PASS board replay' board.log
