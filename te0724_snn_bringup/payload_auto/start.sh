#!/bin/sh
set -eu
cd /opt/te0724-snn
stop() { echo "SNN startup blocked: $*" >&2; exit 78; }
case " $(cat /proc/cmdline) " in
  *" te0724.snn=14bc44a6d595 "*) ;;
  *) stop "U-Boot success marker missing, no AXI access";;
esac
sha256sum -c checksums || stop "package or FPGA file changed"
[ "$(cat /sys/class/fpga_manager/fpga0/state)" = operating ] || stop "FPGA manager"
[ -c /dev/ttyPS0 ] && [ -c /dev/mem ] || stop "device missing"
for f in /sys/bus/platform/devices/41200000.*/driver; do
    [ ! -L "$f" ] || stop "kernel owns SNN GPIO"
done
for f in /sys/class/uio/uio*/maps/map*/addr; do
    [ -r "$f" ] || continue
    grep -iq '^0x0*41200000$' "$f" && stop "UIO owns GPIO"
done
check_reg(){
  v=$(devmem "$1" 32) || stop "cannot read $1"
  [ "$((v & $2))" -eq "$(($3))" ] || stop "$1 is $v"
}
check_reg 0xF8000170 0x03F03F30 0x00200500
check_reg 0xF8000178 1 0
check_reg 0xF8000240 1 0
check_reg 0x41200008 0xFFFF0006 0x53460000
tmp=$(mktemp -d /run/snn.XXXXXX)
trap 'rm -f "$tmp/test.rgb" "$tmp/test.mask"; rmdir "$tmp"' EXIT
./snn_infer decode input.jpg "$tmp/test.rgb" || stop "JPEG decode"
match() {
  a=$(sha256sum "$1") || stop "$1"
  b=$(sha256sum "$2") || stop "$2"
  [ "${a%% *}" = "${b%% *}" ] || stop "$1 mismatch"
}
match expected.rgb "$tmp/test.rgb"
./snn_infer rgb "$tmp/test.rgb" "$tmp/test.mask" || stop "inference"
match expected.mask "$tmp/test.mask"
rm "$tmp/test.rgb" "$tmp/test.mask"
rmdir "$tmp"
trap - EXIT
echo 'SNN_SELFTEST_PASS camera mask BF7D29E7'
[ "${1:-}" != check ] || exit 0
exec ./uart-snn
