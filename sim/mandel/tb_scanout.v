`timescale 1ns/1ps
// video_timing + scanout + fb: the framebuffer's front buffer holds data = address, the back buffer 0xffff.
// For every active pixel of the first lines, the colour must be the palette of word (x/5, y/5) and de must be
// high exactly on the 1920 active pixels of each line; hsync must line up with the colour stream. Checking starts
// at the first hsync: video_timing reports x = 0 (de high) while held in reset, which pads the first line.
module tb_scanout;
    reg pclk = 0, wclk = 0;
    always #3.364 pclk = ~pclk;
    always #2.5 wclk = ~wclk;
    reg rst = 1;

    wire [11:0] x; wire [10:0] y; wire hs_t, vs_t, de_t, fs;
    video_timing u_tim (.clk(pclk), .rst(rst), .x(x), .y(y), .hsync(hs_t), .vsync(vs_t), .de(de_t), .frame_start(fs));

    reg we = 0, wbuf = 0; reg [16:0] waddr = 0; reg [15:0] wdata = 0;
    wire rbuf; wire [16:0] raddr; wire [15:0] rdata;
    fb u_fb (.wclk(wclk), .we(we), .wbuf(wbuf), .waddr(waddr), .wdata(wdata),
             .rclk(pclk), .rbuf(rbuf), .raddr(raddr), .rdata(rdata));

    wire hs, vs, de; wire [7:0] r, g, b;
    scanout u_so (.clk(pclk), .x(x), .y(y), .hs_in(hs_t), .vs_in(vs_t), .de_in(de_t), .front(1'b0), .phase(8'd3),
                  .rd_buf(rbuf), .rd_addr(raddr), .rd_data(rdata), .hs(hs), .vs(vs), .de(de), .r(r), .g(g), .b(b));

    function [7:0] pal; input [7:0] t; pal = t[7] ? ~{t[6:0], 1'b0} : {t[6:0], 1'b0}; endfunction

    integer i, errs = 0, px = 0, line = 1;
    reg [15:0] w; reg [7:0] idx;
    initial begin
        // fill: buffer 0 = address, buffer 1 = 0xffff
        for (i = 0; i < 2 * 82944; i = i + 1) begin
            @(negedge wclk); we = 1; wbuf = (i >= 82944); waddr = i % 82944; wdata = (i >= 82944) ? 16'hffff : i[15:0];
        end
        @(negedge wclk); we = 0;
        repeat (20) @(posedge wclk);
        @(negedge pclk) rst = 0;
    end

    // walk the output stream: count active pixels per line, check each colour
    reg hs_q = 0, armed = 0;
    always @(posedge pclk) if (!rst) begin
        if (de && armed) begin
            w = (line / 5) * 384 + (px / 5);
            idx = w[7:0] + 8'd3;
            if (r !== pal(idx) || g !== pal(idx + 8'd85) || b !== pal(idx + 8'd170)) begin
                if (errs < 10) $display("MISMATCH line %0d px %0d: rgb %h %h %h, want word %0d", line, px, r, g, b, w);
                errs = errs + 1;
            end
            px = px + 1;
        end
        hs_q <= hs;
        if (hs && !hs_q && !armed) begin armed <= 1; px = 0; end
        else if (hs && !hs_q) begin               // hsync rises 88 pixels after the last active one
            if (px != 1920) begin $display("ERROR line %0d: %0d active pixels", line, px); errs = errs + 1; end
            px = 0; line = line + 1;
            if (line == 12) begin
                $display("%s: lines 1-11, %0d errors", errs ? "FAIL" : "PASS", errs);
                $finish;
            end
        end
    end
endmodule
