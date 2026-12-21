#!/bin/sh
set -eu
app=/opt/te0724-snn
env=/boot/uEnv.txt
id=1797047532
die(){ echo "$*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die 'Run with sudo'
cd "$app"
hash(){ line=$(sha256sum "$1") || exit 1; echo "${line%% *}"; }
same(){ [ -f "$1" ] && [ -f "$2" ] && [ "$(hash "$1")" = "$(hash "$2")" ]; }
inspect(){
  cat /proc/cmdline
  cat /proc/consoles
  cat /sys/class/tty/console/active 2>/dev/null || :
  systemctl is-active payload-uart.service || :
  journalctl -b -u payload-uart.service -n 12 --no-pager || :
  if same input.jpg "data/inbox/frame_${id}.jpg"; then
    echo "Frame $id: exact input JPEG saved"
  else echo "Frame $id: JPEG absent or different"; fi
  if same expected.mask "data/results/frame_${id}_mask.bin"; then
    echo "Frame $id: exact camera mask saved"
  else echo "Frame $id: mask absent or different"; fi
}
case "${1:-}" in
status) inspect; exit 0;;
install|undo) ;;
*) die 'Use install, status or undo';;
esac
grep -q '^/dev/mmcblk0p1 /boot vfat ' /proc/mounts || die 'Unexpected boot partition'
old=$(hash auto.env)
[ "$old" = 521a43a84848872654b8064bfddc0f2ad0a2b3b92cd4858d97750214a0c9b860 ] || die 'Different deployment, no changes'
tmp=$(mktemp /tmp/snn-env.XXXXXX)
trap 'rm -f "$tmp"' EXIT
sed 's/rw rootwait te0724.snn=/rw rootwait console=null systemd.show_status=false te0724.snn=/' auto.env > "$tmp"
[ "$(hash "$tmp")" = 70d58db6347539598b69a4677790e8b8cb06ccc88f12413d522255bb9711e0ac ] || die 'Failed to verify generated hook'
src=auto.env
dst=$tmp
if [ "$1" = undo ]; then src=$tmp; dst=auto.env; fi
if same "$env" "$dst"; then echo "Already applied: $1"; exit 0; fi
same "$env" "$src" || die 'Unexpected active uEnv.txt, no changes'
if [ "$1" = install ]; then
  case " $(cat /proc/cmdline) " in
   *" te0724.snn=14bc44a6d595 "*) ;;
   *) die 'SNN boot marker absent';;
  esac
  sha256sum -c checksums
  inspect
fi
[ ! -e /boot/snnq.tmp ] || die 'Inspect /boot/snnq.tmp first'
cp "$dst" /boot/snnq.tmp
sync
same "$dst" /boot/snnq.tmp || die 'SD staging failed'
mv -f /boot/snnq.tmp "$env"
sync
same "$dst" "$env" || die 'SD readback failed'
echo "Verified $1. Restart needed. Pre-fix backup is /opt/te0724-snn/auto.env"
