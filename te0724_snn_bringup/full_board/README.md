# Full frame bridge for the TE0724 I33

Extract in te0724_snn_bringup alongside the passing full_snn_bram, ps_replay and mask_patch directories. Use a separate copy of the working zsys PS replay project. Keep the same original external sources and the same GPIO base and PS settings.

1. Run python3 full_board/test.py --check-only and python3 full_board/sim.py in the Vivado shell. Expect PASS bridge frame58. Record PL cycles for hardware comparison.
2. Source full_board/setup.tcl in Vivado. Remove the old ps_mask_bridge_0 instance in the copy. Connect the bridge control input to snn_gpio/gpio_io_o, its readback output to snn_gpio/gpio2_io_i, and its clk and resetn to the same nets as snn_gpio/s_axi_aclk and s_axi_aresetn. Keep snn_gpio and its PS bus connection. A legacy VIO may still show the separate 4x4 replay.
3. Source full_board/build.tcl. Check the integrated timing report, including setup, hold and clock constraints, and the utilization report. Use the bitstream path printed for this run and matching probes. Boot from QSPI, pause in U-Boot, program the PL via JTAG and close the serial terminal.
4. Run python3 full_board/test.py --port /dev/ttyUSB1. Allow time for 3072 serial GPIO writes followed by 384 byte selections and reads. The script reads base.txt in full_board and expects the 5346 signature. It saves hardware_mask.bin. The selected score defaults to row 24, column 32. Use --pixel 0 through 3071 to sample a different score on a new inference.

## Protocol

The 32-bit AXI GPIO output controls the bridge. Each word must be stable for at least four PL clocks. The U-Boot command interval easily exceeds this. Writes to the upper nibble switch modes. Zero selects status. F then zero clears the input pointer and loader fault while idle. For each pixel alternate 1 and 2 in the upper nibble, with red in bits 7..0, green 15..8 and blue 23..16. Each change loads all three bytes even for identical pixels. After 3072 pixels, issue mode 3 with the desired score index in bits 11..0, then return to zero. The status page shows signature 5346 in the upper half, job number in bits 15..8, fault in bit 2, busy in bit 1 and done in bit 0. Check job advancement as well as done.

Mode 4 reads the mask byte addressed by bits 8..0. Allow a synchronous RAM read before sampling. Mode 5 gives busy cycles including output streaming. Modes 6 and 7 return score low and high respectively, with ticks in bits 15..8 of mode 7. Mode 8 returns the output and input byte counts in the high and low halfwords. Return to zero when done. If the host is interrupted while reading another page, reprogram the development bitstream at U-Boot to restore the initial GPIO state.

The host compares all mask bytes and one signed 40-bit score with the Python reference. Time in seconds equals cycles divided by the actual running FCLK_CLK0 frequency in Hz. Throughput of this serial bring-up path is separate from PL execution time.
