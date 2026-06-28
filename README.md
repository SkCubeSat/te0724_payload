# TE0724 SNN Payload

PetaLinux project and payload runtime software for the Trenz **TE0724** Zynq-7010
SNN payload board.

The payload board receives JPEG images from the OBC over UART, stores them on the SD
card, runs SNN inference in the PL, stores a bitmap/mask result, and sends the result
back to the OBC. During development, Ethernet/SSH is used for debugging and the shared
UART is kept clean for the OBC protocol.

For the team: Find the SD card image in the Google Drive if you cannot setup the environment

## Architecture

Boot is hybrid:

- **QSPI** — stable golden `BOOT.BIN` containing FSBL, bitstream, and U-Boot.
- **SD card** — active Linux files and persistent rootfs.
  - `/boot/image.ub`
  - `/boot/boot.scr`
  - optional `/boot/BOOT.BIN`
  - EXT4 rootfs mounted as `/`

Runtime ownership:

- Before Linux boots, **U-Boot owns the UART** for recovery/update.
- After Linux boots, Linux console/getty are removed from `ttyPS0`.
- `payload-uart` owns `/dev/ttyPS0` and speaks the OBC protocol.
- SSH over Ethernet is used for logs/debugging.

Payload software layout:

- `payload-uart.c` — main daemon and protocol state machine.
- `protocol.c/.h` — UART setup, line I/O, command parsing.
- `frame_store.c/.h` — JPEG receive, CRC check, temporary file, final rename.
- `process_frame.c/.h` — high-level image processing pipeline.
- `backend_dummy.c/.h` — placeholder SNN/PL backend for development.
- `backend_pl.c/.h` — future real PL SNN backend.
- `result_store.c/.h` — result bitmap, metadata, CRC, result transfer.
- `crc32.c/.h` — CRC-32 helper.

The daemon processes one image at a time. The UART protocol is deliberately simple:
ASCII command lines for control, raw binary only during image/result transfer.

## Quick start

### Enter the PetaLinux container 

```sh
docker run --rm -it \
  -v /home/shuang/petalinux/2024.2:/opt/petalinux:rw \
  -v /home/shuang/petalinux/projects:/work \
  -v /home/shuang/petalinux/petalinux_downloads:/work/downloads \
  -v /etc/passwd:/etc/passwd:ro \
  -v /etc/group:/etc/group:ro \
  -e HOME=/work \
  -w /work \
  -u $(id -u):$(id -g) \
  plnx-2204 bash -lc "source /opt/petalinux/settings.sh && bash"
```

### Build

```sh
cd /work/<project-name>
petalinux-build
```

Rebuild only the UART daemon app:

```sh
petalinux-build -c payload-uart
petalinux-build -c rootfs
```

Rebuild after kernel configuration changes:

```sh
petalinux-build -c kernel -x cleansstate
petalinux-build
```

### Package `BOOT.BIN`

```sh
petalinux-package --boot \
  --fsbl images/linux/zynq_fsbl.elf \
  --fpga images/linux/system.bit \
  --u-boot
```

### Package SD image

Default WIC image:

```sh
petalinux-package wic --bootfiles "BOOT.BIN image.ub boot.scr"
```

Smaller under-4GB WIC image:

```sh
petalinux-package wic \
  --wks project-spec/meta-user/wic/payload-4gb.wks \
  --bootfiles "BOOT.BIN image.ub boot.scr"
```

Example `payload-4gb.wks`:

```wks
part /boot \
  --source bootimg-partition \
  --ondisk mmcblk0 \
  --fstype=vfat \
  --label boot \
  --active \
  --align 4 \
  --fixed-size 256M

part / \
  --source rootfs \
  --ondisk mmcblk0 \
  --fstype=ext4 \
  --label rootfs \
  --align 4 \
  --fixed-size 3456M

bootloader --ptable msdos
```

### Flash SD card

On the host:

```sh
lsblk
sudo dd if=images/linux/petalinux-sdimage.wic of=/dev/sdX bs=4M status=progress conv=fsync
sync
```

### SSH into the payload

Payload development IP:

```text
192.168.1.50
```

Host-side example:

```sh
sudo ip addr add 192.168.1.10/24 dev <host-interface>
sudo ip link set <host-interface> up
```

Login:

```sh
ssh petalinux@192.168.1.50
```

Current development credentials:

```text
user:     petalinux
password: admin
```

After burning a fresh SD image:

```sh
ssh-keygen -R 192.168.1.50
```

## Wire protocol

A single inference cycle, OBC ↔ payload:

