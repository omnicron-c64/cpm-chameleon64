# CP/M guest timing constraints for Turbo Chameleon V1.
# Loaded after the DeMiSTify board constraints (clk8, host PLL clocks, spiclk).

set cpmpll  {guest|pll|altpll_component|auto_generated|pll1}
set hostpll {clocks|altpll_component|auto_generated|pll1}

# Controller (host PLL + SPI) and the CP/M core (50.4 MHz) are unrelated
# clock domains; crossings are synchronised.
set_clock_groups -asynchronous \
	-group [get_clocks [list clk8 spiclk spiclkfast "${hostpll}|clk[*]"]] \
	-group [get_clocks "${cpmpll}|clk[*]"]

# SDRAM: SDRAM_CLK is clk[0], the controller runs on clk[1] (same 50.4 MHz).
set ram_out [get_ports {ram_data[*] ram_addr[*] ram_ba_* ram_ras_n ram_cas_n ram_we_n ram_ldqm ram_udqm}]
set_input_delay  -clock [get_clocks "${cpmpll}|clk[0]"] -reference_pin [get_ports {ram_clk}] -max 6.4 [get_ports {ram_data[*]}]
set_input_delay  -clock [get_clocks "${cpmpll}|clk[0]"] -reference_pin [get_ports {ram_clk}] -min 3.2 [get_ports {ram_data[*]}]
set_output_delay -clock [get_clocks "${cpmpll}|clk[0]"] -reference_pin [get_ports {ram_clk}] -max 1.5 $ram_out
set_output_delay -clock [get_clocks "${cpmpll}|clk[0]"] -reference_pin [get_ports {ram_clk}] -min -0.8 $ram_out
set_multicycle_path -from [get_clocks "${cpmpll}|clk[0]"] -to [get_clocks "${cpmpll}|clk[1]"] -setup 2
set_multicycle_path -from [get_clocks "${cpmpll}|clk[0]"] -to [get_clocks "${cpmpll}|clk[1]"] -hold 2

# VGA: signals only need to arrive together.
set_multicycle_path -to [get_ports {red[*] grn[*] blu[*] hsync_n vsync_n}] -setup 2
set_multicycle_path -to [get_ports {red[*] grn[*] blu[*] hsync_n vsync_n}] -hold 1

set_false_path -to [get_ports {sigma_l sigma_r}]
