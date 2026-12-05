// Testbench: rtl/mouse_port.v (PS/2 mouse, ports DCh-DFh)
//  - 20000 cycles of random packets (9-bit signed movement, buttons) and random DCh
//    reads, some in the same cycle as a packet; after every read the latched x/y and
//    the buttons are compared with a reference count
//  - a long run of large movements checks the +-2047 limit
// Run: iverilog -g2012 -o tbm tb/tb_mouse.v rtl/mouse_port.v && vvp tbm
`timescale 1ns/1ps
module tb_mouse;
	reg clk = 0;
	always #10 clk = ~clk;

	reg        strobe = 0, rd_dc = 0;
	reg  [8:0] dx = 0, dy = 0;
	reg  [2:0] btn = 0;
	reg  [1:0] sel = 0;
	wire [7:0] q;
	mouse_port dut (.clk(clk), .strobe(strobe), .dx(dx), .dy(dy), .btn(btn),
	                .rd_dc(rd_dc), .sel(sel), .q(q));

	integer rx = 0, ry = 0;        // reference count since the last read
	integer ex, ey;                // expected latched values
	reg [2:0] rb = 0;
	reg seen = 0;
	integer errors = 0, reads = 0, i, k, gx, gy, sx, sy;

	function integer clampi(input integer v);
		clampi = v > 2047 ? 2047 : (v < -2047 ? -2047 : v);
	endfunction
	function integer s9(input [8:0] v);
		s9 = v[8] ? v - 512 : v;
	endfunction
	function integer s12(input [11:0] v);
		s12 = v[11] ? v - 4096 : v;
	endfunction

	task check;
		reg [7:0] b0, b1, b2, b3;
		begin
			sel = 0; #1 b0 = q;
			sel = 1; #1 b1 = q;
			sel = 2; #1 b2 = q;
			sel = 3; #1 b3 = q;
			gx = s12({b3[3:0], b1});
			gy = s12({b3[7:4], b2});
			if (gx != ex || gy != ey || b0[2:0] != rb || b0[7] != seen || b0[6:3] != 0) begin
				errors = errors + 1;
				if (errors < 10)
					$display("read %0d: got x %0d y %0d flags %02h, expected x %0d y %0d btn %0d seen %0d",
					         reads, gx, gy, b0, ex, ey, rb, seen);
			end
			reads = reads + 1;
		end
	endtask

	initial begin
		for (i = 0; i < 20000; i = i + 1) begin
			@(negedge clk);
			strobe = ($random & 7) == 0;
			rd_dc  = ($random & 31) == 0;
			dx = $random; dy = $random;
			btn = $random;
			if (i > 15000) begin dx = 9'h0FF; dy = 9'h101; end   // +255, -255: hit the limits
			@(posedge clk); #1;
			// reference: a read latches the count, a packet in the same cycle starts the next
			if (rd_dc) begin
				ex = rx; ey = ry;
				rx = strobe ? s9(dx) : 0;
				ry = strobe ? s9(dy) : 0;
			end else if (strobe) begin
				rx = clampi(rx + s9(dx));
				ry = clampi(ry + s9(dy));
			end
			if (strobe) begin rb = btn; seen = 1; end
			strobe = 0;
			if (rd_dc) begin rd_dc = 0; check; end
		end
		if (errors == 0) $display("PASS: %0d reads, movement, buttons and limits match", reads);
		else $display("FAIL: %0d of %0d reads differ", errors, reads);
		$finish;
	end
endmodule
