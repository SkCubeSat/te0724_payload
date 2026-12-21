# RADSAT-SK2 • TE0724 SD card flashing manual

Use this procedure to provision one engineering, flight or spare card from an approved release on the team's private Google Drive. The commands run on an **x86-64 Linux laptop** using Bash, Python 3, util-linux and udev. The reference host is Arch Linux. Vivado and PetaLinux are unnecessary for the SD write.

> **The write destroys data on the selected device.** Keep the master card physically disconnected. Unplug all other removable storage, including USB drives. The tool can identify removable devices but cannot tell a USB stick from an SD reader. Stop if the identity is uncertain.

## 1. Download the release

Download both files from **one revision folder** on the team's Google Drive. If Drive bundles them into a ZIP, extract it first. Place the files together in a fresh local folder, for example `~/Downloads/TE0724-SD`. Keep the files on the laptop throughout the write.

| File | Purpose |
| --- | --- |
| `payload.img` | Raw disk image containing the partition table, FAT boot partition and ext4 Linux filesystem |
| `payload.json` | Matching byte count, partition table type, source capacity and SHA-256 digest |

Use the release approved for the board. If either file is missing, request the matching pair from the release owner. Keep the supplied filenames. A standalone FPGA bitstream, QSPI BOOT.BIN, individual partition dump or base PetaLinux WIC cannot substitute for this pair.

The SD image does not program QSPI. A blank board also needs its approved QSPI boot image programmed and verified separately before the boot test.

## 2. Verify the download on the laptop

Start in the repository root or the extracted `repo-kit` directory containing `tools/cards_v2.py`. Keep this terminal open for the following steps. Change the release folder path if needed.

```bash
repo="$PWD"
tool="$repo/tools/cards_v2.py"
release="$HOME/Downloads/TE0724-SD"
test -f "$tool" && cd "$release" && pwd
```

Check that the printed path is the folder containing the two downloaded files. If the command failed or printed nothing, correct the paths before continuing.

```bash
python3 - <<'PY'
import hashlib, json
from pathlib import Path
m = json.loads(Path("payload.json").read_text())
img = Path("payload.img")
if m["table"] not in ("dos", "gpt") or img.stat().st_size != m["bytes"] or m["bytes"] <= 0:
    raise SystemExit("STOP — image size or table mismatch")
h = hashlib.sha256()
with img.open("rb") as f:
    for chunk in iter(lambda: f.read(4 * 1024 * 1024), b""):
        h.update(chunk)
if h.hexdigest() != m["sha256"]:
    raise SystemExit("STOP — SHA-256 mismatch")
print("DOWNLOAD VERIFIED", h.hexdigest())
print("Table", m["table"], "Required bytes", m["bytes"])
PY
```

Continue only after **DOWNLOAD VERIFIED**. Compare the digest with the team's approved release record as well. A matching downloaded pair alone cannot establish who published it.

The reference DOS/MBR image ends after partition 2, roughly 6 GiB on the original 29 GiB card. For DOS, the target capacity in bytes must be at least the reported byte count. For a GPT source image the tool requires an exact capacity match. Extra space beyond the copied DOS image remains unallocated. No manual formatting or partition creation is needed.

## 3. Identify the target card

Disable desktop automount. Run the following command once **before** inserting the target and again **after** insertion.

```bash
lsblk -b -o NAME,PATH,TYPE,SIZE,MODEL,SERIAL,TRAN,RM,RO,FSTYPE,MOUNTPOINTS
```

Identify the newly appeared disk by reader, model and capacity. Confirm it is the intended target and `RO` is 0. Device names can change each time. The tool chooses the single eligible removable device automatically.

If the desktop mounted a partition, use **Unmount** in the file manager, or run this once for each mounted partition belonging to the card.

```bash
read -r -p 'Mounted SD partition path to unmount: ' part
udisksctl unmount -b "$part"
```

Repeat the listing. All mountpoints on the target must now be empty. Leave the card inserted. The utility expects a fresh blank or factory MBR card with 512-byte logical sectors. It protects existing Linux/ext4 cards, matching master partition sectors and GPT targets.

## 4. Write one card

Check the current directory again. Select exactly one role at the prompt below. The role labels the deployment log. All roles receive identical bytes when using the same release pair.

