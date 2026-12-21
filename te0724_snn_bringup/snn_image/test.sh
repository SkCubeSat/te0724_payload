#!/bin/sh
set -eu
cd "$HOME/snn_test"
t=$(mktemp -d "$PWD/image.XXXXXX")
echo "Results: $t"
tar -xzf "$HOME/image-test.tar.gz" -C "$t"
"$t/snn_infer" decode "$t/input.jpg" "$t/board.rgb"
[ "$(wc -c < "$t/board.rgb")" -eq 9216 ]
match() {
  a=$(sha256sum "$1") || exit 1
  b=$(sha256sum "$2") || exit 1
  [ "${a%% *}" = "${b%% *}" ] || { echo "Mismatch $1 $2"; exit 1; }
}
match "$t/expected.rgb" "$t/board.rgb"
echo "PASS JPEG 9216/9216 RGB bytes"
[ "$(cat base.txt)" = 0x41200000 ] || exit 1
echo "Proceed only after verifying this boot's SNN configuration and idle UART backend. Type YES"
read -r answer
[ "$answer" = YES ] || exit 1
for tag in A1 B JPEG A2; do
  case "$tag" in
    A*) src=A;;
    B) src=B;;
    JPEG) src="$t/board";;
  esac
  ref="$src.mask"
  if [ "$tag" = JPEG ]; then ref="$t/expected.mask"; fi
  sudo "$t/snn_infer" rgb "$src.rgb" "$t/$tag.mask"
  b=$(sudo sha256sum "$t/$tag.mask")
  a=$(sha256sum "$ref")
  [ "${a%% *}" = "${b%% *}" ] || { echo "Mismatch $tag"; exit 1; }
  echo "PASS $tag mask"
done
echo 'PASS A-B-JPEG-A: four exact masks'
