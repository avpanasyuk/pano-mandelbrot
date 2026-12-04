`timescale 1ns/1ps
// tb_renderer through a whole zoom cycle at NCORE = 16: DMIN just under D0 ends the dive after three frames, so
// twelve frames cover the dive, the surface, the snap to the start view and the dive toward the next target.
module tb_renderer_cycle;
    tb_renderer #(.NCORE(16), .NF(12), .DMIN(35'h0015b499a)) t ();
endmodule
