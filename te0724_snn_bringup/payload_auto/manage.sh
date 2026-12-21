#!/bin/sh
set -eu
umask 022
fail(){ echo "$*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || fail 'Run with sudo'
app=/opt/te0724-snn
unit=payload-uart.service
drop=/etc/systemd/system/$unit.d
conf=$drop/70-snn.conf
bit=/boot/snn-14bc44a6d595.bin
env=/boot/uEnv.txt
same(){
  [ -f "$1" ] && [ -f "$2" ] || return 1
  a=$(sha256sum "$1") || return 1
  b=$(sha256sum "$2") || return 1
  [ "${a%% *}" = "${b%% *}" ]
}
mount_ok(){
  grep -q '^/dev/mmcblk0p1 /boot vfat ' /proc/mounts || fail 'Expected SD boot partition'
}
switch_env(){
  [ ! -e /boot/snna.tmp ] || fail 'Inspect existing /boot/snna.tmp'
  cp "$1" /boot/snna.tmp
  sync
  same "$1" /boot/snna.tmp || fail 'SD staging mismatch'
  mv -f /boot/snna.tmp "$env"
  sync
  same "$1" "$env" || fail 'SD readback mismatch'
}
case "${1:-}" in
install)
  cd "$(dirname "$0")"
  mount_ok
  [ "$(cat /proc/cmdline)" = 'root=/dev/mmcblk0p2 rw rootwait' ] || fail 'Unexpected boot arguments. Stop to preserve them.'
  systemctl is-enabled --quiet "$unit" || fail 'Expected enabled original unit'
  systemctl is-active --quiet "$unit" || fail 'Exit the bench session first and verify original service'
  systemctl show -p ExecStart "$unit" | grep -q '/usr/bin/payload-uart-daemon' || fail 'Unexpected original daemon'
  [ ! -e "$conf" ] && [ ! -e "$app" ] && [ ! -e /data/snn-v1 ] || fail 'Existing deployment or data. Nothing overwritten.'
  sha256sum -c checksums
  same original.env "$env" || fail 'Unexpected uEnv.txt. Nothing changed.'
  [ "$(wc -c < "$bit")" -eq 956832 ] || fail 'Bitstream size mismatch'
  h=$(sha256sum "$bit")
  case "$h" in 14bc44a6d595*) ;; *) fail 'Wrong bitstream';; esac
  expected=$(cat bit.sha)
  [ "$expected" = board ] || [ "$expected" = "${h%% *}" ] || fail 'FPGA SHA256 mismatch'
  command -v devmem >/dev/null || fail 'No devmem'
  mkdir -p /opt "$drop" /data
  mkdir -m 755 "$app"
  cp uart-snn snn_infer input.jpg expected.rgb expected.mask start.sh manage.sh original.env auto.env checksums snn.conf "$app/"
  chmod 755 "$app/uart-snn" "$app/snn_infer"
  echo "$h" >> "$app/checksums"
  (cd "$app" && sha256sum -c checksums)
  mkdir -m 700 /data/snn-v1
  ln -s /data/snn-v1 "$app/data"
  cp "$env" "$app/previous.env"
  systemctl stop "$unit"
  cp "$app/snn.conf" "$conf.tmp"
  mv "$conf.tmp" "$conf"
  systemctl daemon-reload
  switch_env "$app/auto.env"
  echo 'STAGED. UART is stopped. Power off cleanly and cold boot. Do not start the bench launcher.'
  ;;
rollback)
  mount_ok
  [ -f "$app/previous.env" ] || fail 'Missing backup'
  same "$app/previous.env" "$app/original.env" || fail 'Backup differs'
  same "$env" "$app/auto.env" || same "$env" "$app/original.env" || fail 'Unexpected uEnv.txt'
  if [ -e "$conf" ]; then same "$conf" "$app/snn.conf" || fail 'Override changed'; fi
  systemctl stop "$unit"
  switch_env "$app/previous.env"
  rm -f "$conf"
  systemctl daemon-reload
  systemctl reset-failed "$unit" || :
  systemctl start "$unit"
  echo 'Original daemon restored. Keep SNN files and data. Cold boot to clear the marker.'
  ;;
status)
  cat /proc/cmdline
  systemctl show -p ExecStart -p ActiveState -p SubState -p NRestarts "$unit"
  journalctl -b -u "$unit" -n 30 --no-pager
  ;;
*) fail 'Use install, status or rollback';;
esac
