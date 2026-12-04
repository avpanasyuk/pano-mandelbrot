`timescale 1ns/1ps
// m2_rowread against a model of two MCB read ports: 4-deep command FIFO, a 64-word data FIFO that must never be
// over-committed, random latency, cmd_full also raised at random. Every word's value is its byte address and chip, so a
// wrong row, order or chip shows. Rows in order (prefetch hits), jumps, repeats, and base changes with flush.
module mcb_rd_port #(parameter CHIP = 0) (
    input wire clk, input wire cmd_en, input wire [5:0] cmd_bl, input wire [29:0] cmd_addr, output wire cmd_full,
    input wire rd_en, output wire rd_empty, output wire [63:0] rd_data, output reg [15:0] errs);
    reg [35:0] cq [0:15]; reg [63:0] dq [0:1023]; reg full, hold;
    integer ch = 0, ct = 0, dh = 0, dt = 0, rsv = 0, wait_n = 0, k = 0, hn = 0; reg busy = 0; reg [5:0] bl; reg [29:0] a;
    initial begin errs = 0; full = 0; hold = 0; end
    assign cmd_full = full | hold;
    assign rd_empty = (dh == dt);
    assign rd_data  = rd_empty ? 64'hx : dq[dt % 1024];
    always @(posedge clk) begin
        if (cmd_en) begin
            if (full) begin errs = errs + 1; $display("ERROR command into a full FIFO"); end
            if (cmd_addr[10:0] + 8 * (cmd_bl + 1) > 2048 || cmd_addr[2:0] != 0) begin errs = errs + 1; $display("ERROR burst %h crosses a page", cmd_addr); end
            cq[ch % 16] = {cmd_bl, cmd_addr}; ch = ch + 1; rsv = rsv + cmd_bl + 1;
            if (rsv > 64) begin errs = errs + 1; $display("ERROR %0d words outstanding", rsv); end
        end
        if (rd_en && dh != dt) begin dt = dt + 1; rsv = rsv - 1; end
        if (!busy && ch != ct) begin {bl, a} = cq[ct % 16]; busy = 1; k = 0; wait_n = 20 + ($random & 63); end
        else if (busy && wait_n != 0) wait_n = wait_n - 1;
        else if (busy && ($random & 7) != 0) begin
            dq[dh % 1024] = {32'hc0de0000 | CHIP, {2'd0, a} + 8 * k}; dh = dh + 1; k = k + 1;
            if (k > bl) begin busy = 0; ct = ct + 1; end
        end
        full <= (ch - ct >= 4);
        if (hn != 0) hn = hn - 1; else if (($random & 255) == 0) hn = 200;      // another port holds the queue
        hold <= (hn != 0);
    end
endmodule
module tb_m2_rowread;
    reg clk = 0; always #3.367 clk = ~clk;
    reg rst = 1, ready = 0, req_valid = 0, flush = 0; reg [25:0] base = 0; reg [9:0] ng = 1; reg [12:0] row = 0;
    wire req_ready, ov; wire [63:0] oc, da, db; wire [1:0] ce, cf, re, em; wire [11:0] bl; wire [59:0] ad; wire [15:0] ea, eb;
    m2_rowread dut (.clk(clk), .rst(rst), .ready(ready), .flush(flush), .base(base), .ng(ng), .req_valid(req_valid), .req_row(row), .req_ready(req_ready),
        .out_valid(ov), .out_cnt(oc), .cmd_en(ce), .cmd_bl(bl), .cmd_addr(ad), .cmd_full(cf), .rd_en(re), .rd_empty(em), .rd_data({db, da}));
    mcb_rd_port #(0) pa (.clk(clk), .cmd_en(ce[0]), .cmd_bl(bl[5:0]), .cmd_addr(ad[29:0]), .cmd_full(cf[0]), .rd_en(re[0]), .rd_empty(em[0]), .rd_data(da), .errs(ea));
    mcb_rd_port #(1) pb (.clk(clk), .cmd_en(ce[1]), .cmd_bl(bl[11:6]), .cmd_addr(ad[59:30]), .cmd_full(cf[1]), .rd_en(re[1]), .rd_empty(em[1]), .rd_data(db), .errs(eb));
    integer i, errs = 0, got = 0, total = 0, t, hits = 0, midserve = 0, midfetch = 0;
    reg [63:0] want; reg [12:0] srow = 0; reg [25:0] sbase = 0; reg [9:0] sng = 0;
    always @(posedge clk) begin
        if (ov) begin
            want = {32'hc0de0000 | srow[0], {6'd0, sbase} + (srow >> 1) * 6144 + 8 * got};
            if (oc !== want || got >= sng) begin errs = errs + 1; if (errs < 6) $display("MISMATCH row %0d word %0d: %h want %h", srow, got, oc, want); end
            got = got + 1; total = total + 1;
        end
        if (req_valid && req_ready) begin
            if (got != sng) begin errs = errs + 1; $display("MISMATCH row %0d: %0d words of %0d at the next request", srow, got, sng); end
            srow = row; sbase = base; sng = ng; got = 0;
        end
    end
    reg taken;
    always @(posedge clk) taken = req_valid && req_ready;
    initial begin
        repeat (4) @(negedge clk); rst = 0; req_valid = 1; repeat (20) @(negedge clk);
        if (req_ready !== 0 || ce !== 0 || dut.act !== 0) begin errs = errs + 1; $display("MISMATCH accepted before ready"); end
        ready = 1; req_valid = 0; ng = 741;
        for (i = 0; i < 500; i = i + 1) begin
            // a new frame every 25 rows: new base and length, flushed; inside it mostly the next row, sometimes a repeat or a jump
            if (i % 25 == 0) begin
                base = ($random & 15) * 2048 * 1024 + ($random & 1023) * 2048;
                case ((i / 25) % 8) 0: ng = 741; 1: ng = 1; 2: ng = 32; 3: ng = 33; 4: ng = 64; 5: ng = 1023; default: ng = 1 + ($random & 10'h1ff); endcase
                row = (i == 25) ? 0 : $random & 13'h7ff;
                // the last row has left m2_resample's point of view; prefetches may still be running
                flush = 1; @(negedge clk); flush = 0;
                while (dut.act !== 0) @(negedge clk);    // ng changes only between fetches here
            end else if (($random & 15) == 0) row = $random & 13'h7ff;
            else if (($random & 15) != 0) row = row + 1;
            req_valid = 1; t = 0; taken = 0;
            while (!taken && t < 20000) begin @(negedge clk); t = t + 1; end
            if (t < 3) hits = hits + 1;
            req_valid = 0;
            if (i % 25 == 12) begin                      // a new base while this row is served and the next one prefetched
                repeat ($random & 63) @(negedge clk);
                if (dut.srv) midserve = midserve + 1;
                if (|dut.act) midfetch = midfetch + 1;
                base = ($random & 15) * 2048 * 1024; flush = 1; @(negedge clk); flush = 0;
            end
            t = 0; while (got !== sng && t < 20000) begin @(negedge clk); t = t + 1; end
            if (t >= 20000) begin errs = errs + 1; $display("MISMATCH row %0d stuck at %0d of %0d", row, got, ng); i = 500; end
            repeat ($random & 3) @(negedge clk);
        end
        repeat (3000) @(negedge clk);
        if (errs == 0 && ea == 0 && eb == 0 && total > 100000 && em === 2'b11 && hits > 100 && midserve > 3 && midfetch > 3) $display("PASS rowread %0d rows %0d words, %0d prefetch hits, %0d/%0d flushes in mid-serve/fetch", i, total, hits, midserve, midfetch);
        else $display("FAIL rowread errs %0d %0d %0d words %0d hits %0d", errs, ea, eb, total, hits);
        $finish;
    end
endmodule
