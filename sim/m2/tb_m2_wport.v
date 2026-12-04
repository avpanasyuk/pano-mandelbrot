`timescale 1ns/1ps
// m2_wport against bounded data and command FIFOs that lose a write when full: every sample lands once, in place, with the
// right mask; accepted counts them all; in_ready is honoured 7 samples late.
module tb_m2_wport;
    localparam N = 3000;
    reg clk = 0; always #3.333 clk = ~clk;
    reg rst = 1; reg iv = 0; wire rdy, acc, we, ce; reg [10:0] irow; reg [11:0] icol; reg [15:0] icnt;
    wire [63:0] wd; wire [7:0] wm; wire [29:0] ca;
    reg [71:0] df [0:63]; reg [29:0] cf [0:3]; integer dc = 0, cc = 0, dr = 0, dw = 0, cr = 0, cw = 0, lost = 0, tc = 0;
    wire dfull = (dc >= 64), cfull = (cc >= 4);
    m2_wport dut (.clk(clk), .rst(rst), .base(26'h0800000), .in_valid(iv), .in_ready(rdy), .in_rowh(irow), .in_col(icol), .in_cnt(icnt),
        .accepted(acc), .wr_en(we), .wr_data(wd), .wr_mask(wm), .wr_full(dfull), .cmd_en(ce), .cmd_addr(ca), .cmd_full(cfull));
    reg [15:0] mem [0:65535]; integer cnt [0:65535]; reg [15:0] want [0:65535]; integer i, j, w, errs = 0, accs = 0, sent = 0, left, t;
    reg [7:0] sh; reg [63:0] pd; reg [7:0] pm;
    always @(posedge clk) begin
        if (acc) accs = accs + 1;
        if (tc > 0) tc = tc - 1;
        else if (cc > 0) begin
            pd = df[dr][63:0]; pm = df[dr][71:64]; dr = (dr + 1) & 63; dc = dc - 1;
            w = (cf[cr] - 30'h0800000) >> 3;
            for (j = 0; j < 4; j = j + 1) if (pm[2*j +: 2] == 0) begin mem[(w*4+j) & 65535] = pd[16*j +: 16]; cnt[(w*4+j) & 65535] = cnt[(w*4+j) & 65535] + 1; end
                else if (pm[2*j +: 2] != 3) begin errs = errs + 1; $display("MISMATCH mask %b", pm); end
            cr = (cr + 1) & 3; cc = cc - 1; tc = ((sent / 300) & 1) ? 30 : ($random & 15);
        end
        if (we) begin if (dc >= 64) lost = lost + 1; else begin df[dw] = {wm, wd}; dw = (dw + 1) & 63; dc = dc + 1; end end
        if (ce) begin if (cc >= 4) lost = lost + 1; else begin cf[cw] = ca; cw = (cw + 1) & 3; cc = cc + 1; end end
    end
    // the source stops 7 samples after in_ready falls
    integer late;
    initial begin
        for (i = 0; i < 65536; i = i + 1) begin cnt[i] = 0; mem[i] = 0; end
        repeat (5) @(negedge clk); rst = 0; repeat (5) @(negedge clk);
        left = N; late = 0;
        while (left > 0) begin
            @(negedge clk);
            if (rdy) late = 7;
            if ((rdy || late > 0) && ($random & 3) != 0) begin
                if (!rdy) late = late - 1;
                iv = 1; irow = (sent / 64) & 3; icol = ((sent * 37) & 63); icnt = $random;
                // linear slot of (rowh, col) in this model: rowh * 3072 + col
                want[irow * 3072 + icol] = icnt; sent = sent + 1; left = left - 1;
            end else iv = 0;
        end
        @(negedge clk); iv = 0; t = 0;
        while (accs != N && t < 200000) begin @(negedge clk); t = t + 1; end
        repeat (4096) @(negedge clk);
        for (i = 0; i < 4; i = i + 1) for (j = 0; j < 64; j = j + 1)
            if (mem[i*3072+j] !== want[i*3072+j]) begin errs = errs + 1; if (errs < 6) $display("MISMATCH row %0d col %0d %h want %h", i, j, mem[i*3072+j], want[i*3072+j]); end
        if (accs != N || lost != 0) begin errs = errs + 1; $display("MISMATCH accepted %0d lost %0d", accs, lost); end
        if (errs == 0) $display("PASS wport %0d samples", N); else $display("FAIL wport %0d", errs);
        $finish;
    end
endmodule
