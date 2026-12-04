// Chameleon CP/M core - guest top (MiST-style interface for DeMiSTify).
// Z80 (T80s) + SDRAM + 80x25 text display + keyboards + SD disk images.
// See ARCHITECTURE.md for the I/O port map.
`timescale 1ns/1ps
module cpm_mist_top (
	input         CLOCK_27,
	output        LED,
	output  [5:0] VGA_R,
	output  [5:0] VGA_G,
	output  [5:0] VGA_B,
	output        VGA_HS,
	output        VGA_VS,
	input         SPI_SCK,
	inout         SPI_DO,
	input         SPI_DI,
	input         SPI_SS2,
	input         SPI_SS3,
	input         CONF_DATA0,
	input         SPI_SS4,
	output [12:0] SDRAM_A,
	inout  [15:0] SDRAM_DQ,
	output        SDRAM_DQML,
	output        SDRAM_DQMH,
	output        SDRAM_nWE,
	output        SDRAM_nCAS,
	output        SDRAM_nRAS,
	output        SDRAM_nCS,
	output  [1:0] SDRAM_BA,
	output        SDRAM_CLK,
	output        SDRAM_CKE,
	output        AUDIO_L,
	output        AUDIO_R,
	input  [63:0] C64_KEYS,
	input         C64_RESTORE_N,
	input         C64_FREEZE_N,
	input         C64_RESET_N,
	input         DBG_REQ,
	input         DBG_WE,
	input  [31:0] DBG_ADDR,
	input   [7:0] DBG_WDATA,
	output  [7:0] DBG_RDATA,
	output        DBG_ACK,
	input         UART_RX,
	output        UART_TX
);

assign AUDIO_L = 1'b0;
assign AUDIO_R = 1'b0;
assign UART_TX = 1'b1;
assign SDRAM_CKE = 1'b1;

// ------------------------------------------------------------------ clocks / reset
wire clk_sys, pll_locked;
pll_cpm pll (.inclk0(CLOCK_27), .c0(SDRAM_CLK), .c1(clk_sys), .locked(pll_locked));

// OSD config string (length in characters must match CONF_LEN)
localparam CONF_LEN = 148;
localparam [8*CONF_LEN-1:0] CONF_STR = {
	"CPM;;",
	"S0U,IMGDSKCPM,Drive A:;",
	"S1U,IMGDSKCPM,Drive B:;",
	"S2U,IMGDSKCPM,Drive C:;",
	"S3U,IMGDSKCPM,Drive D:;",
	"O12,Screen colour,White,Green,Amber;",
	"T0,Reset;",
	"V,v0.1"
};

wire [63:0] status;
wire  [1:0] buttons;
wire        key_pressed, key_extended, key_strobe;
wire  [7:0] key_code;

// SD block interface (4 images)
reg  [31:0] sd_lba = 0;
reg   [3:0] sd_rd = 0, sd_wr = 0;
wire  [3:0] sd_ack_x;
wire        sd_ack;
wire [16:0] sd_buff_addr;
wire  [7:0] sd_buff_dout;
wire        sd_buff_wr;
wire  [7:0] sd_buff_din;
wire  [3:0] img_mounted;
wire [63:0] img_size;

user_io #(.STRLEN(CONF_LEN), .SD_IMAGES(4), .PS2DIV(1000)) user_io (
	.conf_str(CONF_STR),
	.conf_chr(8'd0),
	.uci_dout(8'd0),
	.clk_sys(clk_sys),
	.clk_sd(clk_sys),
	.SPI_CLK(SPI_SCK),
	.SPI_SS_IO(CONF_DATA0),
	.SPI_MISO(SPI_DO),
	.SPI_MOSI(SPI_DI),
	.status(status),
	.buttons(buttons),
	.sd_lba(sd_lba),
	.sd_cnt(8'd1),
	.sd_rd(sd_rd),
	.sd_wr(sd_wr),
	.sd_ack(sd_ack),
	.sd_ack_x(sd_ack_x),
	.sd_conf(1'b0),
	.sd_sdhc(1'b1),
	.sd_dout(sd_buff_dout),
	.sd_dout_strobe(sd_buff_wr),
	.sd_din(sd_buff_din),
	.sd_buff_addr(sd_buff_addr),
	.img_mounted(img_mounted),
	.img_size(img_size),
	.key_pressed(key_pressed),
	.key_extended(key_extended),
	.key_code(key_code),
	.key_strobe(key_strobe),
	.leds(8'd0),
	.kbd_out_data(8'd0),
	.kbd_out_strobe(1'b0),
	.ps2_kbd_clk_i(1'b1),
	.ps2_kbd_data_i(1'b1),
	.ps2_mouse_clk_i(1'b1),
	.ps2_mouse_data_i(1'b1),
	.i2c_din(8'd0),
	.i2c_ack(1'b0),
	.i2c_end(1'b0),
	.serial_data(8'd0),
	.serial_strobe(1'b0)
);

// power-on: wait for the PLL, run the SDRAM init sequence, then release the Z80
reg  [12:0] por = 0;
wire        boot_done = (por == 13'h1fff);
always @(posedge clk_sys)
	if (!pll_locked) por <= 0;
	else if (!boot_done) por <= por + 1'd1;

wire user_reset = status[0] | buttons[1] | !C64_RESET_N;
reg [3:0] rst_sync = 4'hf;
always @(posedge clk_sys) rst_sync <= {rst_sync[2:0], user_reset | !boot_done};
wire reset = rst_sync[3];

// ------------------------------------------------------------------ Z80
wire        m1_n, mreq_n, iorq_n, rd_n, wr_n, rfsh_n;
wire [15:0] A;
wire  [7:0] cpu_do;
reg   [7:0] cpu_di;
reg         cen = 0;

T80s #(.Mode(0), .T2Write(1), .IOWait(1)) cpu (
	.RESET_n(!reset),
	.CLK(clk_sys),
	.CEN(cen),
	.WAIT_n(1'b1),
	.INT_n(1'b1),
	.NMI_n(1'b1),
	.BUSRQ_n(1'b1),
	.M1_n(m1_n),
	.MREQ_n(mreq_n),
	.IORQ_n(iorq_n),
	.RD_n(rd_n),
	.WR_n(wr_n),
	.RFSH_n(rfsh_n),
	.HALT_n(),
	.BUSAK_n(),
	.OUT0(1'b0),
	.A(A),
	.DI(cpu_di),
	.DO(cpu_do)
);

// ------------------------------------------------------------------ memory map
reg        rom_en = 1;
reg  [3:0] bank = 0;
reg  [7:0] bootrom [0:4095];
initial $readmemh("rtl/bootrom.hex", bootrom);
reg  [7:0] rom_q;
always @(posedge clk_sys) rom_q <= bootrom[A[11:0]];

wire       mem_rd  = !mreq_n && !rd_n && rfsh_n;
wire       mem_wr  = !mreq_n && !wr_n;
wire       rom_sel = rom_en && (A[15:12] == 4'h0);
wire [3:0] mbank   = (A[15:14] == 2'b11) ? 4'd0 : bank;

// ------------------------------------------------------------------ SDRAM
// One Z80 byte per 16-bit word (low byte). Word address {bank, A}.
reg  [23:0] ram_addr = 0;
reg   [7:0] ram_din = 0;
reg         ram_we = 0, ram_ce = 0, ram_ref = 0;
wire [15:0] ram_dout;

sdram sdram (
	.sd_addr(SDRAM_A), .sd_data(SDRAM_DQ), .sd_ba(SDRAM_BA),
	.sd_cs(SDRAM_nCS), .sd_we(SDRAM_nWE), .sd_ras(SDRAM_nRAS), .sd_cas(SDRAM_nCAS),
	.sd_dqml(SDRAM_DQML), .sd_dqmh(SDRAM_DQMH),
	.init(!pll_locked), .clk(clk_sys),
	.bs(2'b01), .addr(ram_addr), .din({8'h00, ram_din}), .dout(ram_dout),
	.refresh(ram_ref), .ce(ram_ce), .we(ram_we)
);

// USB debug bridge (same toggle handshake as the C64 core)
reg  [2:0] dbg_req_s = 0;
reg        dbg_ack_r = 0;
reg  [7:0] dbg_rd = 0;
assign DBG_RDATA = dbg_rd;
assign DBG_ACK   = dbg_ack_r;
wire dbg_pending = (dbg_req_s[2] != dbg_ack_r);

reg  [1:0] owner = 0;       // 0 cpu, 1 dbg, 2 refresh
reg  [3:0] rcnt = 0;
reg        busy = 0;
reg        served = 0;      // the current Z80 memory cycle has been done
reg  [7:0] ram_q = 0;
reg  [8:0] ref_timer = 0;
wire       cpu_mem_req = (mem_rd || mem_wr) && !served && !(mem_rd && rom_sel);

reg  [7:0] last_out_port = 0, last_out_data = 0;

always @(posedge clk_sys) begin
	dbg_req_s <= {dbg_req_s[1:0], DBG_REQ};
	if (rd_n && wr_n) served <= 0;
	ref_timer <= ref_timer + 1'd1;

	if (!busy) begin
		ram_ce <= 0; ram_ref <= 0; ram_we <= 0;
		if (!ram_ce && !ram_ref) begin
			if (!boot_done) begin
				// SDRAM init: the controller needs a stream of cycles to run its mode setup
				if (ref_timer[3:0] == 0) begin ram_ref <= 1; owner <= 2'd2; busy <= 1; rcnt <= 0; end
			end else if (cpu_mem_req) begin
				ram_addr <= {4'h0, mbank, A};
				ram_din  <= cpu_do;
				ram_we   <= mem_wr;
				ram_ce   <= 1; owner <= 2'd0; busy <= 1; rcnt <= 0;
			end else if (dbg_pending && !DBG_ADDR[30]) begin
				ram_addr <= DBG_ADDR[23:0];
				ram_din  <= DBG_WDATA;
				ram_we   <= DBG_WE;
				ram_ce   <= 1; owner <= 2'd1; busy <= 1; rcnt <= 0;
			end else if (ref_timer == 0) begin
				// ~8 us between refreshes at 50.4 MHz
				ram_ref <= 1; owner <= 2'd2; busy <= 1; rcnt <= 0;
			end
		end
	end else begin
		rcnt <= rcnt + 1'd1;
		if (rcnt == 4'd8) begin
			busy <= 0; ram_ce <= 0; ram_ref <= 0; ram_we <= 0;
			case (owner)
				2'd0: begin ram_q <= ram_dout[7:0]; served <= 1; end
				2'd1: begin dbg_rd <= ram_dout[7:0]; dbg_ack_r <= ~dbg_ack_r; end
				default: ;
			endcase
		end
	end

	// debug window at 0x40000000: CPU bus state, no SDRAM access
	if (dbg_pending && DBG_ADDR[30] && !busy) begin
		case (DBG_ADDR[3:0])
			4'h0: dbg_rd <= A[7:0];
			4'h1: dbg_rd <= A[15:8];
			4'h2: dbg_rd <= {rom_en, 3'b0, bank};
			4'h3: dbg_rd <= {reset, served, busy, m1_n, mreq_n, iorq_n, rd_n, wr_n};
			4'h4: dbg_rd <= last_out_port;
			4'h5: dbg_rd <= last_out_data;
			default: dbg_rd <= 8'h00;
		endcase
		dbg_ack_r <= ~dbg_ack_r;
	end
end

// Z80 clock enable: ~4.2 MHz, held while a memory access is outstanding
reg [3:0] cdiv = 0;
wire stall = cpu_mem_req || (busy && owner == 2'd0);
always @(posedge clk_sys) begin
	cen <= 0;
	if (cdiv == 4'd11) begin
		if (!stall) begin cen <= 1; cdiv <= 0; end
	end else
		cdiv <= cdiv + 1'd1;
end

// ------------------------------------------------------------------ video
reg  pix_ce = 0;
always @(posedge clk_sys) pix_ce <= ~pix_ce;

reg  [11:0] vaddr = 0;
reg  [10:0] cursor = 0;
reg   [3:0] vctrl = 4'b0101;
reg  [11:0] blk_src = 0;
reg  [11:0] blk_cnt = 0;
reg   [7:0] blk_fill = 8'h20;
reg   [1:0] blk_cmd = 0;      // 0 idle, 1 fill, 2 copy
reg   [1:0] blk_phase = 0;
reg  [11:0] t_addr = 0;
reg   [7:0] t_din = 0;
reg         t_we = 0;
wire  [7:0] t_dout;
wire        vblank_pulse;
wire  [5:0] txt_r, txt_g, txt_b;
wire        txt_hs, txt_vs, txt_hb, txt_vb;

text80 video (
	.clk(clk_sys), .pix_ce(pix_ce),
	.a_addr(t_addr), .a_din(t_din), .a_we(t_we), .a_dout(t_dout),
	.cursor_pos(cursor), .vctrl(vctrl), .color(status[2:1]),
	.r(txt_r), .g(txt_g), .b(txt_b), .hs(txt_hs), .vs(txt_vs),
	.hblank(txt_hb), .vblank(txt_vb),
	.vblank_pulse(vblank_pulse)
);

// DeMiSTify OSD overlay (the guest has to mix the menu into its own video)
osd #(.OSD_COLOR(3'd4), .OSD_AUTO_CE(1'b0), .USE_BLANKS(1'b1), .OUT_COLOR_DEPTH(6)) osd (
	.clk_sys(clk_sys), .ce(pix_ce),
	.SPI_SCK(SPI_SCK), .SPI_SS3(SPI_SS3), .SPI_DI(SPI_DI),
	.rotate(2'b00),
	.R_in(txt_r), .G_in(txt_g), .B_in(txt_b),
	.HBlank(txt_hb), .VBlank(txt_vb), .HSync(txt_hs), .VSync(txt_vs),
	.R_out(VGA_R), .G_out(VGA_G), .B_out(VGA_B),
	.osd_enable()
);
assign VGA_HS = txt_hs;
assign VGA_VS = txt_vs;

// ------------------------------------------------------------------ keyboard queue
reg  [9:0] kfifo [0:15];
reg  [3:0] kf_wr = 0, kf_rd = 0;
wire       kf_empty = (kf_wr == kf_rd);
wire [9:0] kf_head = kfifo[kf_rd];

// ------------------------------------------------------------------ disk
reg  [8:0] dptr = 0;
wire [7:0] dbuf_q;
reg  [7:0] dbuf_wdata = 0;
reg        dbuf_we = 0;
reg  [1:0] dsel = 0;
reg        dbusy = 0, derr = 0, dwrite = 0, dacked = 0;
reg  [3:0] mounted = 0;
reg [23:0] dsize0 = 0, dsize1 = 0, dsize2 = 0, dsize3 = 0;
wire [23:0] dsize = (dsel == 2'd0) ? dsize0 : (dsel == 2'd1) ? dsize1 : (dsel == 2'd2) ? dsize2 : dsize3;

dpram #(.AW(9), .DW(8)) dbuf (
	.clk(clk_sys),
	.a_addr(dptr), .a_din(dbuf_wdata), .a_we(dbuf_we), .a_q(dbuf_q),
	.b_addr(sd_buff_addr[8:0]), .b_din(sd_buff_dout), .b_we(sd_buff_wr && dbusy && !dwrite), .b_q(sd_buff_din)
);

// ------------------------------------------------------------------ I/O bus
wire io_cyc = !iorq_n && m1_n;
wire io_rd  = io_cyc && !rd_n;
wire io_wr  = io_cyc && !wr_n;
reg  io_rd_d = 0, io_wr_d = 0;
reg  [7:0] io_q;
reg  [7:0] last_rd_port = 0;
reg  [7:0] tick = 0;
reg        led = 0;
assign LED = ~led;

always @(*) begin
	case (A[7:0])
		8'h82: io_q = t_dout;
		8'h85: io_q = {4'h0, vctrl};
		8'h8A: io_q = {7'd0, blk_cmd != 2'd0};
		8'h90: io_q = {7'd0, !kf_empty};
		8'h91: io_q = kf_head[7:0];
		8'h92: io_q = {kf_head[9:8], 6'd0};
		8'h98, 8'h99, 8'h9A, 8'h9B, 8'h9C, 8'h9D, 8'h9E, 8'h9F:
		       io_q = C64_KEYS[A[2:0]*8 +: 8];
		8'hA1: io_q = {4'h0, bank};
		8'hA2: io_q = tick;
		8'hB5: io_q = {mounted, 2'b00, derr, dbusy};
		8'hB7: io_q = dbuf_q;
		8'hB8: io_q = dsize[7:0];
		8'hB9: io_q = dsize[15:8];
		8'hBA: io_q = dsize[23:16];
		default: io_q = 8'hFF;
	endcase
end

always @(*) cpu_di = io_cyc ? io_q : (rom_sel ? rom_q : ram_q);

wire io_wr_start = io_wr && !io_wr_d;

always @(posedge clk_sys) begin
	io_rd_d <= io_rd;
	io_wr_d <= io_wr;
	t_we    <= 0;
	dbuf_we <= 0;
	if (io_rd) last_rd_port <= A[7:0];

	if (vblank_pulse) tick <= tick + 1'd1;     // 70 Hz frame counter

	// keyboard queue
	if (key_strobe && (kf_wr + 1'd1) != kf_rd) begin
		kfifo[kf_wr] <= {key_pressed, key_extended, key_code};
		kf_wr <= kf_wr + 1'd1;
	end

	if (reset) begin
		rom_en  <= 1;
		bank    <= 0;
		vctrl   <= 4'b0101;
		blk_cmd <= 0;
		led     <= 0;
	end else begin
		// ---- I/O writes (first clock of the cycle)
		if (io_wr_start) begin
			last_out_port <= A[7:0];
			last_out_data <= cpu_do;
			case (A[7:0])
				8'h80: vaddr[7:0] <= cpu_do;
				8'h81: vaddr[11:8] <= cpu_do[3:0];
				8'h82: begin t_addr <= vaddr; t_din <= cpu_do; t_we <= 1; vaddr <= vaddr + 1'd1; end
				8'h83: cursor[7:0] <= cpu_do;
				8'h84: cursor[10:8] <= cpu_do[2:0];
				8'h85: vctrl <= cpu_do[3:0];
				8'h86: blk_src[7:0] <= cpu_do;
				8'h87: blk_src[11:8] <= cpu_do[3:0];
				8'h88: blk_cnt[7:0] <= cpu_do;
				8'h89: blk_cnt[11:8] <= cpu_do[3:0];
				8'h8A: begin blk_cmd <= cpu_do[1:0]; blk_phase <= 0; end
				8'h8B: blk_fill <= cpu_do;
				8'hA0: rom_en <= !cpu_do[0];
				8'hA1: bank <= cpu_do[3:0];
				8'hB0: dsel <= cpu_do[1:0];
				8'hB1: sd_lba[7:0] <= cpu_do;
				8'hB2: sd_lba[15:8] <= cpu_do;
				8'hB3: sd_lba[23:16] <= cpu_do;
				8'hB4: sd_lba[31:24] <= cpu_do;
				8'hB5: if (!dbusy) begin
				           derr <= !mounted[dsel];
				           if (mounted[dsel] && (cpu_do[1:0] == 2'd1 || cpu_do[1:0] == 2'd2)) begin
				               dbusy <= 1; dacked <= 0; dwrite <= cpu_do[1];
				               if (cpu_do[1]) sd_wr[dsel] <= 1; else sd_rd[dsel] <= 1;
				           end
				       end
				8'hB6: dptr <= 0;
				8'hB7: begin dbuf_wdata <= cpu_do; dbuf_we <= 1; end
				8'hF0: led <= cpu_do[0];
				default: ;
			endcase
		end

		// buffer pointer advances after a write has been stored
		if (dbuf_we) dptr <= dptr + 1'd1;

		// ---- I/O read side effects, applied when the read cycle ends
		if (!io_rd && io_rd_d) begin
			case (last_rd_port)
				8'h82: vaddr <= vaddr + 1'd1;
				8'h91: if (!kf_empty) kf_rd <= kf_rd + 1'd1;
				8'hB7: dptr <= dptr + 1'd1;
				default: ;
			endcase
		end

		// ---- block fill / copy engine (owns the VRAM CPU port while busy)
		if (blk_cmd != 2'd0 && !io_wr_start) begin
			if (blk_cnt == 0) blk_cmd <= 0;
			else if (blk_cmd == 2'd1) begin
				t_addr <= vaddr; t_din <= blk_fill; t_we <= 1;
				vaddr <= vaddr + 1'd1; blk_cnt <= blk_cnt - 1'd1;
			end else if (blk_cmd == 2'd2) begin
				case (blk_phase)
					2'd0: begin t_addr <= blk_src; blk_phase <= 2'd1; end
					2'd1: blk_phase <= 2'd2;                       // VRAM read latency
					default: begin
						t_addr <= vaddr; t_din <= t_dout; t_we <= 1;
						vaddr <= vaddr + 1'd1; blk_src <= blk_src + 1'd1;
						blk_cnt <= blk_cnt - 1'd1; blk_phase <= 2'd0;
					end
				endcase
			end
		end else if (!(io_wr_start && A[7:0] == 8'h82))
			t_addr <= vaddr;                                    // idle: point at vaddr for port $82 reads
	end

	// ---- SD block transfer handshake
	if (dbusy) begin
		if (sd_ack_x[dsel]) begin sd_rd <= 0; sd_wr <= 0; dacked <= 1; end
		if (dacked && !sd_ack_x[dsel]) dbusy <= 0;
	end

	// mounted images and their sizes in 512-byte blocks
	if (img_mounted[0]) begin mounted[0] <= (img_size != 0); dsize0 <= img_size[32:9]; end
	if (img_mounted[1]) begin mounted[1] <= (img_size != 0); dsize1 <= img_size[32:9]; end
	if (img_mounted[2]) begin mounted[2] <= (img_size != 0); dsize2 <= img_size[32:9]; end
	if (img_mounted[3]) begin mounted[3] <= (img_size != 0); dsize3 <= img_size[32:9]; end
end

endmodule
