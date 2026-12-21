# TE0724 SNN cloud detection payload

The Trenz TE0724 (Zynq-7010) receives one JPEG at a time over UART and returns a **64 × 48 cloud mask in 384 bytes**. The ARM processor runs PetaLinux, decodes the JPEG and manages the link. The FPGA runs a fixed-point spiking neural network (SNN) for ten ticks.

**Integration status** — The team reports successful OBC integration. The reconstructed 100 MHz build failed setup timing. See [architecture, test evidence and open issues](docs/INTEGRATION.md) before deployment.

## Start here

| Goal | Where to start |
| --- | --- |
| Recreate the Vivado design | [Source review and recreation](docs/MIGRATION.md) |
| Flash an SD card from Google Drive | [SD card flashing manual](docs/SD_FLASHING.md) |
| Test a provisioned board | [Cold-boot regression](#cold-boot-regression) |
| Integrate the OBC | [UART exchange](#uart-exchange) and [mask format](#mask-format) |
| Inspect a failure | [Board diagnostics](#board-diagnostics) |
| Rebuild the software or simulate RTL | [Development builds](#development-builds) |

For deployment, obtain the matching `payload.img` and `payload.json` pair plus test assets from the team's controlled Google Drive folder. Record the board ID and image revision with each run. Confirm QSPI is already provisioned before using a cloned SD card. Keep only one board with the same development IP on the bench network at a time.

## Cold-boot regression

Use a Linux host with Python 3 and a USB UART adapter that stays enumerated while the payload is powered off. Close any serial terminal. Run from the repository root with the board off. Replace the port if needed.

The host needs the approved camera pair in `payload_auto/out/input.jpg` and `payload_auto/out/expected.mask` under the SNN directory. Restore these from the matching test package or follow the runtime build below.

```bash
cd te0724_snn_bringup
ls -l /dev/ttyUSB*
port=/dev/ttyUSB0
python3 -u payload_auto/cold_test.py --port "$port"
```

Power on when the script prints `Power on now`. It waits up to 180 seconds for `SNN_FPGA_OK` followed by `PAYLOAD_READY` before transmitting. The final lines for the approved 177,533-byte JPEG should look like this.

```text
PASS UART JPEG -> 384 bytes CRC32=BF7D29E7 cloud=1344/3072
PASS cold boot + UART camera regression <id>
```

The client checks both the transfer CRC and every mask byte against the reference. It saves the received bytes in `payload_auto/out/cold-<id>.mask`. For an already running, idle board, use the following command from the same directory with the matching pair in `uart_snn/out/`.

```bash
python3 uart_snn/send.py --port "$port"
```

That client saves `uart_snn/out/<id>.mask`. Both scripts use a fixed test image. Give every new transfer a unique ID, including after reboot.

## UART exchange

Use **115200 baud, 8N1, no flow control**. U-Boot owns the shared UART during startup. Keep host TX silent until the daemon emits `PAYLOAD_READY`. Use ASCII control lines ending in CRLF. Read binary sections by exact byte count, even when the data contains line breaks or zero bytes. Never append a delimiter to binary data.

| Step | OBC → payload | Payload → OBC |
| --- | --- | --- |
| 1 | Wait silently | `PAYLOAD_READY` |
| 2 | `PING` | `PONG` |
| 3 | `STATUS` | `IDLE` |
| 4 | `SEND <id> <size> <jpeg_crc>` | `READY` |
| 5 | Exactly `<size>` JPEG bytes | `RX_OK <id>`, then `PROCESSING <id>`, then `RESULT_READY <id>` on separate lines |
| 6 | `GET_RESULT_INFO <id>` | `RESULT_INFO <id> READY 384 <mask_crc>` |
| 7 | `GET_RESULT <id>` | `RESULT_READY <id> 384 <mask_crc>` |
| 8 | `READY` | Exactly 384 mask bytes |
| 9 | After CRC verification, `RESULT_RX_OK <id>` | `IDLE` |

Use a positive decimal 32-bit unsigned ID and a decimal JPEG length of at most 8 MiB. CRC fields are IEEE CRC-32 over the corresponding raw bytes, formatted as eight uppercase hexadecimal digits. The JPEG and the mask have different CRCs. If reception fails, withhold the success acknowledgement. Once the daemon is idle, query the existing ID before submitting a new job.

## Mask format

The OBC receives **raw bytes without a filename or header**. The board stores a result as `.bin` and the laptop uses `.mask`. Both contain the same packed bits. The FPGA configuration file also ends in `.bin` and serves a different purpose.

Rows run top to bottom, with eight bytes per row. Columns run left to right. Bit 0 of byte 0 represents the top-left pixel. Bit 7 of byte 383 represents the bottom-right pixel. A set bit means cloud and a clear bit means clear sky.

```python
def cloud_at(mask: bytes, row: int, col: int) -> int:
    if len(mask) != 384 or not (0 <= row < 48 and 0 <= col < 64):
        raise ValueError("Invalid mask length or pixel coordinates")
    return (mask[8 * row + col // 8] >> (col % 8)) & 1
```

## Boot and inference

1. QSPI provides the recovery boot chain, including the FSBL and U-Boot. Preserve the known-good QSPI image during routine SD updates.
2. The SD FAT partition contains `boot.scr`, `uEnv.txt`, `image.ub` and the active FPGA image. The tested configuration loads `snn-14bc44a6d595.bin` and passes `te0724.snn=14bc44a6d595` to Linux. The ext4 root filesystem is on partition 2.
3. The systemd drop-in `/etc/systemd/system/payload-uart.service.d/70-snn.conf` starts `/opt/te0724-snn/start.sh`. The launcher checks the boot marker, checksums, hardware status and camera self-test before executing `uart-snn`.
4. The daemon owns `/dev/ttyPS0`. It validates the JPEG CRC, stores the input and calls `snn_infer`. The processor converts the image to 9,216 bytes of row-major RGB888. It uses the AXI GPIO bridge at `0x41200000` through `/dev/mem` to load the frame and read the FPGA result.
5. The payload stores the mask and metadata before returning the result to the OBC. The application data link points to `/data/snn-v1/`.

| Persistent file under `/data/snn-v1/` | Contents |
| --- | --- |
| `inbox/frame_<id>.jpg` | Received image |
| `results/frame_<id>_mask.bin` | Packed mask |
| `results/frame_<id>_meta.json` | Result metadata, format and CRC |

## Board diagnostics

Use Ethernet for diagnostics. Obtain credentials through the team's private channel. Verify the SSH host key against the board inventory, especially after reprovisioning.

```bash
ssh petalinux@192.168.1.50
```

On the board, inspect the active service and the current boot.

```sh
cat /proc/cmdline
systemctl cat payload-uart --no-pager
systemctl show payload-uart -p ActiveState -p NRestarts -p ExecStart --no-pager
sudo journalctl -u payload-uart -b --no-pager
df -h /data /boot
```

Look for `SNN_SELFTEST_PASS camera mask BF7D29E7`, an active service and zero unexpected restarts. If kernel text appears during a transfer, verify `console=null systemd.show_status=false` and check for a serial getty. Keep the deployed quiet UART settings when updating the SD card. The earlier `payload_auto/auto.env` alone omits these settings.

## Source layout

For migration and asset restoration, see `docs/MIGRATION.md` and `docs/BUILD.md` in the repository kit.

PetaLinux sources at the repository root are optional until their origin is confirmed. Keep the SNN directories together because the scripts share relative paths.

| Path | Responsibility |
| --- | --- |
| `project-spec/` | PetaLinux configuration, recipes and base system |
| `hardware/test_board/` | Board definition, Trenz IP, constraints, exported block design and recreation Tcl |
| `te0724_snn_bringup/full_snn_bram/` | Active full-frame engine, block RAM and simulation |
| `te0724_snn_bringup/full_board/` | PS–PL bridge, Vivado integration and board tests |
| `te0724_snn_bringup/full_frame_ref/` | Python reference and mask comparison |
| `te0724_snn_bringup/snn_image/` | JPEG conversion and ARM inference client |
| `te0724_snn_bringup/uart_snn/` | Active C daemon, protocol and host client |
| `te0724_snn_bringup/payload_auto/` | Startup checks, packaging and cold test |
| `te0724_snn_bringup/uart_quiet/` | Shared UART configuration and recovery |

## Development builds

### Base system

In the team's PetaLinux 2024.2 environment, run from the project root containing `project-spec/`.

```bash
petalinux-build
petalinux-package wic --bootfiles "BOOT.BIN image.ub boot.scr"
```

The WIC command assumes the boot files already exist. The resulting base image still needs the matching SNN configuration, quiet UART settings, application and systemd override. Rebuilding the original `payload-uart` recipe alone does not reproduce the tested deployment.

### Runtime package

From the repository root, use Linux, Python 3 with NumPy and Pillow, GCC and Docker with network access. Restore the matching weights at `outputs3_conv1_bias/ann_weights.npz` and frame 58 at `linux_replay/payload/A.rgb` relative to the SNN directory. Set `CAMERA_JPEG` to the absolute path of the approved test JPEG.

```bash
cd te0724_snn_bringup
bash snn_image/build.sh "${CAMERA_JPEG:?Set CAMERA_JPEG to the approved test JPEG}" &&
bash uart_snn/build.sh &&
python3 payload_auto/build.py
```

This creates `payload_auto/auto.tar.gz` and populates the two host test directories. Packaging checks reference values and leaves the board unchanged. Use the matching deployment procedure before installing on new hardware.

### RTL regression

In a Vivado 2024.2 shell, start in `te0724_snn_bringup/` with the weights, validation image 58 and the A/B patch fixtures restored. Keep the generated parameters and reference data paired with their model revision.

```bash
python3 full_frame_ref/reference.py generate --out full_frame_runs/frame58 &&
python3 full_snn_bram/run.py small &&
python3 full_snn_bram/run.py frame
```

| Recorded test input | Expected mask CRC-32 | Additional check |
| --- | --- | --- |
| Validation frame 58 | `642B41DF` | 1,070 cloud pixels, score[1568] = −1,241 |
| Validation frame 0 | `EF71859C` | score[1568] = −3,373 |
| Camera regression JPEG | `BF7D29E7` | 1,344 cloud pixels, 43.75% |

Use the frame 58 → frame 0 → frame 58 sequence to check repeatability. The first and last outputs must match. Preserve the commit, configuration image checksum, board identifier and test log for each hardware run.
