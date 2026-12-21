#!/usr/bin/env bash
set -eu
kit=$(cd "$(dirname "$0")" && pwd)
run=$(realpath "${1:-$kit/../full_snn/frame_1a_zgcka}")
for name in parameters conv2_parameters head_parameters; do
    test -f "$run/$name.vhd" || { echo "Missing $run/$name.vhd" >&2; exit 1; }
done
part=${2:-}
if [[ -z "$part" && -f "$run/utilization.rpt" ]]; then
    part=$(grep -Eio 'xc7z010[a-z0-9]+-[123][a-z0-9-]*' "$run/utilization.rpt" | head -1 || true)
fi
if [[ -z "$part" ]]; then
    read -rp 'Enter exact part from Vivado Tcl: get_property PART [current_project] > ' part
fi
out=$(mktemp -d "$kit/synth_XXXXXX")
echo "Reports and log: $out"
cd "$out"
vivado -mode batch -source "$kit/estimate.tcl" -tclargs "$run" "$part"
grep -E 'Slice LUTs|LUT as Memory|LUT as Logic|Slice Registers|Block RAM Tile|RAMB36|RAMB18|DSPs' utilization.rpt || true
