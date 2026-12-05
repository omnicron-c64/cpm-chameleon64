#!/bin/bash
# Create / refresh the Chameleon CP/M project at /root/chameleon/cpm from the uploaded sources (/root/cpm_src).
set -e
C=/root/chameleon/cpm
S=/root/cpm_src
C64=/root/chameleon/c64
mkdir -p $C/rtl $C/firmware $C/chameleon64 $C/rom $C/tools
cd $C
[ -d .git ] || git init -q
ln -sfn ../DeMiSTify DeMiSTify

# --- project skeleton from the C64 port
sed 's/^PROJECT=c64/PROJECT=cpm/' $C64/Makefile > Makefile
cp $C64/project_defs.tcl $C64/project_files.rtl .
sed 's/c64_mist_top/cpm_mist_top/' $C64/demistify_config_pkg.vhd > demistify_config_pkg.vhd
[ -f firmware/overrides.c ] || echo '/* no firmware overrides for the CP/M core */' > firmware/overrides.c
sed -e 's/^#define ROM_REQUIRED/#undef ROM_REQUIRED/' \
    -e 's/^#define ROM_FILENAME.*/#define ROM_FILENAME "CPM     ROM"/' \
    -e 's/^#define CONFIG_DISKIMG_UNITS 1/#define CONFIG_DISKIMG_UNITS 4/' \
    -e 's/^#define CONFIG_AUTOSCANDOUBLER/#undef CONFIG_AUTOSCANDOUBLER/' \
    $C64/firmware/config.h > firmware/config.h

# --- board top (same Chameleon glue as the C64 port, new guest)
sed 's/c64_mist_top/cpm_mist_top/' $C64/chameleon64/chameleon64_top.vhd > chameleon64/chameleon64_top.vhd
cp $C64/chameleon64/chameleon_usb.vhd $C64/chameleon64/pll_8_27.vhd $C64/chameleon64/custom_defs.tcl chameleon64/
cp $S/chameleon64/cpm_chameleon64.sdc chameleon64/
cat > chameleon64/top.qip <<'EOF'
set_global_assignment -name VHDL_FILE [file join $::quartus(qip_path) "chameleon64_top.vhd"]
set_global_assignment -name VHDL_FILE [file join $::quartus(qip_path) "pll_8_27.vhd"]
set_global_assignment -name SDC_FILE [file join $::quartus(qip_path) "cpm_chameleon64.sdc"]
set_global_assignment -name VHDL_FILE [file join $::quartus(qip_path) chameleon_usb.vhd]
EOF
ln -sfn ../rtl chameleon64/rtl
python3 $S/tools/patch_iec.py

# --- guest RTL
cp $S/rtl/*.sv $S/rtl/*.v rtl/
cp $C64/rtl/mist/sdram.v rtl/
cp $C64/rtl/mist/mist-modules/user_io.v $C64/rtl/mist/mist-modules/osd.v rtl/
rm -rf rtl/T80; mkdir rtl/T80
cp /root/t80/T80*.vhd /root/t80/README rtl/T80/ 2>/dev/null || cp /root/t80/T80*.vhd rtl/T80/
cat > project.qip <<'EOF'
set_global_assignment -name SEARCH_PATH [file join $::quartus(qip_path) rtl]
set_global_assignment -name SYSTEMVERILOG_FILE [file join $::quartus(qip_path) rtl/cpm_mist_top.sv]
set_global_assignment -name VERILOG_FILE [file join $::quartus(qip_path) rtl/text80.v]
set_global_assignment -name VERILOG_FILE [file join $::quartus(qip_path) rtl/dpram.v]
set_global_assignment -name VERILOG_FILE [file join $::quartus(qip_path) rtl/sound.v]
set_global_assignment -name VERILOG_FILE [file join $::quartus(qip_path) rtl/pll_cpm.v]
set_global_assignment -name VERILOG_FILE [file join $::quartus(qip_path) rtl/sdram.v]
set_global_assignment -name VERILOG_FILE [file join $::quartus(qip_path) rtl/user_io.v]
set_global_assignment -name VERILOG_FILE [file join $::quartus(qip_path) rtl/osd.v]
set_global_assignment -name VHDL_FILE [file join $::quartus(qip_path) rtl/T80/T80_Pack.vhd]
set_global_assignment -name VHDL_FILE [file join $::quartus(qip_path) rtl/T80/T80_ALU.vhd]
set_global_assignment -name VHDL_FILE [file join $::quartus(qip_path) rtl/T80/T80_MCode.vhd]
set_global_assignment -name VHDL_FILE [file join $::quartus(qip_path) rtl/T80/T80_Reg.vhd]
set_global_assignment -name VHDL_FILE [file join $::quartus(qip_path) rtl/T80/T80.vhd]
set_global_assignment -name VHDL_FILE [file join $::quartus(qip_path) rtl/T80/T80s.vhd]
EOF

# --- tools, ROM, font
cp $S/tools/*.py tools/
cp $S/rom/*.asm rom/
cp $S/ARCHITECTURE.md .
python3 tools/mkfont.py /usr/share/consolefonts/Lat15-VGA16.psf.gz rtl/font8x16.hex
z80asm -l/tmp/monitor.lst -o rom/monitor.bin rom/monitor.asm > /tmp/z80asm.out 2>&1 || true
if [ -s /tmp/z80asm.out ]; then cat /tmp/z80asm.out; echo 'monitor: assembler reported problems'; exit 1; fi
python3 tools/bin2hex.py rom/monitor.bin rtl/bootrom.hex 8192

# --- OSD config string length must match CONF_LEN
python3 - <<'EOF'
import re
s = open('/root/chameleon/cpm/rtl/cpm_mist_top.sv').read()
block = s[s.index('CONF_STR = {'):s.index('};', s.index('CONF_STR = {'))]
n = sum(len(m) for m in re.findall(r'"([^"]*)"', block))
cur = int(re.search(r'localparam CONF_LEN = (\d+);', s).group(1))
if n != cur:
    s = s.replace(f'localparam CONF_LEN = {cur};', f'localparam CONF_LEN = {n};')
    open('/root/chameleon/cpm/rtl/cpm_mist_top.sv', 'w').write(s)
print(f'CONF_LEN = {n}' + ('' if n == cur else f' (was {cur}, fixed)'))
EOF
echo "setup ok"
