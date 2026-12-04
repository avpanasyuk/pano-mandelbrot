`timescale 1ns/1ps
// m2_palette against scripts/m2_pal.py, beats with random gaps.
module tb_m2_palette;
    reg clk = 0; always #3.367 clk = ~clk;
    reg in_valid = 0; reg [63:0] in_cnt = 0; wire out_valid; wire [143:0] out_smp;
    m2_palette dut (.clk(clk), .in_valid(in_valid), .in_cnt(in_cnt), .out_valid(out_valid), .out_smp(out_smp));
    reg [63:0] c [0:4095]; reg [143:0] w [0:4095];
    integer f, r, n, i, got = 0, errs = 0;
    always @(negedge clk) if (out_valid) begin
        if (out_smp !== w[got]) begin
            errs = errs + 1;
            if (errs < 6) $display("MISMATCH beat %0d: %h want %h", got, out_smp, w[got]);
        end
        got = got + 1;
    end
    initial begin
        f = $fopen("vec.txt", "r"); r = $fscanf(f, "%d", n);
        for (i = 0; i < n; i = i + 1) r = $fscanf(f, "%h %h", c[i], w[i]);
        @(negedge clk);
        // one beat alone: it must leave after exactly 5 clocks (and is compared like the rest)
        in_valid = 1; in_cnt = c[0]; @(negedge clk); in_valid = 0;
        for (i = 1; i <= 5; i = i + 1) begin
            if (out_valid !== (i == 5)) begin errs = errs + 1; $display("MISMATCH latency: out_valid %b at clock %0d", out_valid, i); end
            if (i < 5) @(negedge clk);
        end
        @(negedge clk);
        for (i = 1; i < n; i = i + 1) begin
            while ($random & 1) begin in_valid = 0; in_cnt = {2{$random}}; @(negedge clk); end
            in_valid = 1; in_cnt = c[i]; @(negedge clk);
        end
        in_valid = 0; repeat (10) @(negedge clk);
        if (errs == 0 && got == n && n > 0) $display("PASS palette %0d beats", got); else $display("FAIL palette errs %0d beats %0d of %0d", errs, got, n);
        $finish;
    end
endmodule
