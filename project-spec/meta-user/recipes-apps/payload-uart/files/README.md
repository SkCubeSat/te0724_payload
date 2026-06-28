# payload-uart structured daemon

This is a structured split of the working single-file UART daemon.

## Files

- `payload-uart.c`: main daemon and command/state handling.
- `protocol.c/.h`: UART configuration, line I/O, formatted responses, command parser.
- `frame_store.c/.h`: receive raw JPEG bytes, CRC check, `.tmp` write, rename, JPEG marker check.
- `process_frame.c/.h`: high-level inference pipeline entry point.
- `backend_dummy.c/.h`: deterministic placeholder SNN/PL backend.
- `backend_pl.c/.h`: future real PL/SNN backend stub.
- `result_store.c/.h`: result binary/metadata save, result query, raw result transmit.
- `crc32.c/.h`: CRC32 update/compute/file helpers.
- `payload_common.c/.h`: shared constants, state names, data structures.
- `Makefile`: local/PetaLinux build helper.
- `payload-uart.bb.example`: example PetaLinux recipe body.

## Protocol flow

```text
Payload -> OBC:
PAYLOAD_READY

OBC -> Payload:
STATUS

Payload -> OBC:
IDLE

OBC -> Payload:
SEND 42 <jpeg_size> <jpeg_crc32>

Payload -> OBC:
READY

OBC -> Payload:
<raw JPEG bytes>

Payload -> OBC:
RX_OK 42
PROCESSING 42
RESULT_READY 42

OBC -> Payload:
GET_RESULT_INFO 42

Payload -> OBC:
RESULT_INFO 42 READY 12288 <result_crc32>

OBC -> Payload:
GET_RESULT 42

Payload -> OBC:
RESULT_READY 42 12288 <result_crc32>

OBC -> Payload:
READY

Payload -> OBC:
<12288 raw result bytes>

OBC -> Payload:
RESULT_RX_OK 42

Payload -> OBC:
IDLE
```

## Current backend

The current backend is `backend_dummy_run()`. It creates a deterministic 64x48 RGBA8 checkerboard output:

```text
64 * 48 * 4 = 12288 bytes
```

The result files are:

```text
/data/results/frame_<id>_mask.bin
/data/results/frame_<id>_meta.json
```

## Where to add PL/SNN later

Implement `backend_pl_run()` in `backend_pl.c`, then enable it by adding:

```text
-DUSE_PL_BACKEND
```

to the build flags. The daemon and UART protocol do not need to change.

Future `backend_pl_run()` should eventually do:

```text
JPEG/preprocessed tensor input ready
write input tensor to PL-accessible buffer
flush cache if required
start PL SNN through AXI-Lite register or driver ioctl
wait for done
read output bitmap
set output->data/size/width/height/crc32
```

## PetaLinux integration

Copy all `.c`, `.h`, and `Makefile` files into:

```text
project-spec/meta-user/recipes-apps/payload-uart/files/
```

Then update your recipe's `SRC_URI` with the list in `payload-uart.bb.example`, or replace your recipe with that example if your current service/install handling is elsewhere.

Build:

```bash
petalinux-build -c payload-uart
petalinux-build -c rootfs
petalinux-build
```
