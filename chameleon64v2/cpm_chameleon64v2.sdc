# CP/M guest timing constraints for Turbo Chameleon V2.
# Loaded after the DeMiSTify board constraints (clk_50, host PLL clocks, spiclk).

set cpmpll  {guest|pll|altpll_component|auto_generated|pll1}
set hostpll {clocks|altpll_component|auto_generated|pll1}

# Controller (host PLL + SPI) and the CP/M core (50.4 MHz) are unrelated
# clock domains; crossings are synchronised.
set_clock_groups -asynchronous \
	-group [get_clocks [list clk_50 spiclk spiclkfast "${hostpll}|clk[*]"]] \
	-group [get_clocks "${cpmpll}|clk[*]"]

# SDRAM: SDRAM_CLK is clk[0], the controller runs on clk[1] (same 50.4 MHz).
set ram_out [get_ports {ram_d[*] ram_a[*] ram_ba[*] ram_ras ram_cas ram_we ram_ldqm ram_udqm}]
set_input_delay  -clock [get_clocks "${cpmpll}|clk[0]"] -reference_pin [get_ports {ram_clk}] -max 6.4 [get_ports {ram_d[*]}]
set_input_delay  -clock [get_clocks "${cpmpll}|clk[0]"] -reference_pin [get_ports {ram_clk}] -min 3.2 [get_ports {ram_d[*]}]
set_output_delay -clock [get_clocks "${cpmpll}|clk[0]"] -reference_pin [get_ports {ram_clk}] -max 1.5 $ram_out
set_output_delay -clock [get_clocks "${cpmpll}|clk[0]"] -reference_pin [get_ports {ram_clk}] -min -0.8 $ram_out
set_multicycle_path -from [get_clocks "${cpmpll}|clk[0]"] -to [get_clocks "${cpmpll}|clk[1]"] -setup 2
set_multicycle_path -from [get_clocks "${cpmpll}|clk[0]"] -to [get_clocks "${cpmpll}|clk[1]"] -hold 2

# VGA: signals only need to arrive together.
set_multicycle_path -to [get_ports {red[*] grn[*] blu[*] hsync_n vsync_n}] -setup 2
set_multicycle_path -to [get_ports {red[*] grn[*] blu[*] hsync_n vsync_n}] -hold 1

set_false_path -to [get_ports {sigma_l sigma_r iec_*_out rtc_cs flash_cs}]
set_false_path -from [get_ports {reset_btn freeze_btn nmi_in iec_present mmc_cd mmc_wp ir_data}]
