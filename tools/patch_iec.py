#!/usr/bin/env python3
"""Connect the Chameleon IEC bus (ATN, CLK, DATA, SRQ) to the CP/M guest.
Patches the CP/M project's copies of chameleon64_top.vhd and demistify_config_pkg.vhd
(generated from the C64 port by setup.sh); the C64 project is not touched."""
import re
P = '/root/chameleon/cpm/'

def patch(path, pairs):
    s = open(P + path, newline='').read()
    crlf = '\r\n' in s
    s = s.replace('\r\n', '\n')
    for a, b in pairs:
        if isinstance(a, re.Pattern):
            s, n = a.subn(b, s)
            assert n == 1, (path, a.pattern, n)
        else:
            assert s.count(a) == 1, (path, a, s.count(a))
            s = s.replace(a, b)
    if crlf: s = s.replace('\n', '\r\n')
    open(P + path, 'w', newline='').write(s)

patch('chameleon64/chameleon64_top.vhd', [
    ("\tsignal iec_clk_out_r : std_logic;\n",
     "\tsignal iec_clk_out_r : std_logic;\n"
     "\tsignal iec_srq_in : std_logic;\n"
     "\tsignal iec_srq_out : std_logic;\n"
     "\tsignal iec_srq_out_r : std_logic;\n"),
    ("\t\t\tiec_atn_out_r<=iec_atn_out;\n",
     "\t\t\tiec_atn_out_r<=iec_atn_out;\n\t\t\tiec_srq_out_r<=iec_srq_out;\n"),
    (re.compile(r"--\s*iec_srq_out : in std_logic := '1';"), "iec_srq_out => iec_srq_out_r,"),
    (re.compile(r"iec_clk_in => iec_clk_in\s*\n--\s*iec_srq_in => iec_srq_in"),
     "iec_clk_in => iec_clk_in,\n\t\tiec_srq_in => iec_srq_in"),
    (re.compile(r"\tiec_atn_out<='1';\n\tiec_dat_out<='1';\n\tiec_clk_out<='1';\n"),
     "\t-- IEC lines are driven by the CP/M guest\n"),
    ("\t\tUART_RX => '1',\n\t\tUART_TX => open\n\t);",
     "\t\tUART_RX => '1',\n\t\tUART_TX => open,\n"
     "\t\tIEC_ATN_O => iec_atn_out,\n\t\tIEC_CLK_O => iec_clk_out,\n"
     "\t\tIEC_DAT_O => iec_dat_out,\n\t\tIEC_SRQ_O => iec_srq_out,\n"
     "\t\tIEC_ATN_I => iec_atn_in,\n\t\tIEC_CLK_I => iec_clk_in,\n"
     "\t\tIEC_DAT_I => iec_dat_in,\n\t\tIEC_SRQ_I => iec_srq_in\n\t);"),
])

patch('demistify_config_pkg.vhd', [
    (re.compile(r"UART_TX\s*: OUT STD_LOGIC\n"),
     "UART_TX    : OUT STD_LOGIC;\n"
     "\t\t\tIEC_ATN_O  : OUT STD_LOGIC;\n\t\t\tIEC_CLK_O  : OUT STD_LOGIC;\n"
     "\t\t\tIEC_DAT_O  : OUT STD_LOGIC;\n\t\t\tIEC_SRQ_O  : OUT STD_LOGIC;\n"
     "\t\t\tIEC_ATN_I  : IN STD_LOGIC;\n\t\t\tIEC_CLK_I  : IN STD_LOGIC;\n"
     "\t\t\tIEC_DAT_I  : IN STD_LOGIC;\n\t\t\tIEC_SRQ_I  : IN STD_LOGIC\n"),
])
print("IEC wired to the guest")
