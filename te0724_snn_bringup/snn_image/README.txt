TE0724 bench test for the existing 0x41200000 bridge. No service or boot changes.
From te0724_snn_bringup, with the same Python environment used for linux_replay:
bash snn_image/build.sh
scp -O snn_image/out/image-test.tar.gz snn_image/test.sh petalinux@192.168.1.50:~/

After verifying the loaded full-frame configuration and clock, with no other
FPGA users active, on the board as petalinux:
sh ~/test.sh
Type YES only after verifying this boot. Uses sudo for /dev/mem. No UART traffic.
Leave ~/snn_test and its existing A/B files in place. A fresh image.* result
directory is created there on every run. Use trusted lab files only.
For a camera sample repeat with bash snn_image/build.sh /path/to/camera.jpg
Default JPEG is a 512x384 re-encode of A. Host and board use the same C decoder.
The golden hardware mask is computed by evaluate_full_snn.py from host-decoded RGB.
JPEG changes pixels. A JPEG mask may differ from the original lossless A mask.

Direct usage in ~/snn_test, with executable from the extracted result directory:
./snn_infer decode frame.jpg fresh.rgb
sudo ./snn_infer rgb fresh.rgb fresh.mask
Use the actual path to the executable. Output filenames must be new.
Decode before sudo. Uses full-image rectangular bin averaging, ignores orientation
metadata, stretches to 4:3, accepts 8-bit single-scan grayscale/YCbCr/RGB JPEG
up to 16 MiB, 16 MP, each dimension <=8192 and at least 64x48.
Masks use row-major LSB first, one for cloud. The 10 s job deadline cannot
protect against a stalled bus. No flight fault management is included.
