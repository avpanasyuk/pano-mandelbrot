`timescale 1ns/1ps
// tb_renderer on a view centred at +0.5 + 0i, outside the set: nearly every pixel escapes within a few
// iterations, so every core retires almost every clock and the result FIFOs run at their throttle limit.
module tb_renderer_far;
    tb_renderer #(.C0X(35'h040000000), .C0Y(35'h000000000)) t ();
endmodule
