// Testbench: gdc7220 drawing engine against the Python reference model.
//  - replays a host operation stream from tools/gdcmodel.py (C cmd, P param, K colour,
//    W write enable, L read plane, R expected read byte) as fast as the FIFO takes it
//  - gfx_video scans out bank 255 at the same time (SDRAM contention)
//  - at the end bank 255 must equal the model's memory (expect.hex, 65536 words)
// Run:
//   python3 tools/gdcmodel.py gen all /tmp/gdc.txt /tmp/gdc.hex
//   iverilog -g2012 -o /tmp/tb_gdc tb/tb_gdc.v tb/sdram_model.v rtl/sdram_ctl.v \
//            rtl/gfx_video.v rtl/gdc7220.v
//   vvp -n /tmp/tb_gdc +stream=/tmp/gdc.txt +expect=/tmp/gdc.hex
`timescale 1ns/1ps
module tb_gdc;
	reg clk = 0;
	always #9.92 clk = ~clk;

	reg init = 1;
	wire ready;
	wire [12:0] sa; wire [15:0] sd; wire [1:0] sba;
	wire cs, we_n, ras, cas, dqml, dqmh;

	wire        vid_req, vid_ack;
	wire [23:0] vid_addr;
	wire  [2:0] vid_len;
	wire        rd_valid; wire [1:0] rd_cli; wire [2:0] rd_idx; wire [15:0] rd_data;
	wire        g_req, g_we, g_ack;
	wire [23:0] g_addr;
	wire  [2:0] g_len;
	wire [127:0] g_din;
	wire  [7:0] g_wen;
	wire        cpu_ack; wire [15:0] cpu_dout;

	sdram_ctl ctl (
		.clk(clk), .init(init), .ready(ready),
		.sd_addr(sa), .sd_data(sd), .sd_ba(sba), .sd_cs(cs), .sd_we(we_n),
		.sd_ras(ras), .sd_cas(cas), .sd_dqml(dqml), .sd_dqmh(dqmh),
		.cpu_req(1'b0), .cpu_we(1'b0), .cpu_addr(24'd0), .cpu_din(16'd0),
		.cpu_bs(2'b11), .cpu_ack(cpu_ack), .cpu_dout(cpu_dout),
		.vid_req(vid_req), .vid_addr(vid_addr), .vid_len(vid_len), .vid_ack(vid_ack),
		.gdc_req(g_req), .gdc_we(g_we), .gdc_addr(g_addr), .gdc_len(g_len),
		.gdc_din(g_din), .gdc_wen(g_wen), .gdc_ack(g_ack),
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

	reg reset = 1;
	wire g_act; wire [3:0] g_idx; wire [5:0] g_r, g_g, g_b;
	wire [15:0] fsum; wire [8:0] flines; wire [11:0] pal_rq;
	wire [13:0] sad; wire de;
	gfx_video gv (
		.clk(clk), .reset(reset), .enable(ready), .pix_ce(pix_ce), .hc(hc), .vc(vc),
		.base({sad[13:1], 3'b000}),
		.vid_req(vid_req), .vid_addr(vid_addr), .vid_len(vid_len), .vid_ack(vid_ack),
		.rd_valid(rd_valid), .rd_cli(rd_cli), .rd_idx(rd_idx), .rd_data(rd_data),
		.pal_we(1'b0), .pal_idx(4'd0), .pal_rgb(12'd0), .pal_ridx(4'd0), .pal_rq(pal_rq),
		.g_act(g_act), .g_idx(g_idx), .g_r(g_r), .g_g(g_g), .g_b(g_b),
		.frame_sum(fsum), .lines_done(flines)
	);

	reg        wr_param = 0, wr_cmd = 0, wr_reg = 0, rd_pop = 0;
	reg  [1:0] reg_sel = 0;
	reg  [7:0] din = 0;
	wire [7:0] status, rdata;
	wire       busy;
	gdc7220 dut (
		.clk(clk), .reset(reset),
		.wr_param(wr_param), .wr_cmd(wr_cmd), .wr_reg(wr_reg), .reg_sel(reg_sel), .din(din),
		.rd_pop(rd_pop), .status(status), .rdata(rdata),
		.vsync(1'b0), .hblank(1'b0), .de(de), .sad(sad),
		.mem_req(g_req), .mem_we(g_we), .mem_addr(g_addr), .mem_len(g_len), .mem_din(g_din),
		.mem_wen(g_wen), .mem_ack(g_ack),
		.rd_valid(rd_valid), .rd_cli(rd_cli), .rd_idx(rd_idx), .rd_data(rd_data),
		.busy(busy)
	);

	// longest wait for a gdc grant (request to ack)
	integer gwait = 0, gmax = 0;
	always @(posedge clk) begin
		if (g_req && !g_ack) gwait <= gwait + 1;
		else begin if (gwait > gmax) gmax <= gwait; gwait <= 0; end
	end

	reg [15:0] expect_mem [0:65535];
	reg [8*256-1:0] sfile, efile;
	integer fd, r, n_ops = 0, n_reads = 0, rd_err = 0, mem_err = 0, k, t0, t1;
	reg [7:0] op, prev_op = 0;
	reg [31:0] val;

	task put(input integer what, input [7:0] v);     // 0 param, 1 command, 2..4 register
		begin
			while (status[1]) @(posedge clk);
			@(negedge clk);
			din = v;
			if (what == 0) wr_param = 1;
			else if (what == 1) wr_cmd = 1;
			else begin wr_reg = 1; reg_sel = what - 2; end
			@(negedge clk);
			wr_param = 0; wr_cmd = 0; wr_reg = 0;
		end
	endtask

	initial begin
		if (!$value$plusargs("stream=%s", sfile)) sfile = "/tmp/gdc.txt";
		if (!$value$plusargs("expect=%s", efile)) efile = "/tmp/gdc.hex";
		for (k = 0; k < 262144; k = k + 1) ram.mem[k] = 16'h0000;
		$readmemh(efile, expect_mem);
		repeat (20) @(posedge clk);
		init = 0;
		wait (ready);
		@(posedge clk) reset = 0;
		repeat (10) @(posedge clk);
		t0 = $time;

		fd = $fopen(sfile, "r");
		if (fd == 0) begin $display("cannot open %0s", sfile); $finish; end
		while (!$feof(fd)) begin
			r = $fscanf(fd, "%c %h\n", op, val);
			if (r == 2) begin
				n_ops = n_ops + 1;
				case (op)
				"C": put(1, val[7:0]);
				"P": put(0, val[7:0]);
				"K": put(2, val[7:0]);
				"W": put(3, val[7:0]);
				"L": put(4, val[7:0]);
				"R": begin
					// first read after a command: let the FIFO drain first, so the
					// command has dropped any older unread bytes
					if (prev_op != "R") begin
						while (!status[2]) @(posedge clk);
						repeat (3) @(posedge clk);
					end
					while (!status[0]) @(posedge clk);
					@(negedge clk);
					if (rdata !== val[7:0]) begin
						rd_err = rd_err + 1;
						if (rd_err < 10) $display("read %0d: got %02x expected %02x", n_reads, rdata, val[7:0]);
					end
					n_reads = n_reads + 1;
					rd_pop = 1;
					@(negedge clk);
					rd_pop = 0;
				end
				default: $display("bad op %c", op);
				endcase
				prev_op = op;
			end
		end
		$fclose(fd);
		t1 = $time;
		// drained and idle
		while (!(status[2] && !busy)) @(posedge clk);
		repeat (4) @(posedge clk);
		$display("ops %0d, reads %0d, drawing took %0d us, longest gdc wait %0d clocks, display lines/frame %0d",
		         n_ops, n_reads, ($time - t0) / 1000, gmax, flines);
		for (k = 0; k < 65536; k = k + 1)
			if (ram.mem[{2'b11, k[15:0]}] !== expect_mem[k]) begin
				mem_err = mem_err + 1;
				if (mem_err < 10)
					$display("word %05x (ead %04x plane %0d): got %04x expected %04x",
					         k, k >> 2, k & 3, ram.mem[{2'b11, k[15:0]}], expect_mem[k]);
			end
		$display("read errors %0d, memory errors %0d, sdram errors %0d", rd_err, mem_err, ram.errors);
		if (rd_err == 0 && mem_err == 0 && ram.errors == 0) $display("PASS");
		else $display("FAIL");
		$finish;
	end
endmodule
