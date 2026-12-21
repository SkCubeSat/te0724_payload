# TE0724 temporary UART bench test

Extract in te0724_snn_bringup. Requires the camera run of snn_image/out/image-test.tar.gz
with RGB CRC BB62CB2B and mask CRC BF7D29E7. Keep the original camera archive.
Run on Arch with Python 3, GCC, Docker and network access.

    bash uart_snn/build.sh
    scp -O uart_snn/bench.sh uart_snn/out/uart-test.tar.gz petalinux@192.168.1.50:~/

Use only trusted test files and a bench Zynq with verified SNN configuration and clock.
Disconnect the OBC. Close minicom. No other accelerator users. In an SSH terminal:

    cd ~
    sudo sh bench.sh

Type YES. The local JPEG regression must pass before the original service stops.
Wait for the bench UART message, then from the Arch project root in another terminal:

    python3 uart_snn/send.py --port /dev/ttyUSB1

The host sends the original JPEG over serial. The daemon never reads the host reference.
It invokes the camera build's snn_infer twice (decode, rgb). Each result is compared
with the Python reference on Arch. The host saves a verified mask in uart_snn/out.
Use a new positive frame ID each time. Default is Unix seconds. The daemon keeps
files in the printed /data/uart-snn.*/data/{inbox,results} folders. Monitor free space.
End the test with Ctrl+C in SSH, then verify systemctl is-active payload-uart.
If interrupted unexpectedly ensure uart-snn is gone before sudo systemctl start payload-uart.
Reboot also restores normal startup. No changes to boot, installed unit or recipe.

## Wire format
115200 8N1. Host sends CRLF lines. SEND id decimal_size hex_crc32, wait READY,
then exactly size raw bytes (max 8 MiB). Wait RX_OK, PROCESSING, RESULT_READY.
GET_RESULT_INFO id returns RESULT_INFO id READY 384 CRC. GET_RESULT id returns
RESULT_READY id 384 CRC. Host sends READY then reads exactly 384 bytes, checks
CRC32 and sends RESULT_RX_OK id. Wait IDLE. CRC is the same as Python zlib.crc32.
Mask bit x%8 in byte 8*y+x/8 (integer division) means cloud if set. No header.
GET_RESULT can retry a saved result. No new SEND while waiting for result ACK.
Bench disables ENTER_UPDATE_MODE. Do not use a legacy fixed-size RGBA receiver.

## Limits
Synchronous operations, no STATUS during processing. Ten-second receive idle timeout.
Use trusted JPEG input only. Worker runs as root using /dev/mem. Alarm is not
protection against a stalled hardware bus. No permanent deployment, storage quota,
power-loss recovery or flight fault management. Test UART with USB adapter only.
The original dummy daemon returns after the bench session. Do not install this
source tree directly into the original BitBake recipe.
