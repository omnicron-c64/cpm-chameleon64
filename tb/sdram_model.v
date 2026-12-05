// Behavioural SDRAM model for the sdram_ctl testbench (MT48LC16M16-like, CL2, BL1).
// Checks: ACT on an open bank, READ/WRITE on a closed bank or before tRCD, ACT before
// tRP after an auto-precharge, REFRESH with a bank open, mode register value.
// Memory: 256K words, index = {bank, row[6:0], col}.
`timescale 1ns/1ps
module sdram_model (
	input         clk,
	input  [12:0] a,
	input   [1:0] ba,
	input         cs_n, ras_n, cas_n, we_n,
	input         dqml, dqmh,
	inout  [15:0] dq
);
	reg [15:0] mem [0:262143];
	reg  [3:0] open = 0;
	reg [12:0] row [0:3];
	integer    t_act [0:3];
	integer    t_free [0:3];        // earliest ACT after auto-precharge
	integer    cyc = 0;
	integer    errors = 0;
	integer    refreshes = 0;
	reg        moded = 0;

	reg [15:0] q1, q_out;
	reg        r1 = 0, oe = 0;
	assign dq = oe ? q_out : 16'bz;

	wire [3:0] cmd = {cs_n, ras_n, cas_n, we_n};
	wire [17:0] idx = {ba, row[ba][6:0], a[8:0]};
	integer i;
	initial for (i = 0; i < 4; i = i + 1) begin t_act[i] = -100; t_free[i] = -100; end

	task err(input [8*48-1:0] msg); begin
		errors = errors + 1;
		if (errors < 20) $display("SDRAM ERROR @%0d: %0s (bank %0d)", cyc, msg, ba);
	end endtask

	always @(posedge clk) begin
		cyc <= cyc + 1;
		// read pipeline: data driven between this edge + 2ns and the next edge + 1ns
		if (r1) begin q_out <= #2 q1; oe <= #2 1; end
		else oe <= #1 0;
		r1 <= 0;

		case (cmd)
		4'b0011: begin // ACTIVE
			if (open[ba]) err("ACT on open bank");
			if (cyc < t_free[ba]) err("ACT before tRP");
			if (cyc - t_act[ba] < 4) err("ACT before tRC");
			open[ba] <= 1; row[ba] <= a; t_act[ba] = cyc;
		end
		4'b0101: begin // READ
			if (!moded) err("READ before mode set");
			if (!open[ba]) err("READ on closed bank");
			if (cyc - t_act[ba] < 2) err("READ before tRCD");
			q1 <= mem[idx]; r1 <= 1;
			if (a[10]) begin open[ba] <= 0; t_free[ba] = cyc + 3; end
		end
		4'b0100: begin // WRITE
			if (!open[ba]) err("WRITE on closed bank");
			if (cyc - t_act[ba] < 2) err("WRITE before tRCD");
			if (!dqml) mem[idx][7:0]  <= dq[7:0];
			if (!dqmh) mem[idx][15:8] <= dq[15:8];
			if (a[10]) begin open[ba] <= 0; t_free[ba] = cyc + 4; end
		end
		4'b0010: begin // PRECHARGE
			if (a[10]) open <= 0; else open[ba] <= 0;
		end
		4'b0001: begin // REFRESH
			if (open != 0) err("REFRESH with a bank open");
			refreshes = refreshes + 1;
			for (i = 0; i < 4; i = i + 1) t_free[i] = cyc + 4;
		end
		4'b0000: begin // MODE
			if (a != 13'b000_1_00_010_0_000) err("bad mode register");
			moded <= 1;
		end
		default: ;
		endcase
	end
endmodule
