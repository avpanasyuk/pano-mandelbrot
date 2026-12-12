`timescale 1ns/1ps
// tb_m2_view with the DZ22-2's raster (m2_top.v under DZ22); view.txt and the tables made for 1680 1050.
module tb_m2_view_dz22;
    tb_m2_view #(.H_ACT(1680), .H_FP(104), .H_SYNC(176), .H_TOT(2240), .HS_POS(0),
        .V_ACT(1050), .V_FP(3), .V_SYNC(6), .V_TOT(1089), .VS_POS(1)) t ();
endmodule
