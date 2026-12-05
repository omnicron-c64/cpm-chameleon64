// Graphics line fetcher: reads one display line (40 words x 4 interleaved planes =
// 160 words) from SDRAM into a double line buffer during the line before it is shown.
//
// Layout: plane words interleaved, word address = base + line*160 + x*4 + plane,
// x = 0..39 (16 pixels each), base = FF0000h (SDRAM bank 255 of the Z80 map).
//
// Phase 1: nothing is displayed yet. The fetch runs on every line so that the Z80
// and the RAM disk are tested under the full graphics memory load, and a checksum
// of the low bytes of a frame is kept for checking the data path.
//
// Copyright (C) 2026 the cpm-chameleon64 authors. GPL-3.0-or-later.
`timescale 1ns/1ps
module gfx_fetch (
	input             clk,
	input             enable,
	input             hblank,       // from the text display (high outside 640 pixels)
	input             vblank_pulse, // one clock at the start of a frame (line 0)
	input      [23:0] base,         // start of line 0 (word address)

	// SDRAM vid client
	output reg        vid_req = 0,
	output reg [23:0] vid_addr = 0,
	output      [2:0] vid_len,
	input             vid_ack,
	input             rd_valid,
	input       [1:0] rd_cli,
	input       [2:0] rd_idx,
	input      [15:0] rd_data,

	// line buffer read port (for the display, phase 2)
	input       [7:0] lb_addr,      // word 0..159 of the line being shown
	output     [15:0] lb_q,

	// checksum of the low bytes of the last complete frame
	output reg [15:0] frame_sum = 0,
	output reg  [8:0] lines_done = 0 // lines fetched in the last frame
);
	assign vid_len = 3'd7;              // always 8-word bursts

	reg  [8:0] line = 0;                // line being fetched (0..399)
	reg        bufsel = 0;              // buffer being filled
	reg  [4:0] burst = 0;               // bursts issued in this line (0..20)
	reg  [4:0] got = 0;                 // bursts completed in this line
	reg  [23:0] line_addr = 0;
	reg        active = 0;
	reg        hb_d = 0;
	reg [15:0] sum = 0;
	reg  [8:0] lcount = 0;

	// 2 x 256 words; the display side reads the other buffer
	reg [15:0] lbuf [0:511];
	reg  [7:0] wr_word;
	reg [15:0] lb_q_r;
	assign lb_q = lb_q_r;
	always @(posedge clk) lb_q_r <= lbuf[{!bufsel, lb_addr}];

	wire vid_data = rd_valid && rd_cli == 2'd1;

	always @(posedge clk) begin
		hb_d <= hblank;

		if (vid_data) begin
			lbuf[{bufsel, got, rd_idx}] <= rd_data;
			sum <= sum + {8'd0, rd_data[7:0]};
			if (rd_idx == 3'd7) got <= got + 1'd1;
		end

		if (vblank_pulse) begin
			// frame start: line 0 is fetched during the last blank line
			frame_sum  <= sum;
			lines_done <= lcount;
			sum        <= 0;
			lcount     <= 0;
			line       <= 0;
			line_addr  <= base;
		end else if (enable && hblank && !hb_d && !active && line < 9'd400) begin
			// start of horizontal blank: fetch the next line
			active   <= 1;
			bufsel   <= !bufsel;
			burst    <= 0;
			got      <= 0;
			vid_addr <= line_addr;
			vid_req  <= 1;
		end

		if (active) begin
			if (vid_ack) begin
				burst    <= burst + 1'd1;
				vid_addr <= vid_addr + 24'd8;
				if (burst == 5'd19) vid_req <= 0;
			end
			if (got == 5'd20) begin
				active    <= 0;
				line      <= line + 1'd1;
				line_addr <= line_addr + 24'd160;
				lcount    <= lcount + 1'd1;
			end
		end
	end
endmodule
