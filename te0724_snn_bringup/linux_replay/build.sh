#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
python3 prepare.py
flags=(-O2 -Wall -Wextra -std=c11 -static -o payload/replay replay.c)
if command -v arm-linux-gnueabihf-gcc >/dev/null; then
    arm-linux-gnueabihf-gcc "${flags[@]}"
elif command -v docker >/dev/null; then
    echo "Using a temporary Ubuntu build container with the ARM hard-float compiler"
    docker run --rm -v "$PWD:/src:ro" -w /src ubuntu:22.04 bash -ec '
      apt-get update >&2
      apt-get install -y --no-install-recommends gcc-arm-linux-gnueabihf libc6-dev-armhf-cross >&2
      arm-linux-gnueabihf-gcc -O2 -Wall -Wextra -std=c11 -static -o /tmp/replay replay.c
      cat /tmp/replay' > payload/replay.tmp
    mv payload/replay.tmp payload/replay
else
    echo "Need arm-linux-gnueabihf-gcc or Docker" >&2
    exit 1
fi
chmod +x payload/replay
cp run.sh payload/
tar -C payload -czf linux-aba.tar.gz replay run.sh base.txt manifest.json A.rgb A.mask A.score B.rgb B.mask B.score
echo "Ready: linux_replay/linux-aba.tar.gz"
