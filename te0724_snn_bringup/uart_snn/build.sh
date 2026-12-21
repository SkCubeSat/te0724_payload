#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p out
tar -xzf ../snn_image/out/image-test.tar.gz -C out snn_infer input.jpg expected.mask expected.rgb
python3 - <<'PY'
from pathlib import Path
import zlib
d=Path('out')
for name,n,crc in [('expected.rgb',9216,0xbb62cb2b),('expected.mask',384,0xbf7d29e7)]:
 b=(d/name).read_bytes()
 if len(b)!=n or zlib.crc32(b)!=crc: raise SystemExit("Use the tested flight camera archive, wrong "+name)
if not 0<(d/'input.jpg').stat().st_size<=8388608: raise SystemExit('UART accepts up to 8 MiB')
PY
gcc -D_DEFAULT_SOURCE -Wall -Wextra -std=c11 -O2 src/*.c -o out/host
python3 regression.py
docker run --rm -v "$PWD/src:/src:ro" debian:bookworm-slim sh -ec '
apt-get update >&2
apt-get install -y --no-install-recommends gcc-arm-linux-gnueabihf libc6-dev-armhf-cross >&2
arm-linux-gnueabihf-gcc -static -O2 -std=c11 -D_DEFAULT_SOURCE -Wall -Wextra /src/*.c -o /tmp/uart-snn
cat /tmp/uart-snn' > out/uart-snn
chmod +x out/uart-snn out/snn_infer
file out/uart-snn out/snn_infer
tar -czf out/uart-test.tar.gz -C out uart-snn snn_infer input.jpg expected.mask expected.rgb
echo 'Ready: uart_snn/out/uart-test.tar.gz'
