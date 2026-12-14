// CEA-861 1920x1080p60 raster: 2200 x 1125 total, positive syncs. One pixel per clock.
// The parameters select another raster; HS_POS, VS_POS: 1 = positive sync.
module video_timing #(
    parameter H_ACT = 1920, H_FP = 88, H_SYNC = 44, H_TOT = 2200, HS_POS = 1,
    parameter V_ACT = 1080, V_FP = 4,  V_SYNC = 5,  V_TOT = 1125, VS_POS = 1
) (
    input  wire        clk,
    input  wire        rst,
    output reg  [11:0] x,       // 0..H_TOT-1
    output reg  [10:0] y,       // 0..V_TOT-1
    output reg         hsync,
    output reg         vsync,
    output reg         de,
    output reg         frame_start   // one clock at x=0, y=0
);
    always @(posedge clk) begin
        if (rst) begin
            x <= 0; y <= 0;
        end else if (x == H_TOT - 1) begin
            x <= 0;
            y <= (y == V_TOT - 1) ? 11'd0 : y + 11'd1;
        end else begin
            x <= x + 12'd1;
        end
        // registered outputs describe the (x, y) of this clock
        de          <= (x < H_ACT) && (y < V_ACT);
        hsync       <= ((x >= H_ACT + H_FP) && (x < H_ACT + H_FP + H_SYNC)) ^ (HS_POS == 0);
        vsync       <= ((y >= V_ACT + V_FP) && (y < V_ACT + V_FP + V_SYNC)) ^ (VS_POS == 0);
        frame_start <= (x == 0) && (y == 0);
    end
endmodule
