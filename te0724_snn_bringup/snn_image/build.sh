#!/bin/bash
set -euo pipefail
if [ "$#" -gt 0 ]; then input=$(realpath "$1"); fi
cd "$(dirname "$0")"
mkdir -p out
work=$(mktemp -d "$PWD/out/build.XXXXXXXX")
echo "Build folder $work"
if [ "$#" -gt 0 ]; then
  cp "$input" "$work/input.jpg"
else
  python3 - "$work/input.jpg" <<'PY'
import sys
from PIL import Image
from pathlib import Path
im=Image.frombytes("RGB",(64,48),Path("../linux_replay/payload/A.rgb").read_bytes())
im.resize((512,384),Image.Resampling.BILINEAR).save(sys.argv[1],quality=93,progressive=False)
PY
fi
docker run --rm -v "$PWD/infer.c:/infer.c:ro" -v "$work/input.jpg:/input.jpg:ro" debian:bookworm-slim sh -ec '
  dpkg --add-architecture armhf
  apt-get update >&2
  apt-get install -y --no-install-recommends gcc gcc-arm-linux-gnueabihf libc6-dev libc6-dev-armhf-cross libjpeg62-turbo-dev >&2
  cd /tmp
  apt-get download libjpeg62-turbo-dev:armhf >&2
  dpkg-deb -x libjpeg62-turbo-dev*armhf.deb /cross
  flags="-Wall -Wextra -O2 -std=c11"
  gcc $flags /infer.c -ljpeg -o host
  ./host decode /input.jpg expected.rgb >&2
  arm-linux-gnueabihf-gcc $flags -static -I/cross/usr/include -I/cross/usr/include/arm-linux-gnueabihf /infer.c /cross/usr/lib/arm-linux-gnueabihf/libjpeg.a -o snn_infer
  tar cf - snn_infer expected.rgb
' > "$work/build.tar"
tar -C "$work" -xf "$work/build.tar"
file "$work/snn_infer"
python3 reference.py "$work"
cp test.sh "$work/"
tar -C "$work" -czf "$work/image-test.tar.gz" snn_infer test.sh input.jpg expected.rgb expected.mask
cp "$work/image-test.tar.gz" out/image-test.tar.gz
echo "Ready: snn_image/out/image-test.tar.gz"
