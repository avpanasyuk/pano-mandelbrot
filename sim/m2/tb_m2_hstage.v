`timescale 1ns/1ps
// m2_hstage against sim/m2/gen_hstage.py. Line i is written to buffer i[0] while junk is written to the other one during
// its readout; every pixel of every line is compared, the first on out_valid's first clock.
module tb_m2_hstage;
    reg clk = 0; always #3.367 clk = ~clk;
    reg in_valid = 0, wr_buf = 0, rd_load = 0, rd_adv = 0, rd_valid = 0, rd_buf = 0;
    reg [9:0] in_addr = 0; reg [167:0] in_sum = 0; reg [38:0] e0; reg [25:0] s; reg [9:0] width; reg [12:0] n; reg [14:0] rec;
    wire out_valid; wire [35:0] out_lin;
    m2_hstage dut (.clk(clk), .flush(1'b0), .in_valid(in_valid), .wr_buf(wr_buf), .in_addr(in_addr), .in_sum(in_sum), .rd_load(rd_load), .rd_adv(rd_adv),
                   .rd_valid(rd_valid), .rd_buf(rd_buf), .e0(e0), .s(s), .width(width), .n(n), .rec(rec), .out_valid(out_valid), .out_lin(out_lin));
    integer f, r, i, k, want, errs = 0, got = 0, g0;
    reg [35:0] gold [0:1919];
    always @(negedge clk) if (out_valid) begin
        if (out_lin !== gold[got % 1920]) begin
            errs = errs + 1;
            if (errs < 8) $display("MISMATCH line %0d px %0d: %h want %h", got / 1920, got % 1920, out_lin, gold[got % 1920]);
        end
        got = got + 1;
    end
    initial begin
        f = $fopen("hs.txt", "r"); r = $fscanf(f, "%d", want);
        for (i = 0; i < want; i = i + 1) begin
            r = $fscanf(f, "%h %h %h %h %h", e0, s, width, n, rec);
            for (k = 0; k < 768; k = k + 1) begin
                r = $fscanf(f, "%h", in_sum); in_addr = k; wr_buf = i; in_valid = 1; @(negedge clk);
            end
            for (k = 0; k < 1920; k = k + 1) r = $fscanf(f, "%h", gold[k]);
            g0 = got;
            in_valid = 0; rd_buf = i; rd_load = 1; @(negedge clk);
            rd_load = 0;
            for (k = 0; k < 1920; ) begin
                rd_adv = (i < 3) || ($random & 1); rd_valid = rd_adv;     // odd clocks stall in lines 3 and up
                if (rd_adv) k = k + 1;
                in_valid = 1; wr_buf = ~i; in_addr = k; in_sum = {6{$random}};
                @(negedge clk);
            end
            rd_valid = 0; rd_adv = 0; in_valid = 0;
            repeat (24) @(negedge clk);
            if (got - g0 != 1920) begin errs = errs + 1; $display("MISMATCH line %0d has %0d pixels", i, got - g0); end
        end
        if (errs == 0 && want > 0 && got == 1920 * want) $display("PASS hstage %0d lines %0d pixels", want, got);
        else $display("FAIL hstage errs %0d pixels %0d of %0d", errs, got, 1920 * want);
        $finish;
    end
endmodule
