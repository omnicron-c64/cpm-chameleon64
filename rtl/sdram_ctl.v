// Shared SDRAM controller for the Chameleon CP/M core (MT48LC16M16, 32 MB).
//
// One clock (50.4 MHz), CAS latency 2, burst length 1, every access closes its row
// with auto-precharge. Three clients:
//
//   cpu - one word, read or write with byte enables (Z80 and USB debug bridge)
//   vid - burst read of 1..8 words in one row (graphics scan-out), highest priority
//         except that a waiting cpu or gdc request is served after each vid burst
//   gdc - burst read or write of 1..8 words in one row (graphics drawing engine)
//
// Word address (24 bits): bank = addr[23:22], row = addr[21:9], column = addr[8:0].
// A burst must not cross a 512-word row boundary (8-word bursts aligned to 8 never do).
//
// Requests are levels: hold req until ack. For reads the data comes with rd_valid
// (one pulse per word, rd_idx = word number in the burst, rd_cli = client); cpu_ack
// for a read comes with its data. Write acks come when the last word is issued.
//
// Cycle budget (ACT at 0): commands at 2..n+1, read data captured at n+4,
// next ACT at n+6. One word: 7 clocks; 8 words: 14 clocks. Refresh: 7 clocks
// every 380 clocks (7.5 us).
//
// Copyright (C) 2026 the cpm-chameleon64 authors. GPL-3.0-or-later.
`timescale 1ns/1ps
module sdram_ctl (
	input             clk,
	input             init,         // hold high until the clock is stable
	output reg        ready,        // init sequence done

	// SDRAM chip
	output reg [12:0] sd_addr,
	inout      [15:0] sd_data,
	output reg  [1:0] sd_ba,
	output            sd_cs,
	output            sd_we,
	output            sd_ras,
	output            sd_cas,
	output reg        sd_dqml,
	output reg        sd_dqmh,

	// cpu client
	input             cpu_req,
	input             cpu_we,
	input      [23:0] cpu_addr,
	input      [15:0] cpu_din,
	input       [1:0] cpu_bs,       // byte enables for writes (bit 0 = low byte)
	output reg        cpu_ack,
	output reg [15:0] cpu_dout,

	// vid client (read only)
	input             vid_req,
	input      [23:0] vid_addr,
	input       [2:0] vid_len,      // words - 1
	output reg        vid_ack,

	// gdc client
	input             gdc_req,
	input             gdc_we,
	input      [23:0] gdc_addr,
	input       [2:0] gdc_len,      // words - 1
	input     [127:0] gdc_din,      // word i in bits 16i+15..16i
	input       [7:0] gdc_wen,      // per-word write enable
	output reg        gdc_ack,

	// read data stream (vid and gdc bursts, also cpu reads)
	output reg        rd_valid,
	output reg  [1:0] rd_cli,       // 0 cpu, 1 vid, 2 gdc
	output reg  [2:0] rd_idx,
	output reg [15:0] rd_data
);

localparam CMD_INHIBIT = 4'b1111, CMD_NOP = 4'b0111, CMD_ACTIVE = 4'b0011,
           CMD_READ    = 4'b0101, CMD_WRITE = 4'b0100, CMD_PRECHARGE = 4'b0010,
           CMD_REFRESH = 4'b0001, CMD_MODE  = 4'b0000;

// burst length 1, sequential, CAS latency 2, single-location writes
localparam [12:0] MODE = 13'b000_1_00_010_0_000;

localparam REF_INTERVAL = 9'd380;

reg  [3:0] sd_cmd = CMD_INHIBIT;
assign sd_cs  = sd_cmd[3];
assign sd_ras = sd_cmd[2];
assign sd_cas = sd_cmd[1];
assign sd_we  = sd_cmd[0];

reg [15:0] dq_out;
reg        dq_oe = 0;
assign sd_data = dq_oe ? dq_out : 16'bz;

// ------------------------------------------------------------------ refresh timer
reg [8:0] ref_cnt = 0;
reg       ref_pend = 0;
reg       ref_take;
always @(posedge clk) begin
	if (ref_cnt == REF_INTERVAL - 1'd1) begin ref_cnt <= 0; ref_pend <= 1; end
	else ref_cnt <= ref_cnt + 1'd1;
	if (ref_take) ref_pend <= 0;
end

// ------------------------------------------------------------------ main state machine
localparam S_INIT = 2'd0, S_IDLE = 2'd1, S_OP = 2'd2, S_REF = 2'd3;
reg  [1:0] state = S_INIT;
reg [13:0] icnt = 0;          // init timer
reg  [3:0] t = 0;             // clock within an operation

reg  [1:0] o_cli;             // owner of the operation
reg        o_we;
reg  [2:0] o_last;            // words - 1
reg  [8:0] o_col;
reg [127:0] o_data;
reg  [7:0] o_wen;
reg  [1:0] o_bs;

// read capture pipeline: 3 stages from the READ command to the data
reg  [2:0] p_v = 0;
reg  [2:0] p_idx0, p_idx1, p_idx2;
reg  [1:0] p_cli0, p_cli1, p_cli2;

wire [2:0] widx = t[2:0] - 3'd2;          // word number at t = 2..9

// vid has priority, but a waiting cpu or gdc request gets every other slot, so the
// Z80 waits at most one 8-word burst (plus a refresh and a gdc burst) while a line
// is fetched, and a line fetch (20 bursts) still ends within 600 of its 1600 clocks
wire       cpu_go = cpu_req && !cpu_ack;
reg        vid_last = 0;
wire       last = (widx == o_last);

always @(posedge clk) begin
	sd_cmd   <= CMD_NOP;
	dq_oe    <= 0;
	sd_dqml  <= 1;
	sd_dqmh  <= 1;
	cpu_ack  <= 0;
	vid_ack  <= 0;
	gdc_ack  <= 0;
	rd_valid <= 0;
	ref_take <= 0;

	// read data pipeline
	p_v    <= {p_v[1:0], 1'b0};
	p_idx1 <= p_idx0; p_idx2 <= p_idx1;
	p_cli1 <= p_cli0; p_cli2 <= p_cli1;
	if (p_v[2]) begin
		rd_valid <= 1;
		rd_idx   <= p_idx2;
		rd_cli   <= p_cli2;
		rd_data  <= sd_data;
		if (p_cli2 == 2'd0) begin cpu_dout <= sd_data; cpu_ack <= 1; end
	end

	case (state)
	// -------- power-up: 100 us wait, precharge all, 8 refreshes, mode register
	S_INIT: begin
		ready <= 0;
		if (init) icnt <= 0;
		else begin
			icnt <= icnt + 1'd1;
			case (icnt)
				14'd5100: begin sd_cmd <= CMD_PRECHARGE; sd_addr <= 13'h0400; end
				14'd5110, 14'd5120, 14'd5130, 14'd5140,
				14'd5150, 14'd5160, 14'd5170, 14'd5180: sd_cmd <= CMD_REFRESH;
				14'd5190: begin sd_cmd <= CMD_MODE; sd_addr <= MODE; sd_ba <= 2'b00; end
				14'd5200: begin state <= S_IDLE; ready <= 1; end
				default: ;
			endcase
		end
	end

	// -------- choose the next operation and open its row at once
	S_IDLE: begin
		t <= 4'd1;
		if (ref_pend) begin
			sd_cmd   <= CMD_REFRESH;
			ref_take <= 1;
			state    <= S_REF;
		end else if (vid_req && !(vid_last && (cpu_go || gdc_req))) begin
			sd_cmd <= CMD_ACTIVE; sd_ba <= vid_addr[23:22]; sd_addr <= vid_addr[21:9];
			o_cli <= 2'd1; o_we <= 0; o_last <= vid_len; o_col <= vid_addr[8:0];
			vid_ack <= 1; vid_last <= 1;
			state <= S_OP;
		end else if (cpu_go) begin
			vid_last <= 0;
			sd_cmd <= CMD_ACTIVE; sd_ba <= cpu_addr[23:22]; sd_addr <= cpu_addr[21:9];
			o_cli <= 2'd0; o_we <= cpu_we; o_last <= 3'd0; o_col <= cpu_addr[8:0];
			o_data <= {112'd0, cpu_din}; o_wen <= 8'h01; o_bs <= cpu_bs;
			state <= S_OP;
		end else if (gdc_req) begin
			vid_last <= 0;
			sd_cmd <= CMD_ACTIVE; sd_ba <= gdc_addr[23:22]; sd_addr <= gdc_addr[21:9];
			o_cli <= 2'd2; o_we <= gdc_we; o_last <= gdc_len; o_col <= gdc_addr[8:0];
			o_data <= gdc_din; o_wen <= gdc_wen; o_bs <= 2'b11;
			gdc_ack <= gdc_we ? 1'b0 : 1'b1;   // write ack when the data has been used
			state <= S_OP;
		end
	end

	// -------- one burst: READ/WRITE at t = 2..n+1 (auto-precharge on the last)
	S_OP: begin
		t <= t + 1'd1;
		if (t >= 4'd2 && t <= {1'b0, o_last} + 4'd2) begin
			sd_addr <= {2'b00, last, 1'b0, o_col + widx};
			if (o_we) begin
				sd_cmd  <= CMD_WRITE;
				dq_oe   <= 1;
				dq_out  <= o_data[16*widx +: 16];
				sd_dqml <= !(o_wen[widx] && o_bs[0]);
				sd_dqmh <= !(o_wen[widx] && o_bs[1]);
				if (last) begin
					if (o_cli == 2'd0) cpu_ack <= 1;
					if (o_cli == 2'd2) gdc_ack <= 1;
				end
			end else begin
				sd_cmd  <= CMD_READ;
				sd_dqml <= 0;
				sd_dqmh <= 0;
				p_v[0]  <= 1;
				p_idx0  <= widx;
				p_cli0  <= o_cli;
			end
		end
		if (t == {1'b0, o_last} + 4'd5) state <= S_IDLE;
	end

	// -------- auto refresh (tRFC 66 ns): 7 clocks
	S_REF: begin
		t <= t + 1'd1;
		if (t == 4'd5) state <= S_IDLE;
	end
	endcase
end

endmodule
