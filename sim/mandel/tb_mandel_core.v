`timescale 1ns/1ps
// Feeds every vector into mandel_core as fast as it accepts them, checks each out-of-order result by id
// against the golden model's count, and prints PASS/FAIL with the iteration throughput.
module tb_mandel_core;
    parameter W = 35, FRAC = 31, IDW = 21, ITW = 16;
    parameter NV = 4096;
    parameter MAXIT = 500;

    reg clk = 0, rst = 1;
    always #2.5 clk = ~clk;

    reg [W-1:0]  vcx [0:NV-1];
    reg [W-1:0]  vcy [0:NV-1];
    reg [ITW-1:0] vit [0:NV-1];
    reg          vin [0:NV-1];
    reg          seen [0:NV-1];

    integer nv, i, nout, nerr, cycles, iters;
    integer fd, r;
    reg [63:0] a, b; reg [31:0] c, d;

    reg in_valid; reg [W-1:0] in_cx, in_cy; reg [IDW-1:0] in_id;
    wire in_ready, out_valid, out_inside; wire [IDW-1:0] out_id; wire [ITW-1:0] out_iter;

    mandel_core #(.W(W), .FRAC(FRAC), .IDW(IDW), .ITW(ITW)) dut (
        .clk(clk), .rst(rst), .maxit(MAXIT[ITW-1:0]),
        .in_valid(in_valid), .in_ready(in_ready), .in_cx(in_cx), .in_cy(in_cy), .in_id(in_id),
        .out_valid(out_valid), .out_id(out_id), .out_iter(out_iter), .out_inside(out_inside));

    initial begin
        fd = $fopen("vectors.hex", "r");
        nv = 0;
        while (!$feof(fd) && nv < NV) begin
            r = $fscanf(fd, "%h %h %h %h\n", a, b, c, d);
            if (r == 4) begin
                vcx[nv] = a[W-1:0]; vcy[nv] = b[W-1:0]; vit[nv] = c[ITW-1:0]; vin[nv] = d[0]; seen[nv] = 0;
                nv = nv + 1;
            end
        end
        $fclose(fd);
        $display("loaded %0d vectors", nv);
    end

    // feeder: drives on the falling edge; in_ready is stable until the next rising edge, which takes the pixel
    integer next; reg taken;
    initial begin
        in_valid = 0; next = 0; cycles = 0;
        #200 rst = 0;                 // after glbl releases GSR at 100 ns
        while (next < nv) begin
            @(negedge clk);
            in_valid = 1; in_cx = vcx[next]; in_cy = vcy[next]; in_id = next;
            #0.1 taken = in_ready;
            @(posedge clk);
            if (taken) next = next + 1;
        end
        @(negedge clk) in_valid = 0;
    end

    always @(posedge clk) if (!rst) cycles = cycles + 1;

    // checker
    initial begin nout = 0; nerr = 0; iters = 0; end
    always @(posedge clk) begin
        if (out_valid) begin
            if (seen[out_id]) begin
                $display("ERROR id %0d retired twice", out_id); nerr = nerr + 1;
            end
            seen[out_id] = 1;
            iters = iters + out_iter + 1;
            if (out_iter !== vit[out_id] || out_inside !== vin[out_id]) begin
                if (nerr < 20) $display("MISMATCH id %0d: got %0d/%0d want %0d/%0d", out_id, out_iter, out_inside, vit[out_id], vin[out_id]);
                nerr = nerr + 1;
            end
            nout = nout + 1;
            if (nout == nv) begin
                $display("%s: %0d results, %0d errors, %0d iterations in %0d cycles (%0.3f iter/cycle)",
                         nerr ? "FAIL" : "PASS", nout, nerr, iters, cycles, iters * 1.0 / cycles);
                $finish;
            end
        end
    end

    initial begin #200000000; $display("FAIL: timeout, %0d of %0d results", nout, nv); $finish; end
endmodule
