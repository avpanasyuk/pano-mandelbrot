`timescale 1ns/1ps
// m2_wload against a masked memory with read latency and random full flags: no error when the masks work, and bad when the
// memory ignores them, or loses a write.
module tb_m2_wload;
    reg clk = 0; always #3.367 clk = ~clk;
    reg rst = 1, start = 0; wire [3:0] step; wire bad, late, we, ce, re; wire [63:0] wd; wire [7:0] wm; wire [2:0] ci; wire [5:0] bl; wire [29:0] ca;
    reg em = 1; reg [63:0] rd; wire dfull, cfull;
    // MCB-like port: 64-word data FIFO, 4-deep command FIFO, flags one clock after the write; a write into a full FIFO is lost and
    // counted. Commands drain slowly (DRAIN clocks each) so both FIFOs really fill.
    reg [71:0] df [0:63]; reg [39:0] cf [0:3]; integer dc, cc, dr, dw, cr, cw, lost, drain;
    assign dfull = (dc >= 64); assign cfull = (cc >= 4);
    m2_wload #(.AW(8), .STEP(14), .SCR(5), .RDP(150), .BASE(30'h1000)) dut (.clk(clk), .rst(rst), .start(start), .step(step), .bad(bad), .late(late), .wr_en(we),
        .wr_data(wd), .wr_mask(wm), .wr_full(dfull), .cmd_en(ce), .cmd_instr(ci), .cmd_bl(bl), .cmd_addr(ca), .cmd_full(cfull),
        .rd_en(re), .rd_empty(em), .rd_data(rd));
    reg [63:0] mem [0:63]; reg [63:0] pd; reg [7:0] pm; integer j, mode, w, errs = 0, left, at, dly, run, tc;
    always @(posedge clk) begin
        em <= 1;
        if (dly > 0) dly = dly - 1;
        else if (left > 0 && ($random & 3) != 0) begin rd <= mem[at]; em <= 0; at = at + 1; left = left - 1; end
        // drain one command
        if (tc > 0) tc = tc - 1;
        else if (cc > 0 && left == 0) begin
            if (cf[cr][39:37] == 0) begin
                w = (cf[cr][29:0] - 30'h1000) >> 3; pd = df[dr][63:0]; pm = df[dr][71:64]; dr = (dr + 1) & 63; dc = dc - 1;
                if (!(mode == 2 && ($random & 127) == 0)) for (j = 0; j < 8; j = j + 1) if (!pm[j] || mode == 1) mem[w][8*j +: 8] = pd[8*j +: 8];
                tc = 1 + ($random & (drain - 1));
            end else begin left = cf[cr][35:30] + 1; at = (cf[cr][29:0] - 30'h1000) >> 3; dly = 20; end
            cr = (cr + 1) & 3; cc = cc - 1;
        end
        // the DUT's writes; after the drain, so a full FIFO at this edge loses them
        if (we) begin if (dc >= 64) lost = lost + 1; else begin df[dw] = {wm, wd}; dw = (dw + 1) & 63; dc = dc + 1; end end
        if (ce) begin
            if (ci == 0 && (ca < 30'h1000 || ca[2:0] != 0)) begin errs = errs + 1; $display("MISMATCH address %h", ca); end
            if (cc >= 4) lost = lost + 1; else begin cf[cw] = {ci, 1'b0, bl, ca}; cw = (cw + 1) & 3; cc = cc + 1; end
        end
    end
    initial begin
        for (mode = 0; mode < 4; mode = mode + 1) begin
            rst = 1; start = 0; left = 0; dly = 0; dc = 0; cc = 0; dr = 0; dw = 0; cr = 0; cw = 0; lost = 0; tc = 0; drain = (mode == 3) ? 64 : 8; repeat (5) @(negedge clk); rst = 0; start = 1;
            run = 0;
            while (step < 8 && run < 400000) begin @(negedge clk); run = run + 1; end
            $display("mode %0d step %0d bad %b late %b clocks %0d", mode, step, bad, late, run);
            if (lost != 0) begin errs = errs + 1; $display("MISMATCH lost %0d", lost); end
            if ((mode == 0 || mode == 3) ? (bad || step != 8) : !bad) begin errs = errs + 1; $display("MISMATCH mode %0d", mode); end
        end
        if (errs == 0) $display("PASS wload"); else $display("FAIL wload");
        $finish;
    end
endmodule
