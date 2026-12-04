`timescale 1ns/1ps
// m2_rowseq against sim/m2/gen_rowseq.py, with random back-pressure.
module tb_m2_rowseq;
    reg clk = 0; always #3.367 clk = ~clk;
    reg rst = 1, start = 0, cmd_ready = 0; reg [38:0] e0; reg [25:0] s; reg [12:0] n;
    wire cmd_valid, fresh, last, carry, wide, done, bad, outside; wire [12:0] row; wire [8:0] w;
    m2_rowseq dut (.clk(clk), .rst(rst), .start(start), .e0(e0), .s(s), .n(n), .cmd_valid(cmd_valid), .cmd_ready(cmd_ready),
                   .row(row), .w(w), .fresh(fresh), .last(last), .carry(carry), .wide(wide), .done(done), .bad(bad), .outside(outside));
    integer f, r, i, want, errs = 0, got = 0, spin;
    reg [15:0] xr; reg [8:0] xw; reg xf, xl, xc, xd;
    initial begin
        f = $fopen("seq.txt", "r"); r = $fscanf(f, "%d", want);
        repeat (4) @(negedge clk); rst = 0;
        for (i = 0; i < want; i = i + 1) begin
            r = $fscanf(f, "%h %h %h", e0, s, n);
            @(negedge clk) start = 1; @(negedge clk) start = 0;
            if (bad) begin errs = errs + 1; $display("MISMATCH bad raised in case %0d", i); end
            r = $fscanf(f, "%h %h %h %h %h %h", xr, xw, xf, xl, xc, xd);
            spin = 0;
            while (xr != 16'hffff && spin < 50000) begin
                cmd_ready = $random;
                if (cmd_valid && cmd_ready) begin
                    got = got + 1;
                    if (row !== xr[12:0] || w !== xw || fresh !== xf || last !== xl || carry !== xc || wide !== xd) begin
                        errs = errs + 1;
                        if (errs < 10) $display("MISMATCH case %0d cmd %0d: %0d %0d %b%b%b%b want %0d %0d %b%b%b%b", i, got, row, w, fresh, last, carry, wide, xr, xw, xf, xl, xc, xd);
                    end
                    r = $fscanf(f, "%h %h %h %h %h %h", xr, xw, xf, xl, xc, xd);
                end
                spin = spin + 1;
                @(negedge clk);
            end
            if (spin >= 50000 || !done || cmd_valid) begin errs = errs + 1; $display("MISMATCH case %0d end: spin %0d done %b valid %b", i, spin, done, cmd_valid); end
            if (outside !== (i >= 4 && i <= 6)) begin errs = errs + 1; $display("MISMATCH case %0d outside %b", i, outside); end   // case 5 starts above row 0, 4 and 6 end below the last
            cmd_ready = 0;
        end
        s = 26'hffffff; @(negedge clk) start = 1; @(negedge clk) start = 0;
        repeat (6) @(negedge clk);
        if (!bad || cmd_valid) begin errs = errs + 1; $display("MISMATCH s < 1 not flagged or command issued"); end
        s = 26'h2000000; @(negedge clk) start = 1; @(negedge clk) start = 0; repeat (6) @(negedge clk);
        if (!bad || cmd_valid) begin errs = errs + 1; $display("MISMATCH s >= 2 not flagged or command issued"); end
        if (errs == 0 && want > 0) $display("PASS rowseq %0d cases %0d commands", want, got); else $display("FAIL rowseq %0d errors", errs);
        $finish;
    end
endmodule