```bash
pwd
read -r -p 'Role (engineering, flight or spare): ' role
sudo python3 "$tool" write "$role"
```

1. Match the displayed device and capacity against your previous listing.
2. Wait for the image checksum check. At the erase prompt, verify the device and role again. If anything differs, press Ctrl+C before confirming.
3. Type the exact `ERASE` phrase printed by the tool. Leave the reader connected during writing, flushing and readback.
4. Wait for `VERIFIED` followed by the correct role and SHA-256. A progress bar reaching 100% is insufficient. If interrupted or if the tool reports a mismatch, isolate the card and do not boot it.

## 5. Verify after reinsertion, before first boot

Once the writer has exited successfully, safely remove the card, reinsert it and repeat the device and unmount checks. Verify it in the same terminal.

```bash
lsblk -o NAME,PATH,SIZE,MODEL,FSTYPE,MOUNTPOINTS
sudo python3 "$tool" verify "$role"
sudo tail -n 2 deployment.jsonl
```

Expect partition 1 to be `vfat` and partition 2 to be `ext4`. The reference layout is about 2 GiB and 4 GiB respectively. Confirm the second `VERIFIED` digest matches the approved release. The comparison covers exactly the image length. Linux changes the filesystem on first boot, so later whole-image checks can differ.

Label the card with its role, physical card ID and release. Record the board serial, image hash and both verification results. Remove the card before starting another. For the next target repeat steps 3–5, including the role prompt.

## 6. Test the provisioned board

1. With board power off, insert the verified card. Confirm QSPI provisioning and normal QSPI boot selection. Connect only one clone at a time to the development network until duplicate IP addresses and cloned identities are resolved.
2. Use the full project checkout with the approved camera test pair restored. The documentation kit alone contains the flasher. The UART test also needs the SNN sources and test assets listed in the [main README](../README.md#cold-boot-regression).
3. Close serial terminals. Use a USB UART adapter that stays connected with the board powered off. In a shell at the project root run the following, replacing the example port with the actual adapter.

```bash
cd te0724_snn_bringup
ls -l /dev/ttyUSB*
python3 -u payload_auto/cold_test.py --port /dev/ttyUSB0
```

Power up only when the script prompts you. For the approved camera JPEG, record the two final lines.

```text
PASS UART JPEG -> 384 bytes CRC32=BF7D29E7 cloud=1344/3072
PASS cold boot + UART camera regression <id>
```

Record the frame ID with the board and card IDs. The readback proves the image was copied correctly. The cold test verifies startup and the camera processing path on that board. Flight acceptance is a separate team decision.

## Troubleshooting

| Symptom | Action |
| --- | --- |
| Size or digest mismatch | Download both files again from the same approved release. Keep the original manifest unchanged. |
| Tool finds zero or multiple devices | Disconnect other storage. Check the reader and try a supported removable USB SD reader. |
| Existing clone or Linux card protected | Use verify for an unbooted clone, or obtain a fresh approved target. Keep the protections enabled. |
| Card too small or write protected | Check the adapter lock and byte capacity. Replace the target if needed. |
| Readback fails | Quarantine the card. Check the reader and use a fresh card for another attempt. |
| No startup markers | Check QSPI, boot selection, SD insertion and UART port before changing the image. |
| UART test fails after boot | Save the console log and follow [board diagnostics](../README.md#board-diagnostics). |

## Release owner checklist

- Keep the disk image on restricted Google Drive storage. It can contain credentials, SSH keys and historical camera data. Review and provision board-specific identities before operational use.
- For a new release, cleanly shut down the audited master. In a new private directory with sufficient free space, connect only the unmounted master and run `sudo python3 "$tool" capture` using the absolute tool path defined in step 2. Confirm the device and type `CAPTURE`. Wait for `CAPTURE VERIFIED`, then disconnect and protect the master.
- Capture creates root-owned private files. Use an authorized account with read access to upload the matching pair. Keep the exact filenames in a versioned folder. Record the digest, revision, QSPI compatibility and camera test asset location separately in the approved release record.
- Keep `deployment.jsonl` with the team's deployment records. Keep images, manifests containing local deployment details and device logs outside Git.
