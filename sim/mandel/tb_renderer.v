`timescale 1ns/1ps
// renderer at reduced size against gen_frames.py: every address written exactly once per frame with the golden
// value, the swap requested once per frame and the next frame started only after the acknowledge.
module tb_renderer;
    parameter PW = 64, PH = 32, NCORE = 4, NF = 2;
    parameter [34:0] D0 = 35'h0016c16c1, C0X = 35'h7a0000000, C0Y = 35'h00ccccccd;   // -0.75 + 0.1i
    parameter [34:0] DMIN = 35'h000000100;
    localparam NPIX = PW * PH;

    reg clk = 0, rst = 1;
    always #2.5 clk = ~clk;

    wire fb_we, fb_buf, swap_req; wire [16:0] fb_addr; wire [15:0] fb_data, frames;
    reg  swap_ack = 0;

    renderer #(.PW(PW), .PH(PH), .NCORE(NCORE), .D0(D0), .DMIN(DMIN), .C0X(C0X), .C0Y(C0Y)) dut (
        .clk(clk), .rst(rst), .fb_we(fb_we), .fb_buf(fb_buf), .fb_addr(fb_addr), .fb_data(fb_data),
        .core_en({NCORE{1'b1}}), .swap_req(swap_req), .swap_ack(swap_ack), .frames(frames));

    reg [15:0] gold [0:NF*NPIX-1];
    reg [15:0] got  [0:NPIX-1];
    reg        seen [0:NPIX-1];
    integer nw, fr, errs, i, t0, nin;
    reg exp_buf;

    initial begin
        $readmemh("frames.hex", gold);
        errs = 0; fr = 0; nw = 0; exp_buf = 1;
        for (i = 0; i < NPIX; i = i + 1) seen[i] = 0;
        #200 rst = 0;
        t0 = $time;
    end

    always @(posedge clk) if (fb_we) begin
        if (fb_buf !== exp_buf) begin $display("ERROR frame %0d: write to buffer %0d", fr, fb_buf); errs = errs + 1; end
        if (fb_addr >= NPIX) begin $display("ERROR address %0d out of range", fb_addr); errs = errs + 1; end
        else begin
            if (seen[fb_addr]) begin $display("ERROR frame %0d: address %0d written twice", fr, fb_addr); errs = errs + 1; end
            seen[fb_addr] = 1; got[fb_addr] = fb_data;
        end
        nw = nw + 1;
    end

    // on each swap request: check the frame, then acknowledge after a while (a display waiting for vblank)
    reg last_req = 0;
    always @(posedge clk) if (!rst && swap_req != last_req) begin
        last_req = swap_req;
        if (nw != NPIX) begin $display("ERROR frame %0d: %0d writes before the swap request", fr, nw); errs = errs + 1; end
        nin = 0;
        for (i = 0; i < NPIX; i = i + 1) begin
            if (got[i] !== gold[fr*NPIX + i]) begin
                if (errs < 20) $display("MISMATCH frame %0d pixel %0d (%0d,%0d): got %h want %h", fr, i, i % PW, i / PW, got[i], gold[fr*NPIX + i]);
                errs = errs + 1;
            end
            if (got[i] == 16'hffff) nin = nin + 1;
            seen[i] = 0;
        end
        $display("frame %0d checked at %0d ns: %0d inside, %0d errors so far", fr, $time - t0, nin, errs);
        fr = fr + 1; nw = 0; exp_buf = ~exp_buf;
        if (fr == NF) begin
            $display("%s: %0d frames, %0d errors", errs ? "FAIL" : "PASS", fr, errs);
            $finish;
        end
        repeat (50) @(posedge clk);
        if (nw != 0) begin $display("ERROR: %0d writes before the acknowledge", nw); errs = errs + 1; end
        swap_ack <= swap_req;
    end

    initial begin #20000000; $display("FAIL: watchdog, frame %0d, %0d writes", fr, nw); $finish; end
endmodule
