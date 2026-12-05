## --------------------------------------------------------------------------
## Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
## Engineer:       Person D (game logic and integration)
## Create Date:    2026-12-04
## Design Name:    pacman
## Module Name:    pacman.xdc (constraints for pacman_imp)
## Project Name:   FPGA Pac-Man (simple version)
## Target Devices: Digilent Cmod A7-35T (xc7a35tcpg236-1)
## Tool versions:  Vivado 2026.1
## Description:
##   Pin and clock constraints, copied in style from Digilent's
##   Cmod-A7-Master.xdc, plus the standalone (flash) lines from
##   Lecture 10.  All pins are LVCMOS33.
## Revision:
## Revision 0.02 - VGA moved to the 2-bit course VGA Pmod on JA
## Revision 0.01 - File Created
## Additional Comments:
##   Only the 12 MHz input clock is constrained.  Vivado derives the
##   25.2 MHz MMCM output clock (CLKOUT0) from it automatically.
## --------------------------------------------------------------------------

## 12 MHz clock (DIP pin "GCLK", FPGA pin L17)
set_property -dict { PACKAGE_PIN L17   IOSTANDARD LVCMOS33 } [get_ports { sysclk_i }]; #IO_L12P_T1_MRCC_14 Sch=gclk
create_clock -period 83.333 -name sysclk [get_ports sysclk_i];

## On-board buttons (active high): BTN0 = reset, BTN1 = start
set_property -dict { PACKAGE_PIN A18   IOSTANDARD LVCMOS33 } [get_ports { btn_i[0] }]; #IO_L19N_T3_VREF_16 Sch=btn[0]
set_property -dict { PACKAGE_PIN B18   IOSTANDARD LVCMOS33 } [get_ports { btn_i[1] }]; #IO_L19P_T3_16 Sch=btn[1]

## On-board LEDs: led_o[0] = PLAYING, led_o[1] = GAME OVER or WIN
set_property -dict { PACKAGE_PIN A17   IOSTANDARD LVCMOS33 } [get_ports { led_o[0] }]; #IO_L12N_T1_MRCC_16 Sch=led[1]
set_property -dict { PACKAGE_PIN C16   IOSTANDARD LVCMOS33 } [get_ports { led_o[1] }]; #IO_L13P_T2_MRCC_16 Sch=led[2]

## External direction buttons (active low, button to GND).
## The internal pull-up is enabled, so no external resistor is needed.
## dir_btn_i[3] = up    -> DIP pin 1 (pio1)
## dir_btn_i[2] = down  -> DIP pin 2 (pio2)
## dir_btn_i[1] = left  -> DIP pin 3 (pio3)
## dir_btn_i[0] = right -> DIP pin 4 (pio4)
set_property -dict { PACKAGE_PIN M3    IOSTANDARD LVCMOS33  PULLUP true } [get_ports { dir_btn_i[3] }]; #IO_L8N_T1_AD14N_35 Sch=pio[01]
set_property -dict { PACKAGE_PIN L3    IOSTANDARD LVCMOS33  PULLUP true } [get_ports { dir_btn_i[2] }]; #IO_L8P_T1_AD14P_35 Sch=pio[02]
set_property -dict { PACKAGE_PIN A16   IOSTANDARD LVCMOS33  PULLUP true } [get_ports { dir_btn_i[1] }]; #IO_L12P_T1_MRCC_16 Sch=pio[03]
set_property -dict { PACKAGE_PIN K3    IOSTANDARD LVCMOS33  PULLUP true } [get_ports { dir_btn_i[0] }]; #IO_L7N_T1_AD6N_35 Sch=pio[04]

## Course VGA Pmod (VGA mini-lab handout): 2-bit resistor DAC per color,
## plugs straight into Pmod JA. 8 signals = the 8 JA I/O pins.
## !!! CHECK THIS PIN ORDER against the XDC in the VGA mini-lab template and
## !!! copy the template's order if it differs (only these 8 lines change).
set_property -dict { PACKAGE_PIN G17   IOSTANDARD LVCMOS33 } [get_ports { vga_red_o[0] }];   #IO_L5N_T0_D07_14 Sch=ja[1]
set_property -dict { PACKAGE_PIN G19   IOSTANDARD LVCMOS33 } [get_ports { vga_red_o[1] }];   #IO_L4N_T0_D05_14 Sch=ja[2]
set_property -dict { PACKAGE_PIN N18   IOSTANDARD LVCMOS33 } [get_ports { vga_green_o[0] }]; #IO_L9P_T1_DQS_14 Sch=ja[3]
set_property -dict { PACKAGE_PIN L18   IOSTANDARD LVCMOS33 } [get_ports { vga_green_o[1] }]; #IO_L8P_T1_D11_14 Sch=ja[4]
set_property -dict { PACKAGE_PIN H17   IOSTANDARD LVCMOS33 } [get_ports { vga_blue_o[0] }];  #IO_L5P_T0_D06_14 Sch=ja[7]
set_property -dict { PACKAGE_PIN H19   IOSTANDARD LVCMOS33 } [get_ports { vga_blue_o[1] }];  #IO_L4P_T0_D04_14 Sch=ja[8]
set_property -dict { PACKAGE_PIN J19   IOSTANDARD LVCMOS33 } [get_ports { vga_hsync_o }];    #IO_L6N_T0_D08_VREF_14 Sch=ja[9]
set_property -dict { PACKAGE_PIN K18   IOSTANDARD LVCMOS33 } [get_ports { vga_vsync_o }];    #IO_L8N_T1_D12_14 Sch=ja[10]

## Standalone operation from the quad-SPI flash (Lecture 10)
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
set_property BITSTREAM.CONFIG.CONFIGRATE 33 [current_design]
set_property CONFIG_MODE SPIx4 [current_design]
