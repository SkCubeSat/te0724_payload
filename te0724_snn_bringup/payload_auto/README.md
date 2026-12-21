# Autonomous TE0724 engineering deployment

Scope: the exact SD/QSPI setup with boot.scr importing uEnv.txt, matching prior hook,
root=/dev/mmcblk0p2 rw rootwait, and the 14bc44a6d595 SNN bitstream. Do not install
on another configuration. Keep power stable during installation. Keep the OBC
disconnected. Exit any bench script and leave the original service active.

1. In te0724_snn_bringup, run python3 payload_auto/build.py. This uses the local
   trusted uart_snn/out/uart-test.tar.gz from the passing camera test.
2. scp -O payload_auto/auto.tar.gz petalinux@192.168.1.50:~/
3. On the board over SSH, save a second copy of the boot hook and stage:
   
       cp /boot/uEnv.txt ~/uEnv.before-snn.txt
       dir=$(mktemp -d "$HOME/auto.XXXXXX")
       tar -xzf ~/auto.tar.gz -C "$dir" && sudo sh "$dir/manage.sh" install

   Only after STAGED, run sudo poweroff and wait for shutdown. The original service
   is intentionally stopped until cold boot. Do not run the previous bench scripts.
4. With JTAG disconnected, USB UART connected, Minicom closed, adapter still
   enumerated, start python3 payload_auto/cold_test.py --port /dev/ttyUSB1 on Arch
   before applying power. The test sends nothing until it sees SNN_FPGA_OK and
   PAYLOAD_READY. If boot logs are unavailable, verify status over SSH before
   using python3 uart_snn/send.py --port /dev/ttyUSB1 after startup.
5. Diagnostics and rollback on the board:
   
       sudo sh /opt/te0724-snn/manage.sh status
       sudo sh /opt/te0724-snn/manage.sh rollback

   Rollback restores the original uEnv.txt and dummy service. Cold boot afterwards.
   App and records stay on disk. Installation refuses to overwrite those paths.
   If boot fails, power off, mount both partitions on a Linux host, copy the ext4
   partition's opt/te0724-snn/previous.env over uEnv.txt at the FAT root, remove
   only etc/systemd/system/payload-uart.service.d/70-snn.conf on ext4, sync and
   unmount both partitions. boot.scr, image.ub, BOOT.BIN and QSPI are untouched.

The boot hook sets the board's previously observed bootargs with one extra token
on successful programming. If Linux drops it, service startup is blocked. No
automatic fallback to dummy masks. Firmware bytes are checked by SHA256 under
Linux after FPGA programming. Without the local staging binary, the first install
trusts the board copy after checking the prefix and length. This is not secure boot.
The Linux clock, reset and signature checks reduce risk but cannot prevent a stalled
bus. The real camera self-test occupies one FPGA job on each service start, with
temporary output in /run. PAYLOAD_READY comes from the daemon after the test.
Production traffic is still UART-triggered. Data goes under /data/snn-v1/{inbox,results}.
Keep unique frame IDs across reboots. Preserve storage headroom. No automatic
file deletion or retry after an explicit startup gate failure. Bench limitations
remain, including privileged execution, /dev/mem, disabled ENTER_UPDATE_MODE,
synchronous processing, and no recovery of an interrupted job.
