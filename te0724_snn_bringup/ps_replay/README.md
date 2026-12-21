# TE0724 processor-driven patch replay

This is a bring-up peripheral for the known 4×4 A/B jobs. Use the same trained packages and corrected conv1 source as the A–B–A XSim pass. The original ROM replay instance can coexist with it, subject to timing and utilization. Use a development copy of the I33 Vivado project with the original zsys_wrapper top.

From the bring-up root, run `python3 ps_replay/board_test.py --check-only`. Source setup.tcl in the Vivado project. Run Connection Automation on snn_gpio/S_AXI with processing_system7_0/M_AXI_GP0, using FCLK_CLK0. In the block diagram connect gpio_io_o to control, gpio2_io_i to readback, and the same nets as the GPIO s_axi_aclk and s_axi_aresetn to the bridge clk and resetn. Expand the GPIO interface pins to see individual buses. Keep both channels internal. Assign the peripheral address in PS Data. Source build.tcl. Review timing and implementation reports.

With the board paused in U-Boot, program the reported PL bitstream over JTAG. Keep U-Boot running. Close the serial terminal and run the host test at the base in base.txt. This uses the ARM running U-Boot's memory commands. Host UART traffic and command latency are part of this procedure; elapsed wall time does not measure accelerator performance.

## Register use

Channel 1 (base + 0) is the 32-bit PS output. Channel 2 (base + 8) reads the 32-bit PL output. Reset defaults to control word zero. Both GPIO and bridge must share a clock and synchronous active-low reset. Bit 27 enables writing one RAM address and can stay high between successive loads. Repeated writes to the same address with stable data are idempotent. Bits 16..8 address RAM and 7..0 are the command. Bits 26..17 hold the launch count. Bit 31 starts a job on a rising edge while idle. Only validated streams ending with an end-tick command are supported. Keep load disabled during launch.

Bits 29..28 select the readback page. Page 0 holds signature 0x534E, an 8-bit job counter, six zero bits, busy and done. Page 1 holds accepted count in bits 25..16 and the mask in bits 15..0. Page 2 holds the low 32 score bits. Page 3 holds ticks in bits 15..8 and the high 8 score bits in bits 7..0. The host returns to page 0 after each read sequence. The job counter allows short runs to finish between serial polls.

A signature mismatch before the first write means the test stopped before loading commands. Check the mapped base, selected bitstream, PS clock, reset, channel direction and UART prompt. If a test was interrupted during readback selection, programming the development bit again initializes the control word. A 'timed out' after launch includes the last status word. For a result mismatch, compare the printed accepted count, ticks, mask and score with XSim in that order.
