# Build environment and private assets

## PetaLinux 2024.2

The existing team container assumes `plnx-2204` is already built. Set the host directories to match your workstation. The following uses the original layout with the checkout below the projects directory.

```bash
base="$HOME/petalinux"
docker run --rm -it \
  -v "$base/2024.2:/opt/petalinux:rw" \
  -v "$base/projects:/work" \
  -v "$base/petalinux_downloads:/work/downloads" \
  -v /etc/passwd:/etc/passwd:ro -v /etc/group:/etc/group:ro \
  -e HOME=/work -w /work -u "$(id -u):$(id -g)" \
  plnx-2204 bash -lc 'source /opt/petalinux/settings.sh && bash'
```

Change into the mounted project containing `project-spec/` before running `petalinux-build`. Use `petalinux-build -c payload-uart` and `petalinux-build -c rootfs` only to rebuild the base recipe and filesystem. The deployed SNN override uses the separate runtime package.

For a controlled base boot-image build with matching hardware export and generated files, use the original packaging command below.

```bash
petalinux-package --boot \
  --fsbl images/linux/zynq_fsbl.elf \
  --fpga images/linux/system.bit \
  --u-boot
```

Keep the approved recovery image separate from new outputs. Confirm the board revision, recovery procedure and image provenance before any QSPI changes. Packaging does not flash hardware.

## Restore the matching SNN assets

Paths below are relative to `te0724_snn_bringup/`. Restore only the inputs needed for the task. Keep the checksums with the release. The source importer deliberately omits these assets.

| Task | Required local inputs |
| --- | --- |
| Cold test only | `payload_auto/out/input.jpg` and `payload_auto/out/expected.mask` |
| Warm test only | Same pair under `uart_snn/out/` |
| Rebuild runtime | Approved JPEG, `outputs3_conv1_bias/ann_weights.npz`, `linux_replay/payload/A.rgb` |
| Generate frame 58 | Same weights and `cnn_nunet_cloud_data/Data/Train_data/4864_4864/valid/image/58.png` |
| Small RTL tests | Generated frame 58 reference plus `mask_patch/runs/frame/commands.txt`, `mask_patch/runs/crop_b/commands.txt` and `mask_patch/runs/crop_b/crop.png` |
| Vivado bridge setup | Matching `parameters.vhd`, `conv2_parameters.vhd` and `head_parameters.vhd` under `mask_patch/runs/frame/`, plus the working zsys design with snn_gpio |

Use the active BRAM engine only. Review `full_board/setup.tcl` before running it in a development copy. It expects an existing block design. For a new bitstream, review the boot filename, size, checksums, kernel marker and launcher together before deployment.
