`timescale 1ns/1ps
// tb_m2_seq at the real depth with the DZ22-2's display size; the tables made for 1680 1050.
module tb_m2_seq_dz22;
    tb_m2_seq #(.LMAX(32), .PIX(1680), .LINES(1050)) t ();
endmodule
