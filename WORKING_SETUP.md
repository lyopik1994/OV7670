# Working Setup

This file fixes the current known-good hardware and HDL configuration so the working state is easy to restore after later experiments.

## Verified Working State

- Date verified: 2026-04-16
- Status: live video from OV7670 is displayed on the monitor through SDRAM and VGA
- Visual confirmation: hand is visible in the live frame
- Preserved reference bitstream: `release/OV7670_working_2026-04-16.sof`
- Sobel-enabled build for testing: `release/OV7670_sobel_live_2026-04-16.sof`

## Hardware

- FPGA board: Altera Cyclone IV board V3.0
- FPGA device: `EP4CE6E22C8`
- Camera: OV7670
- SDRAM chip on board: `HY57V641620F(L/S)TP-H`
- VGA output: single-bit `R/G/B` outputs from `top_module.v` to the board VGA pins

## Clocking

- Base input clock on `clk`: 50 MHz
- Camera XCLK: 24 MHz from `dcm_24MHz.v`
- VGA pixel clock: 25 MHz from `dcm_25MHz.v`
- SDRAM controller clock: 100 MHz from `dcm_133MHz.v`

Note: `dcm_133MHz.v` is a historical filename. In the current Quartus-generated PLL file it produces 100 MHz, not 133 MHz.

## SDRAM Configuration

The controller is adapted for `HY57V641620F` in `sdram_controller.v`.

- Address interface: 12 row address pins plus 2 bank bits
- Burst/page size: `256` words
- Power-up delay: `200 us`
- Refresh interval: `15.625 us`
- CAS latency: `3`
- Mode register: full-page, sequential burst, CL3

Important lines are in `sdram_controller.v` around the `PAGE_WORDS`, timing constants, and `MODE_REG` definitions.

## Camera Register Set

The active SCCB register sequence is in `camera_interface.v`.

Key assumptions in the current working setup:

- RGB output enabled with RGB565 packing
- PCLK disabled during horizontal blanking
- TSLB byte ordering explicitly set
- Windowing registers are fixed for the current module
- Scaling-related registers are kept at the current values because this set already produces a valid live image on hardware
- Mirror mode is enabled with register `1E = 23`

Useful register entries to review first if image quality is tuned later:

- `12 = 04`
- `15 = 20`
- `40 = D0`
- `3A = 04`
- `17/18/32 = 14/02/80`
- `19/1A/03 = 03/7B/0A`
- `70/71/72/73/A2 = 3A/35/11/F0/02`
- `1E = 23`
- `69 = 06`

## Frame Buffering

The current working frame path is defined in `sdram_interface.v`.

- Camera writes are aligned to a true camera frame boundary before display starts
- Raw video uses double-buffered SDRAM banks
- VGA reads only from the display bank, not from the bank currently being written
- Sobel data is stored in a separate SDRAM region

This alignment step is the reason the image no longer appears split into several screen regions.

## Files That Matter

- `top_module.v`: top-level wiring
- `OV7670.qsf`: board pinout and IO standards
- `camera_interface.v`: OV7670 initialization and pixel capture
- `sdram_controller.v`: SDRAM timings for `HY57V641620F`
- `sdram_interface.v`: frame buffering and bank switching
- `vga_interface.v` and `vga_core.v`: 640x480 VGA output
- `asyn_fifo.v`: CDC FIFOs
- `sobel_convolution.v`: edge-detection pipeline

## Runtime Controls

- `key[0]`: increase Sobel threshold
- `key[1]`: decrease Sobel threshold
- `key[2]`: toggle raw video / Sobel display

## Current Known Issues

- Raw live video is working
- Image quality still has visible noise and color imbalance
- Sobel path still has timing debt in Quartus and is not yet considered fully closed for worst-case timing

## Recovery Procedure

If later experiments break the image:

1. Restore the HDL files listed above.
2. Rebuild with the current `OV7670.qsf`.
3. If needed, reprogram the FPGA with `release/OV7670_working_2026-04-16.sof`.
4. Only after raw video is back, continue tuning OV7670 color registers or Sobel timing.
