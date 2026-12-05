// Testbench: sdram_ctl + gfx_fetch against sdram_model.
//  1. cpu port: random writes (byte enables) and read-back, with gfx_fetch loading the bus
//  2. gdc port: 8-word burst writes with word enables, burst read-back
//  3. gfx_video fetch: one full frame, 400 lines, checksum against the model memory
// Run: iverilog -g2012 -o tb tb/tb_sdram.v tb/sdram_model.v rtl/sdram_ctl.v rtl/gfx_video.v && vvp tb
`timescale 1ns/1ps
module tb_sdram;
	reg clk = 0;
	always #9.92 clk = ~clk;          // 50.4 MHz

	reg init = 1;
	wire ready;
	wire [12:0] sa; wire [15:0] sd; wire [1:0] sba;
	wire cs, we_n, ras, cas, dqml, dqmh;

	reg         cpu_req = 0, cpu_we = 0;
	reg  [23:0] cpu_addr = 0;
	reg  [15:0] cpu_din = 0;
	reg   [1:0] cpu_bs = 2'b11;
	wire        cpu_ack;
	wire [15:0] cpu_dout;

	wire        vid_req, vid_ack;
	wire [23:0] vid_addr;
	wire  [2:0] vid_len;

	reg         gdc_req = 0, gdc_we = 0;
	reg  [23:0] gdc_addr = 0;
	reg   [2:0] gdc_len = 0;
	reg [127:0] gdc_din = 0;
	reg   [7:0] gdc_wen = 0;
	wire        gdc_ack;

	wire        rd_valid; wire [1:0] rd_cli; wire [2:0] rd_idx; wire [15:0] rd_data;

	sdram_ctl dut (
		.clk(clk), .init(init), .ready(ready),
		.sd_addr(sa), .sd_data(sd), .sd_ba(sba), .sd_cs(cs), .sd_we(we_n),
		.sd_ras(ras), .sd_cas(cas), .sd_dqml(dqml), .sd_dqmh(dqmh),
		.cpu_req(cpu_req), .cpu_we(cpu_we), .cpu_addr(cpu_addr), .cpu_din(cpu_din),
		.cpu_bs(cpu_bs), .cpu_ack(cpu_ack), .cpu_dout(cpu_dout),
		.vid_req(vid_req), .vid_addr(vid_addr), .vid_len(vid_len), .vid_ack(vid_ack),
		.gdc_req(gdc_req), .gdc_we(gdc_we), .gdc_addr(gdc_addr), .gdc_len(gdc_len),
		.gdc_din(gdc_din), .gdc_wen(gdc_wen), .gdc_ack(gdc_ack),
		.rd_valid(rd_valid), .rd_cli(rd_cli), .rd_idx(rd_idx), .rd_data(rd_data)
	);

	sdram_model ram (.clk(clk), .a(sa), .ba(sba), .cs_n(cs), .ras_n(ras), .cas_n(cas),
		.we_n(we_n), .dqml(dqml), .dqmh(dqmh), .dq(sd));

	// display timing like text80: pix_ce every other clock, 800 x 449
	reg pix_ce = 0, fetch_en = 0;
	reg [9:0] hc = 0; reg [8:0] vc = 0;
	wire vpulse = pix_ce && hc == 799 && vc == 448;
	always @(posedge clk) begin
		pix_ce <= ~pix_ce;
		if (pix_ce) begin
			if (hc == 799) begin hc <= 0; vc <= (vc == 448) ? 0 : vc + 1; end
			else hc <= hc + 1;
		end
	end

	wire [15:0] fsum; wire [8:0] flines;
	gfx_video fetch (
		.clk(clk), .reset(1'b0), .enable(fetch_en), .pix_ce(pix_ce), .hc(hc), .vc(vc),
		.base(24'hFF0000),
		.vid_req(vid_req), .vid_addr(vid_addr), .vid_len(vid_len), .vid_ack(vid_ack),
		.rd_valid(rd_valid), .rd_cli(rd_cli), .rd_idx(rd_idx), .rd_data(rd_data),
		.pal_we(1'b0), .pal_idx(4'd0), .pal_rgb(12'd0), .pal_ridx(4'd0), .pal_rq(),
		.g_act(), .g_idx(), .g_r(), .g_g(), .g_b(),
		.frame_sum(fsum), .lines_done(flines)
	);

	function [17:0] midx(input [23:0] wa);   // model index of a word address
		midx = {wa[23:22], wa[15:9], wa[8:0]};
	endfunction

	integer errors = 0, i, j, n;
	reg [15:0] shadow [0:255];
	reg [23:0] taddr [0:255];
	reg [15:0] exp_sum;
	integer worst = 0, waitc;

	task cpu_cycle(input w, input [23:0] ad, input [15:0] d, input [1:0] bs);
	begin
		@(posedge clk);
		cpu_req <= 1; cpu_we <= w; cpu_addr <= ad; cpu_din <= d; cpu_bs <= bs;
		waitc = 0;
		@(posedge clk);
		while (!cpu_ack) begin @(posedge clk); waitc = waitc + 1; end
		cpu_req <= 0;
		if (waitc > worst) worst = waitc;
	end endtask

	reg [127:0] gread;
	reg   [7:0] gcount;
	always @(posedge clk) if (rd_valid && rd_cli == 2'd2) begin
		gread[16*rd_idx +: 16] <= rd_data; gcount <= gcount + 1;
	end

	initial begin
		// graphics area: word value = address pattern
		for (i = 0; i < 64000; i = i + 1)
			ram.mem[midx(24'hFF0000 + i)] = (i * 16'h9E37) ^ 16'h5A5A;
		exp_sum = 0;
		for (i = 0; i < 64000; i = i + 1)
			exp_sum = exp_sum + ((i * 16'h9E37) ^ 16'h5A5A) % 256;

		repeat (20) @(posedge clk);
		init = 0;
		wait (ready);
		$display("ready at %0t ns", $time);
		fetch_en = 1;

		// ---- 1. cpu random write / read-back (rows 0..127, banks 0..2)
		for (i = 0; i < 256; i = i + 1) begin
			n = {$random} % 3;                                  // banks 0-2
			taddr[i] = {n[1:0], 6'd0, 16'd0};                   // rows < 128 for the model
			taddr[i][15:0] = $random;
			shadow[i] = $random;
			cpu_cycle(1, taddr[i], shadow[i], 2'b11);
		end
		// byte-enable check: rewrite the low byte only of the first 32
		for (i = 0; i < 32; i = i + 1) begin
			cpu_cycle(1, taddr[i], 16'hEEC3, 2'b01);
			shadow[i][7:0] = 8'hC3;
		end
		// later writes to the same address win
		for (i = 0; i < 256; i = i + 1)
			for (j = i + 1; j < 256; j = j + 1)
				if (taddr[j] == taddr[i]) shadow[i] = shadow[j];
		for (i = 0; i < 256; i = i + 1) begin
			cpu_cycle(0, taddr[i], 0, 2'b11);
			if (cpu_dout !== shadow[i]) begin
				errors = errors + 1;
				if (errors < 10) $display("CPU read %h: got %h want %h", taddr[i], cpu_dout, shadow[i]);
			end
		end
		$display("cpu test done, worst wait %0d clocks", worst);

		// ---- 2. gdc burst write with word enables, read back
		@(posedge clk);
		gdc_addr <= 24'h010208; gdc_len <= 7; gdc_we <= 1; gdc_wen <= 8'b10110111;
		gdc_din <= {16'h7777,16'h6666,16'h5555,16'h4444,16'h3333,16'h2222,16'h1111,16'h0000};
		for (i = 0; i < 8; i = i + 1) ram.mem[midx(24'h010208 + i)] = 16'hDEAD;
		gdc_req <= 1;
		@(posedge clk); while (!gdc_ack) @(posedge clk);
		gdc_req <= 0;
		repeat (10) @(posedge clk);
		gcount = 0;
		gdc_we <= 0; gdc_req <= 1;
		@(posedge clk); while (!gdc_ack) @(posedge clk);
		gdc_req <= 0;
		while (gcount < 8) @(posedge clk);
		@(posedge clk);
		for (i = 0; i < 8; i = i + 1) begin
			n = (8'b10110111 >> i) & 1;
			if (gread[16*i +: 16] !== (n ? i * 16'h1111 : 16'hDEAD)) begin
				errors = errors + 1;
				$display("GDC word %0d: got %h", i, gread[16*i +: 16]);
			end
		end
		$display("gdc test done");

		// ---- 3. a full frame of graphics fetch
		@(posedge vpulse);
		@(posedge vpulse);
		@(posedge clk); @(posedge clk);
		if (flines !== 400) begin errors = errors + 1; $display("fetch lines %0d", flines); end
		if (fsum !== exp_sum) begin errors = errors + 1; $display("fetch sum %h want %h", fsum, exp_sum); end
		$display("fetch: %0d lines, sum %h (want %h)", flines, fsum, exp_sum);

		$display("refreshes %0d, model errors %0d, test errors %0d", ram.refreshes, ram.errors, errors);
		if (errors == 0 && ram.errors == 0) $display("PASS"); else $display("FAIL");
		$finish;
	end
endmodule
