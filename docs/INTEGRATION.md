# RADSAT-SK2 SNN integration baseline

The team reports a successful OBC integration test. The numerical UART results below are from the laptop regression. Record the actual OBC run, board serial, release identifiers and anomalies separately. The rebuilt Vivado project is a development candidate. Flight qualification is outstanding.

## Interfaces

The ARM Cortex-A9 runs PetaLinux and handles UART, CRC-32, storage, JPEG decoding and box averaging. The camera regression converted a 2048 × 1536 JPEG to 64 × 48 RGB888. The processor submits 3,072 pixels and retrieves 384 mask bytes. The accelerator runs ten ticks independently.

The GPIO peripheral connects through the PS M_AXI_GP0 port and AXI interconnect. Use one owner at a time. The Linux client maps the control register at `0x41200000` and reads `0x41200008`. It polls with a ten-second inference deadline. See `te0724_snn_bringup/snn_image/infer.c` and `te0724_snn_bringup/full_board/full_bridge.vhd`.

| Control bits 31–28 | Action |
| --- | --- |
| F then 0 | Clear loader while idle, select status |
| 1 and 2 alternating | Accept one RGB pixel per opcode change. R occupies bits 7–0, G bits 15–8 and B bits 23–16. Hold for at least four PL edges |
| 3 then 0 | Start after 9,216 bytes. Bits 11–0 select a debug score. Poll for a new job ID with done set, busy and fault clear |
| 4 | Select mask byte 0–383 in bits 8–0. Allow synchronous read latency |
| 5 | Read busy cycles |
| 6 and 7 | Read signed score low 32 bits, then high 8 bits with ticks in bits 15–8 |
| 8 | Read output byte count in upper half and input byte count in lower half |

Return to page zero. Status bits 31–16 hold 0x5346, bits 15–8 hold the job ID and bits 2–0 hold fault, busy and done. For external UART framing and mask packing see the [protocol](../README.md#uart-exchange).

## Network

The shared VHDL engine executes two stride-one padded 3 × 3 spiking convolutions (3 → 6 and 6 → 6 channels), then a 1 × 1 weighted readout (6 → 1). Only the first convolution uses biases. Each input intensity p emits a spike when floor((t+1)p/255) exceeds floor(tp/255) for t from 0 to 9. Signed 16-bit weights and membranes use eight fractional bits. Each event fires on a strict sum above 256 and resets the potential to zero. A 5-bit count buffer preserves first-layer spikes per tick. The 40-bit score accumulates second-layer spike contributions. A nonnegative score gives cloud bit 1.

## Regression evidence

| Test | Recorded result |
| --- | --- |
| Linux A–B–A | Frame 58 CRC 642B41DF, frame 0 CRC EF71859C, frame 58 CRC 642B41DF |
| Cold start with laptop and camera JPEG | BF7D29E7, 1,344 cloud pixels out of 3,072 |
| Earlier reconstruction | Generated a bitstream in Vivado 2024.2.2. The fresh Git checkout needs separate verification |

## Open issues

- The December 15 reconstructed implementation failed setup at 100 MHz. WNS was −6.201 ns, TNS was −410.936 ns and 125 endpoints failed. Review the src-to-dst address path and memory paths. Timing for the board's original deployed bitstream is unresolved.
- Six critical warnings referenced a removed u_ila_0. Review the frequency-meter clock and unconstrained I/O too. Keep the existing deployed image separate from the rebuilt bitstream.
- Fault recovery and storage retention need further verification. Review vendor licenses, trained parameters and Linux credentials before distribution.
- The audited image.ub digest is cc0ea268d88397c7391297ee92978de7750481a1988568b453aab6841d6c49b8. The source directory SNN_payload contained this image. A matching file alone does not establish a reproducible Linux build. Restore the matching private hardware handoff, boot files and runtime override for deployment.
