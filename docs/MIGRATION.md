# TE0724 source review

Run the following from the unpacked kit with Python 3.11 or newer. Use a private laptop directory. The original projects stay in place. The default source parent is ~/petalinux/projects. Set --projects to override it.

```bash
python3 stage.py
python3 stage.py --apply
cd ~/te0724-review
sha256sum -c hardware/inputs.sha256
```

The staging tool reads approved paths from your local projects. The kit includes the exported block design Tcl and no original source tree. Review every SKIP. The importer checks 11 known SHA-256 values from the December 15 inventory and refuses drift. It also copies the local TE0724_10_1I board directory and the two Trenz IP directories. Their contents are hashed at staging time only. The tool does not alter an existing Git checkout, execute Vivado, program a board or upload anything.

## Resolve Linux provenance

The preview checks several project folders and prints image.ub hashes and payload recipe counts. Compare the hash with the audited /boot/image.ub. Even an exact match proves only that the built file matches. Check build records, recipes and configuration before selecting sources. No Linux tree is copied by default. To include a confirmed project, set LINUX_PROJECT to its absolute path and use a new output directory.

```bash
python3 stage.py --linux "${LINUX_PROJECT:?Set the confirmed Linux project path}" --out ~/te0724-with-linux --apply
```

This places project-spec and available .petalinux metadata at the review root. The hardware handoff directory is excluded. Restore the matching hardware handoff separately before building Linux. The observed plnx_te0724 system.xsa SHA-256 was 213c242d39bc66f496413c0a6ea249a143e15cf444ddd0ca6983315ad5e30136. Its relationship to the deployed system remains unverified. Keep deployment images and test data in private release storage.

## Recreate hardware

Use Vivado 2024.2.2 from a fresh shell in the staged directory after verifying the hashes. Review the Tcl before executing.

```bash
bash tools/recreate.sh
```

The script uses the uploaded zsys_bd.tcl to create a new block design and wrapper under vivado-work. The saved original zsys.bd is retained for comparison only. It omits obsolete patch tops and the previous incremental checkpoint. Inspect ip_status.rpt and the block diagram. Verify xc7z010clg400-1, zsys_wrapper, FCLK0 configured for 100 MHz, the two Trenz IPs and the PS mapping of snn_gpio at 0x41200000. Run synthesis and implementation, check timing and DRC, then repeat the hardware regression on development hardware before designating a release. Project creation alone does not validate the bitstream. Do not replace the deployed image or boot marker automatically.

## Before merging into Git

Keep this tree private until reviewed. Check Trenz redistribution terms and retain license notices. The three parameter VHDL packages encode model values. Review permission to publish them. If restricted, supply them privately at the exact same paths with the recorded checksums. Review environment files, Linux configuration, keys and absolute paths. Check that the copied board and IP folders include the necessary definitions. Compare with an existing repository on a review branch. Merge ignore rules instead of overwriting existing ones. Preserve unrelated files and Git history.

The staging tool and its source manifest cover known filenames only. The scripts and tests may need private assets listed in BUILD.md. An absent optional script can affect those tests. An existing project may require further local files. The documented hardware recreation is a proposed clean build and has not been tested under Vivado here.

The Bash launcher checks the manifest and looks under `/opt/Xilinx/Vivado/2024.2`. Set `VIVADO_ROOT` for another installation. It loads settings64.sh when present, then checks the project and IP report after Vivado exits. No board connection is required. The source importer excludes Subversion metadata.
