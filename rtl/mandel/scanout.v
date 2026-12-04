// Reads the front framebuffer at 5x (1920x1080 from 384x216) and colours it.
// The word address (y/5)*384 + x/5 comes from counters that follow video_timing's x, y (restarted at x = 0 and
// y = 0), so no divider is needed. Timeline from the clock that carries x, y: rd_addr +1, fb data +7 (fb read
// latency 6), palette index +8, colour +9. video_timing's de/hsync/vsync describe the previous clock's x, y, so
// they are delayed by 8 here (a DLY = 7 shift plus the output register).
// Colour: a 16-bit count of 0xffff (inside) is black; any other count indexes a triangle-wave palette whose
// phase drifts with the frame.
module scanout (
    input  wire        clk,
    input  wire [11:0] x,
    input  wire [10:0] y,
    input  wire        hs_in,
    input  wire        vs_in,
    input  wire        de_in,
    input  wire        front,         // buffer to show, stable for the frame
    input  wire [7:0]  phase,         // palette drift
    output reg         rd_buf,
    output reg  [16:0] rd_addr,
    input  wire [15:0] rd_data,       // fb, 6 clocks after rd_addr
    output reg         hs,
    output reg         vs,
    output reg         de,
    output reg  [7:0]  r,
    output reg  [7:0]  g,
    output reg  [7:0]  b
);
    localparam DLY = 7;

    // x/5 and x%5 of the current x, from the previous clock's (x advances by one per clock, or restarts at 0)
    reg  [2:0]  xr_r;
    reg  [8:0]  xq_r;
    wire        x0 = (x == 0);
    wire [2:0]  xr = x0 ? 3'd0 : (xr_r == 3'd4 ? 3'd0 : xr_r + 3'd1);
    wire [8:0]  xq = x0 ? 9'd0 : (xr_r == 3'd4 ? xq_r + 9'd1 : xq_r);
    // the row base (y/5)*384, stepped once per line at x = 0
    reg  [2:0]  yr_r;
    reg  [16:0] rb_r;
    wire        y0 = (y == 0);
    wire [2:0]  yr_n = y0 ? 3'd0 : (yr_r == 3'd4 ? 3'd0 : yr_r + 3'd1);
    wire [16:0] rb_n = y0 ? 17'd0 : (yr_r == 3'd4 ? rb_r + 17'd384 : rb_r);
    wire [16:0] rb   = x0 ? rb_n : rb_r;
    always @(posedge clk) begin
        xr_r <= xr; xq_r <= xq;
        if (x0) begin yr_r <= yr_n; rb_r <= rb_n; end
        rd_addr <= rb + xq;
        rd_buf  <= front;
    end

    // palette
    function [7:0] pal;
        input [7:0] t;
        pal = t[7] ? ~{t[6:0], 1'b0} : {t[6:0], 1'b0};
    endfunction
    reg [7:0] idx;
    reg       inside;
    always @(posedge clk) begin
        idx    <= rd_data[7:0] + phase;
        inside <= (rd_data == 16'hffff);
        if (inside) begin
            r <= 8'd0; g <= 8'd0; b <= 8'd0;
        end else begin
            r <= pal(idx);
            g <= pal(idx + 8'd85);
            b <= pal(idx + 8'd170);
        end
    end

    // syncs
    reg [DLY-1:0] hs_d, vs_d, de_d;
    always @(posedge clk) begin
        hs_d <= {hs_d[DLY-2:0], hs_in};
        vs_d <= {vs_d[DLY-2:0], vs_in};
        de_d <= {de_d[DLY-2:0], de_in};
        hs <= hs_d[DLY-1]; vs <= vs_d[DLY-1]; de <= de_d[DLY-1];
    end
endmodule
