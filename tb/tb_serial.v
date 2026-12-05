// Testbench: rtl/serial_port.v (serial port over the USB debug window)
//  - registers: magic, SIO write register 5 (DTR/RTS), baud port, lines from the PC,
//    port E8h, channel reset
//  - random traffic both ways for many ring wrap-arounds, with the Z80 and the PC
//    each running at random speeds, so both rings fill up and run empty; every byte
//    is compared with a reference queue
//  - a Z80 reset empties both rings and counts
// Run: iverilog -g2012 -o tbs tb/tb_serial.v rtl/serial_port.v && vvp tbs
`timescale 1ns/1ps
module tb_serial;
	reg clk = 0;
	always #10 clk = ~clk;

	reg        reset = 0, frame = 0;
	reg  [7:0] port = 8'hFF, din = 0;
	reg        wr_start = 0, rd_end = 0;
	wire [7:0] q;
	wire       sel;
	reg        dbg_go = 0, dbg_we = 0;
	reg  [9:0] dbg_a = 0;
	reg  [7:0] dbg_wd = 0;
	wire [7:0] dbg_q;
	wire       dbg_done;

	serial_port dut (.clk(clk), .reset(reset), .frame(frame),
		.port(port), .wr_start(wr_start), .rd_end(rd_end), .rd_port(port), .din(din), .q(q), .sel(sel),
		.dbg_go(dbg_go), .dbg_we(dbg_we), .dbg_a(dbg_a), .dbg_wd(dbg_wd),
		.dbg_q(dbg_q), .dbg_done(dbg_done));

	integer errors = 0;
	task fail(input [8*64-1:0] msg, input integer got, input integer want);
		begin
			errors = errors + 1;
			if (errors < 15) $display("FAIL %0s: got %02h want %02h", msg, got, want);
		end
	endtask

	// ----- Z80 side
	task z_out(input [7:0] p, input [7:0] d);
		begin
			@(negedge clk); port = p; din = d; wr_start = 1;
			@(negedge clk); wr_start = 0;
			repeat (3) @(negedge clk);
		end
	endtask
	task z_in(input [7:0] p, output [7:0] d);
		begin
			@(negedge clk); port = p;
			repeat (3) @(negedge clk);
			d = q; rd_end = 1;
			@(negedge clk); rd_end = 0;
			repeat (2) @(negedge clk);
		end
	endtask

	// ----- USB side
	task u_rd(input [9:0] a, output [7:0] d);
		begin
			@(negedge clk); dbg_a = a; dbg_we = 0; dbg_go = 1;
			@(negedge clk); dbg_go = 0;
			while (!dbg_done) @(negedge clk);
			d = dbg_q;
		end
	endtask
	task u_wr(input [9:0] a, input [7:0] d);
		begin
			@(negedge clk); dbg_a = a; dbg_wd = d; dbg_we = 1; dbg_go = 1;
			@(negedge clk); dbg_go = 0; dbg_we = 0;
			while (!dbg_done) @(negedge clk);
		end
	endtask

	// ----- reference queues
	reg [7:0] zq [0:65535];  integer zq_in = 0, zq_out = 0;   // Z80 -> PC
	reg [7:0] pq [0:65535];  integer pq_in = 0, pq_out = 0;   // PC -> Z80
	reg [7:0] pc_txrd = 0, pc_rxwr = 0;
	reg [7:0] v, w, s, n;
	integer i, k, zsent = 0, psent = 0;
	localparam TOTAL = 3000;

	// Z80 process: send while TX space, receive while data; random pauses
	reg [7:0] st_z, b_z;
	task z_step;
		begin
			z_in(8'h06, st_z);
			if (st_z[2] && zsent < TOTAL && ($random & 1)) begin
				b_z = $random;
				zq[zq_in] = b_z; zq_in = zq_in + 1; zsent = zsent + 1;
				z_out(8'h04, b_z);
			end
			if (st_z[0] && ($random & 1)) begin
				z_in(8'h04, b_z);
				if (pq_out >= pq_in) fail("Z80 got a byte nobody sent", b_z, 0);
				else if (b_z !== pq[pq_out]) fail("Z80 rx byte", b_z, pq[pq_out]);
				pq_out = pq_out + 1;
			end
			repeat ($random & 15) @(negedge clk);
		end
	endtask

	task pc_step;
		reg [7:0] txwr, rxrd, cnt, j, b, lim;
		begin
			// TX ring: read what the Z80 has written, up to a random amount
			u_rd(10'h104, txwr);
			cnt = txwr - pc_txrd;
			lim = $random & 63; if (cnt > lim) cnt = lim;
			for (j = 0; j < cnt; j = j + 1) begin
				u_rd(10'h200 + pc_txrd, b);
				if (zq_out >= zq_in) fail("PC got a byte nobody sent", b, 0);
				else if (b !== zq[zq_out]) fail("PC tx byte", b, zq[zq_out]);
				zq_out = zq_out + 1;
				pc_txrd = pc_txrd + 1;
			end
			if (cnt) u_wr(10'h105, pc_txrd);
			// RX ring: write while there is space
			u_rd(10'h107, rxrd);
			cnt = rxrd - pc_rxwr - 1;
			lim = $random & 63; if (cnt > lim) cnt = lim;
			for (j = 0; j < cnt && psent < TOTAL; j = j + 1) begin
				b = $random;
				pq[pq_in] = b; pq_in = pq_in + 1; psent = psent + 1;
				u_wr(10'h300 + pc_rxwr, b);
				pc_rxwr = pc_rxwr + 1;
			end
			if (j) u_wr(10'h106, pc_rxwr);
			repeat ($random & 255) @(negedge clk);
		end
	endtask

	initial begin
		reset = 1; repeat (3) @(negedge clk); reset = 0; repeat (3) @(negedge clk);

		// magic and reset values
		u_rd(10'h100, v); if (v !== "S") fail("magic S", v, "S");
		u_rd(10'h103, v); if (v !== "1") fail("magic 1", v, "1");
		u_rd(10'h10B, v); if (v !== 1) fail("reset count", v, 1);
		z_in(8'h06, v);   if (v !== 8'h64) fail("RR0 at reset (TX empty, CTS)", v, 8'h64);
		z_in(8'h05, v);   if (v !== 8'hFF) fail("port 05h unused", v, 8'hFF);
		if (!sel) fail("sel for 05h", sel, 1);

		// WR5: DTR + RTS, then baud, then lines from the PC
		z_out(8'h06, 8'h05); z_out(8'h06, 8'h82);
		u_rd(10'h109, v); if (v !== 3) fail("DTR/RTS", v, 3);
		z_out(8'h06, 8'h05); z_out(8'h06, 8'h80);
		u_rd(10'h109, v); if (v !== 1) fail("DTR only", v, 1);
		z_out(8'h00, 8'h47);
		u_rd(10'h10A, v); if (v !== 7) fail("baud", v, 7);
		u_wr(10'h108, 8'h0D);                       // DCD, CTS, DSR
		z_in(8'h06, v);   if (v !== 8'h6C) fail("RR0 DCD+CTS", v, 8'h6C);
		z_in(8'hE8, v);   if (v !== 8'h1D) fail("E8h lines + attached", v, 8'h1D);
		z_out(8'h06, 8'h01); z_in(8'h06, v); if (v !== 8'h01) fail("RR1 all sent", v, 1);
		z_in(8'h06, v);   if (v !== 8'h6C) fail("pointer back to RR0", v, 8'h6C);
		z_out(8'h06, 8'h18);                       // channel reset: DTR off
		u_rd(10'h109, v); if (v !== 0) fail("channel reset", v, 0);
		// attached times out after 127 frames without a PC write
		for (i = 0; i < 130; i = i + 1) begin @(negedge clk); frame = 1; @(negedge clk); frame = 0; end
		z_in(8'hE8, v);   if (v[4] !== 0) fail("attached timeout", v[4], 0);

		// random traffic both ways
		fork
			begin while (zsent < TOTAL || pq_out < TOTAL) z_step; end
			begin while (psent < TOTAL || zq_out < TOTAL) pc_step; end
		join
		$display("traffic: %0d bytes Z80->PC, %0d bytes PC->Z80", zq_out, pq_out);

		// reset with data in both rings: both empty afterwards, count 2
		z_out(8'h04, 8'hA5);
		u_wr(10'h300 + pc_rxwr, 8'h5A); pc_rxwr = pc_rxwr + 1; u_wr(10'h106, pc_rxwr);
		@(negedge clk); reset = 1; repeat (3) @(negedge clk); reset = 0; repeat (3) @(negedge clk);
		u_rd(10'h104, v); if (v !== pc_txrd) fail("TX empty after reset", v, pc_txrd);
		u_rd(10'h107, v); if (v !== pc_rxwr) fail("RX empty after reset", v, pc_rxwr);
		u_rd(10'h10B, v); if (v !== 2) fail("reset count 2", v, 2);
		z_in(8'h06, v);   if (v[0] !== 0) fail("no RX after reset", v[0], 0);

		if (errors == 0) $display("PASS: registers, %0d bytes each way, reset", TOTAL);
		else $display("FAIL: %0d errors", errors);
		$finish;
	end
endmodule
