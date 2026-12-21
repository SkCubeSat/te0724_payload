#!/bin/sh
set -eu
cd "$(dirname "$0")"
base=$(cat base.txt)
case "$base" in 0x[456789ab]???0000|0x[456789ab]????000) ;; *) echo "Invalid base"; exit 1;; esac
hex=${base#0x}
case "$hex" in *[!0-9a-f]*) exit 1;; esac
echo "snn_gpio base: $base"
echo "Kernel: $(uname -r)"
clock=/sys/kernel/debug/clk/clk_summary
enabled=unknown
if [ -r "$clock" ]; then
    awk '$1=="fclk0" || $1=="fclk_clk0" {print "Clock:",$0}' "$clock"
    enabled=$(awk '$1=="fclk0" || $1=="fclk_clk0" {print $2; exit}' "$clock")
fi
uio=
for f in /sys/class/uio/uio*/maps/map0/addr; do
    [ -r "$f" ] || continue
    addr=$(sed 's/^0x0*/0x/' "$f")
    [ "$addr" = "$base" ] || continue
    path=${f%/maps/map0/addr}
    uio=/dev/${path##*/}
    echo "Matching UIO: $uio"
done
owner=
for dev in /sys/bus/platform/devices/"$hex".*; do
    [ -L "$dev/driver" ] || continue
    owner=$(readlink "$dev/driver")
    echo "Bound platform driver: $owner"
done
if [ -e /dev/mem ]; then echo "/dev/mem present"; fi
case "${1:-check}" in
    check) exit 0;;
    uio)
        [ -n "$uio" ] || { echo "No UIO map0 matches the GPIO base"; exit 1; }
        set -- "$uio" 0;;
    devmem)
        [ -z "$owner$uio" ] || { echo "Address already managed by a driver"; exit 1; }
        [ -e /dev/mem ] || { echo "No /dev/mem"; exit 1; }
        if awk -v addr="$hex" 'tolower($1) ~ ("^0*" addr "-") {print; found=1} END{exit !found}' /proc/iomem; then
            echo "Resource listed in /proc/iomem. Verify ownership before proceeding."
            exit 1
        fi
        set -- /dev/mem "$base";;
    *) echo "Usage: sh run.sh check|uio|devmem"; exit 1;;
esac
if [ "$enabled" = 0 ]; then echo "FCLK0 enable count is zero. Check clock configuration before replay."; exit 1; fi
if [ -z "$enabled" ] || [ "$enabled" = unknown ]; then
    echo "Clock status unavailable. Confirm FCLK0 is running and the verified bridge bitstream is loaded."
    printf 'Enter YES to proceed: '
    read -r answer
    [ "$answer" = YES ] || exit 1
fi
exec ./replay "$@"
