#!/usr/bin/env bash
# Run from a staged review tree using Bash. No sudo or hardware programming.
set -eo pipefail
cd "$(dirname "$0")/.."
if [[ ! -f hardware/inputs.sha256 ]]; then
  echo "Run this from the staged review tree after stage.py --apply." >&2
  exit 1
fi
sha256sum -c --quiet hardware/inputs.sha256
echo "Hardware manifest verified."
if [[ -e vivado-work ]]; then
  echo "Existing vivado-work preserved. Use a fresh stage or move that folder first." >&2
  exit 1
fi
root=${VIVADO_ROOT:-/opt/Xilinx/Vivado/2024.2}
if [[ -r "$root/settings64.sh" ]]; then
  source "$root/settings64.sh"
fi
if [[ -x "$root/bin/vivado" ]]; then
  exe="$root/bin/vivado"
elif command -v vivado >/dev/null; then
  exe=$(command -v vivado)
else
  echo "Vivado unavailable. Set VIVADO_ROOT to the directory containing bin/vivado." >&2
  exit 1
fi
echo "Using $exe"
"$exe" -version
"$exe" -mode batch -source hardware/test_board/recreate.tcl
test -s vivado-work/test_board.xpr && test -s vivado-work/ip_status.rpt || {
  echo "Missing generated project or IP report. Review vivado.log." >&2
  exit 1
}
echo "Project and IP report present. Review vivado-work/ip_status.rpt before synthesis."