```text
   payload                              OBC
      │                                  │
      │  PAYLOAD_READY                   │
      │ ───────────────────────────────► │
      │                                  │  STATUS
      │ ◄─────────────────────────────── │
      │  IDLE                            │
      │ ───────────────────────────────► │
      │                                  │  SEND <id> <size> <crc32>
      │ ◄─────────────────────────────── │
      │  READY                           │
      │ ───────────────────────────────► │
      │                                  │  <raw JPEG bytes>
      │ ◄─────────────────────────────── │
      │  RX_OK <id>                      │
      │ ───────────────────────────────► │
      │                                  │
      │  ┄┄┄ payload runs SNN ┄┄┄        │
      │                                  │
      │  RESULT_READY <id>               │
      │ ───────────────────────────────► │
      │                                  │  GET_RESULT_INFO <id>
      │ ◄─────────────────────────────── │
      │  RESULT_INFO <id> READY          │
      │              <size> <crc32>      │
      │ ───────────────────────────────► │
      │                                  │  GET_RESULT <id>
      │ ◄─────────────────────────────── │
      │  RESULT_READY <id>               │
      │              <size> <crc32>      │
      │ ───────────────────────────────► │
      │                                  │  READY
      │ ◄─────────────────────────────── │
      │  <raw bitmap bytes>              │
      │ ───────────────────────────────► │
      │                                  │  RESULT_RX_OK <id>
      │ ◄─────────────────────────────── │
      │  IDLE                            │
      │ ───────────────────────────────► │
```

Notes:

- Lines are ASCII and should be terminated by `\n`.
- A trailing `\r` may be tolerated by the daemon, but the host/OBC should prefer `\n`.
- `id` is an unsigned integer frame ID.
- `size` is decimal byte count.
- `crc32` is uppercase hexadecimal, for example `6DE17C6C`.
- CRC is IEEE/zlib CRC-32.
- After `READY`, the receiver treats the next `size` bytes as raw binary.
- Do not send ASCII commands during raw transfer.
- Do not open the UART from `minicom` and the obc/python sender at the same time.

## Runtime files

The daemon stores received images and generated results under `/data`:

```text
/data/
  inbox/
    frame_<id>.jpg

  results/
    frame_<id>_mask.bin
    frame_<id>_meta.json

  tmp/
  logs/
```

Example result metadata:

```json
{
  "frame_id": 42,
  "input": "/data/inbox/frame_42.jpg",
  "result": "/data/results/frame_42_mask.bin",
  "width": 64,
  "height": 48,
  "bytes_per_pixel": 4,
  "size": 12288,
  "format": "rgba8_placeholder",
  "crc32": "A1B2C3D4",
  "backend": "placeholder_pl_snn",
  "status": "ok"
}
```

## Host-side UART test

Run the full-chain test from the host:

```sh
python3 send_file_full_chain.py 42 image.jpg \
  --port /dev/ttyUSB1 \
  --save-result result_42.bin
```

Check that nothing else owns the port:

```sh
lsof /dev/ttyUSB1
```

On the payload, watch daemon logs:

```sh
systemctl status payload-uart
journalctl -u payload-uart -f
```

## Developing a PetaLinux app

Create a new app:

```sh
petalinux-create apps --template install --name <app-name> --enable
```

Example:

```sh
petalinux-create apps --template install --name payload-uart --enable
```

Typical recipe location:

```text
project-spec/meta-user/recipes-apps/<app-name>/
```

Build only that app:

```sh
petalinux-build -c <app-name>
petalinux-build -c rootfs
```

## SNN / PL integration

Current backend:

```text
backend_dummy.c
```

This generates a deterministic placeholder bitmap so the full UART protocol can be tested before the real PL SNN exists.

Future backend:

```text
backend_pl.c
```

Expected future flow:

```text
process_frame(frame_id)
  read /data/inbox/frame_<id>.jpg
  decode JPEG
  preprocess to SNN input tensor
  write input to PL
  start SNN accelerator
  wait for completion
  read bitmap/mask output
  save /data/results/frame_<id>_mask.bin
  save /data/results/frame_<id>_meta.json
```

Possible PL access stages:

- Early development: `/dev/mem` + AXI-Lite register `mmap`.
- Better development: UIO + `mmap`.
- Final approach: kernel driver such as `/dev/payload_snn`.

## Recovery / update concept

The shared UART is used for U-Boot recovery before Linux boots.

Normal rule:

```text
Do not overwrite the QSPI golden BOOT.BIN during ordinary updates.
```

Files that may be repaired or updated:

- `/boot/image.ub`
- `/boot/boot.scr`
- PL bitstream file
- payload application binaries
- configuration files

Example U-Boot recovery flow:

```sh
setenv loadaddr 0x2000000
mmc dev 0
mmc rescan
loadx ${loadaddr}
fatwrite mmc 0:1 ${loadaddr} /boot/image.ub ${filesize}
reset
```

Host/OBC sends with XMODEM:

```sh
lrzsz-sx -X -b /path/to/image.ub < /dev/ttyUSB1 > /dev/ttyUSB1
```

## QSPI programming notes

To program QSPI, set TEB0724 to JTAG mode:

```text
J6:
  short pins 13-14
  short pins 15-16
```

After changing jumpers, reset with `S3`.

For normal operation, return to the QSPI boot jumper configuration used by the carrier board.

## Operational notes

- The payload UART daemon owns `/dev/ttyPS0` after Linux boots.
- Linux console and serial getty should not use the runtime UART.
- Ethernet is for development/debugging only.
- Restarting the daemon may clear in-memory state, but stored images/results remain under `/data`.
- Received images and result files should be treated as runtime data, not build artifacts.
- Generated PetaLinux directories should not be committed to Git.

