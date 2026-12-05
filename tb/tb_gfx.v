// Testbench: gfx_video display path (fetch, line buffers, shifter, palette) on sdram_ctl.
//  - bank 255 filled with pseudo-random plane words; every pixel of frame 2 is checked
//    against the colour index decoded from those words, and its RGB against the palette
//  - meanwhile gdc single-word writes (as the Z80 word port does) go to bank 0 and are
//    checked with cpu reads afterwards; the longest gdc wait is reported
// Run: iverilog -g2012 -o tbg tb/tb_gfx.v tb/sdram_model.v rtl/sdram_ctl.v rtl/gfx_video.v && vvp tbg
`timescale 1ns/1ps
module tb_gfx;
	reg clk = 0;
	always #9.92 clk = ~clk;

	reg init = 1;
	wire ready;
	wire [12:0] sa; wire [15:0] sd; wire [1:0] sba;
	wire cs, we_n, ras, cas, dqml, dqmh;

	reg         cpu_req = 0;
	reg  [23:0] cpu_addr = 0;
	wire        cpu_ack;
	wire [15:0] cpu_dout;
	wire        vid_req, vid_ack;
	wire [23:0] vid_addr;
	wire  [2:0] vid_len;
	reg         gdc_req = 0;
	reg  [23:0] gdc_addr = 0;
	reg  [15:0] gdc_word = 0;
	wire        gdc_ack;
	wire        rd_valid; wire [1:0] rd_cli; wire [2:0] rd_idx; wire [15:0] rd_data;

	sdram_ctl dut (
		.clk(clk), .init(init), .ready(ready),
		.sd_addr(sa), .sd_data(sd), .sd_ba(sba), .sd_cs(cs), .sd_we(we_n),
		.sd_ras(ras), .sd_cas(cas), .sd_dqml(dqml), .sd_dqmh(dqmh),
		.cpu_req(cpu_req), .cpu_we(1'b0), .cpu_addr(cpu_addr), .cpu_din(16'd0),
		.cpu_bs(2'b11), .cpu_ack(cpu_ack), .cpu_dout(cpu_dout),
		.vid_req(vid_req), .vid_addr(vid_addr), .vid_len(vid_len), .vid_ack(vid_ack),
		.gdc_req(gdc_req), .gdc_we(1'b1), .gdc_addr(gdc_addr), .gdc_len(3'd0),
		.gdc_din({112'd0, gdc_word}), .gdc_wen(8'h01), .gdc_ack(gdc_ack),
		.rd_valid(rd_valid), .rd_cli(rd_cli), .rd_idx(rd_idx), .rd_data(rd_data)
	);
	sdram_model ram (.clk(clk), .a(sa), .ba(sba), .cs_n(cs), .ras_n(ras), .cas_n(cas),
		.we_n(we_n), .dqml(dqml), .dqmh(dqmh), .dq(sd));

	// text80 timing: pix_ce every other clock, 800 x 449
	reg pix_ce = 0;
	reg [9:0] hc = 0; reg [8:0] vc = 0;
	always @(posedge clk) begin
		pix_ce <= ~pix_ce;
		if (pix_ce) begin
			if (hc == 799) begin hc <= 0; vc <= (vc == 448) ? 0 : vc + 1; end
			else hc <= hc + 1;
		end
	end

	reg reset = 1, fen = 0;
	wire g_act; wire [3:0] g_idx; wire [5:0] g_r, g_g, g_b;
	wire [15:0] fsum; wire [8:0] flines;
	wire [11:0] pal_rq;
	gfx_video gv (
		.clk(clk), .reset(reset), .enable(fen), .pix_ce(pix_ce), .hc(hc), .vc(vc),
		.base(24'hFF0000),
		.vid_req(vid_req), .vid_addr(vid_addr), .vid_len(vid_len), .vid_ack(vid_ack),
		.rd_valid(rd_valid), .rd_cli(rd_cli), .rd_idx(rd_idx), .rd_data(rd_data),
		.pal_we(1'b0), .pal_idx(4'd0), .pal_rgb(12'd0), .pal_ridx(4'd0), .pal_rq(pal_rq),
		.g_act(g_act), .g_idx(g_idx), .g_r(g_r), .g_g(g_g), .g_b(g_b),
		.frame_sum(fsum), .lines_done(flines)
	);

	function [17:0] midx(input [23:0] wa);
		midx = {wa[23:22], wa[15:9], wa[8:0]};
	endfunction
	function [15:0] pword(input integer i);      // plane word i of bank 255
		pword = (i * 16'hA3C5) ^ (i >> 3) ^ 16'h3C96;
	endfunction
	function [3:0] expect_idx(input integer x, input integer y);
		integer g, p;
		begin
			g = y * 160 + (x / 16) * 4;
			for (p = 0; p < 4; p = p + 1)
				expect_idx[p] = pword(g + p) >> (x % 16);
		end
	endfunction
	function [11:0] pal_default(input [3:0] i);
		pal_default = gv.pal_default(i);
	endfunction

	integer i, errors = 0, checked = 0, frame = 0;
	reg [9:0] h_d; reg [8:0] v_d; reg checking = 0;
	reg [11:0] c;

	// pixel check: g_* seen at a pix_ce edge belong to the hc/vc of the previous pix_ce
	always @(posedge clk) if (pix_ce) begin
		h_d <= hc; v_d <= vc;
		if (checking && h_d < 640 && v_d < 400) begin
			c = pal_default(expect_idx(h_d, v_d));
			if (!g_act || g_idx !== expect_idx(h_d, v_d) ||
			    g_r !== {c[11:8], c[11:10]} || g_g !== {c[7:4], c[7:6]} || g_b !== {c[3:0], c[3:2]}) begin
				errors = errors + 1;
				if (errors < 10) $display("pixel %0d,%0d: idx %h want %h act %b", h_d, v_d, g_idx, expect_idx(h_d, v_d), g_act);
			end
			checked = checked + 1;
		end
		if (checking && (h_d >= 640 || v_d >= 400) && g_act) begin
			errors = errors + 1;
			if (errors < 10) $display("g_act outside at %0d,%0d", h_d, v_d);
		end
	end

	// gdc writer: one word every ~150 clocks (like the Z80 port), longest wait
	integer gw = 0, gwait = 0, gworst = 0, gn = 0;
	reg gdc_run = 0;
	always @(posedge clk) begin
		if (gdc_req) begin
			gwait = gwait + 1;
			if (gdc_ack) begin
				gdc_req <= 0;
				if (gwait > gworst) gworst = gwait;
				gn = gn + 1;
				gw = 0;
			end
		end else if (gdc_run && gn < 2000) begin
			gw = gw + 1;
			if (gw == 150) begin
				gdc_addr <= 24'h000400 + gn; gdc_word <= gn * 16'h0101 ^ 16'h5AA5;
				gdc_req <= 1; gwait = 0;
			end
		end
	end

	initial begin
		for (i = 0; i < 64000; i = i + 1) ram.mem[midx(24'hFF0000 + i)] = pword(i);
		repeat (20) @(posedge clk);
		init = 0; reset = 0;
		wait (ready);
		fen = 1; gdc_run = 1;
		// frame 1 is partial; check every pixel of frame 2
		wait (vc == 448); wait (vc == 0);
		wait (vc == 448); wait (vc == 0);
		@(posedge clk); @(posedge clk); @(posedge clk);
		checking = 1;
		wait (vc == 448);
		checking = 0;
		$display("pixels checked %0d (want 256000), errors %0d", checked, errors);
		$display("frame lines %0d", flines);
		wait (gn == 2000 || vc == 100);
		gdc_run = 0;
		$display("gdc writes %0d, longest wait %0d clocks", gn, gworst);
		// read the gdc words back
		for (i = 0; i < gn; i = i + 1) begin
			@(posedge clk); cpu_req <= 1; cpu_addr <= 24'h000400 + i;
			@(posedge clk); while (!cpu_ack) @(posedge clk);
			cpu_req <= 0;
			if (cpu_dout !== 16'(i * 16'h0101 ^ 16'h5AA5)) begin
				errors = errors + 1;
				if (errors < 20) $display("gdc word %0d: %h", i, cpu_dout);
			end
		end
		$display("model errors %0d, test errors %0d", ram.errors, errors);
		if (errors == 0 && ram.errors == 0 && checked == 256000) $display("PASS"); else $display("FAIL");
		$finish;
	end
endmodule
