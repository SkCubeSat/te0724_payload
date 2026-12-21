#!/bin/sh
set -eu
[ "$(id -u)" = 0 ] || { echo "Use sudo sh bench.sh"; exit 1; }
archive=$PWD/uart-test.tar.gz
systemctl is-active --quiet payload-uart.service || { echo 'Expected original service to be active'; exit 1; }
echo "Only on the configured test board with SNN_FPGA_OK, working clock, no other inference, and OBC disconnected. Type YES"
read -r ok
[ "$ok" = YES ] || exit 1
umask 077
d=$(mktemp -d /data/uart-snn.XXXXXX)
echo "Bench folder $d"
cd "$d"
tar -xzf "$archive"
chmod 700 snn_infer uart-snn
check() {
  a=$(sha256sum "$1")
  b=$(sha256sum "$2")
  [ "${a%% *}" = "${b%% *}" ] || { echo "Mismatch $1"; exit 1; }
}
./snn_infer decode input.jpg actual.rgb
check actual.rgb expected.rgb
./snn_infer rgb actual.rgb actual.mask
check actual.mask expected.mask
echo "PASS local flight camera mask"
restore() {
  trap - EXIT INT TERM HUP
  systemctl start payload-uart.service
  systemctl is-active payload-uart.service
}
trap restore EXIT
trap 'exit 1' INT TERM HUP
systemctl stop payload-uart.service
echo 'Starting bench UART on ttyPS0. Run send.py on Arch. Ctrl+C here to restore service.'
./uart-snn
