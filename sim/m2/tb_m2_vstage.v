`timescale 1ns/1ps
// m2_vstage against sim/m2/gen_vstage.py. Beats have random gaps; every output beat is compared and counted.
module tb_m2_vstage;
    reg clk = 0; always #3.367 clk = ~clk;
    reg in_valid = 0, fresh = 0, last = 0, carry = 0; reg [9:0] in_addr = 0; reg [143:0] in_smp = 0; reg [8:0] w = 0;
    wire out_valid; wire [9:0] out_addr; wire [167:0] out_sum;
    m2_vstage dut (.clk(clk), .in_valid(in_valid), .in_addr(in_addr), .in_smp(in_smp), .w(w), .fresh(fresh), .last(last),
                   .carry(carry), .out_valid(out_valid), .out_addr(out_addr), .out_sum(out_sum));
    integer fr, fs, fc, r, i, b, nrow, nline, errs = 0, got = 0;
    reg [167:0] want; reg [9:0] tw; reg tf, tl, tc;
    always @(negedge clk) if (out_valid) begin
        r = $fscanf(fs, "%h", want);
        if (r != 1 || out_sum !== want || out_addr !== got % 8) begin
            errs = errs + 1;
            if (errs < 8) $display("MISMATCH beat %0d addr %0d: %h want %h", got, out_addr, out_sum, want);
        end
        got = got + 1;
    end
    integer rr, tot = 0;
    initial begin
        fr = $fopen("rows.txt", "r"); fs = $fopen("sums.txt", "r"); fc = $fopen("count.txt", "r");
        rr = $fscanf(fc, "%d %d", nrow, nline);
        @(negedge clk);
        for (i = 0; i < nrow; i = i + 1) begin
            rr = $fscanf(fr, "%h %h %h %h", tw, tf, tl, tc);
            tot = (tf ? 0 : tot) + tw;
            if (tw < 1 || tw > 256 || tot > 512) begin errs = errs + 1; $display("MISMATCH weights w %0d line total %0d", tw, tot); end
            if (tc) tot = 256 - tw;
            for (b = 0; b < 8; b = b + 1) begin
                while ($random & 1) begin in_valid = 0; @(negedge clk); end
                rr = $fscanf(fr, "%h", in_smp);
                in_valid = 1; in_addr = b; w = tw; fresh = tf; last = tl; carry = tc;
                @(negedge clk);
            end
            in_valid = 0;
        end
        repeat (12) @(negedge clk);
        if (errs == 0 && got == 8 * nline && nline > 0) $display("PASS vstage %0d rows, %0d lines, %0d beats", nrow, nline, got);
        else $display("FAIL vstage errs %0d beats %0d of %0d", errs, got, 8 * nline);
        $finish;
    end
endmodule
