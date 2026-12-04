// Keyframe row reader: answers m2_resample's row requests from two MCB 64-bit read ports (chip A holds the even rows,
// chip B the odd ones). The ports run on clk: an MCB's user clocks are asynchronous to its own (UG388 p. 39).
// Row r is at base + (r >> 1) * 6144 bytes of its chip (3072 samples x 16 bits, 3 DDR2 pages); a 64-bit word is 4
// samples, the first in the low 16 bits. ng words are read in bursts of 32 and one shorter one.
// Each chip has a fetch engine and a one-row buffer. A requested row that is not there yet is fetched; while a row is
// served, the next one is fetched from the other chip, so the chips work at the same time. (A fetch past the last row
// is harmless: the words are dropped.)
// The words leave in order on out_valid, with gaps and without back-pressure (the consumer must take them all).
// At most 64 words per port are commanded and not yet taken, which is what its FIFO holds.
// base may change at any time, with flush high for one clock with the new value: buffered rows are forgotten, a fetch in
// progress runs out (its commanded words cannot be recalled) and is dropped, and a row being served still completes, as
// the old row (m2_resample drops it on a restart). ng changes only while nothing is fetched or served.
// ready: both controllers' calib_done, synchronised, and the keyframe in place. rst only with the MCBs.
module m2_rowread (
    input  wire         clk, rst,
    input  wire         ready,
    input  wire         flush,
    input  wire [25:0]  base,               // byte address, a multiple of 2048
    input  wire [9:0]   ng,                 // words per row, at least 1
    input  wire         req_valid,
    input  wire [12:0]  req_row,            // steady while req_valid
    output wire         req_ready,
    output reg          out_valid,
    output reg  [63:0]  out_cnt,
    // chip A in the low part of each, chip B above
    output wire [1:0]   cmd_en,
    output wire [11:0]  cmd_bl,
    output wire [59:0]  cmd_addr,
    input  wire [1:0]   cmd_full,
    output wire [1:0]   rd_en,
    input  wire [1:0]   rd_empty,
    input  wire [127:0] rd_data
);
    assign rd_en = 2'b11;                   // allowed on an empty FIFO (UG388 p. 54)
    reg         srv, ssel;                  // a row is being served, from which buffer
    reg         hit;
    reg         pv;                         // a row to prefetch
    reg  [12:0] prow;
    reg  [9:0]  rp;                         // next word to serve
    reg         rv1, rv2, rs1, rs2;
    wire [1:0]  act, tagv;
    wire [12:0] tag0, tag1;
    wire [10:0] wc0, wc1;
    wire        c    = req_row[0];
    wire        same = c ? (tagv[1] && tag1 == req_row) : (tagv[0] && tag0 == req_row);
    wire        take = req_valid & hit & ready & ~srv & ~flush;
    assign req_ready = hit & ready & ~srv & ~flush;
    // a miss: checked twice in a row so that a fetch started by the last clock's prefetch is seen
    reg         missed;
    reg  [1:0]  start;
    reg  [12:0] start_row;
    initial start = 0;
    wire        miss = req_valid & ready & ~srv & ~same & ~flush;
    wire [1:0]  go_miss = {c, ~c} & {2{miss & missed}} & ~act & ~start;
    wire        have = prow[0] ? (tagv[1] && tag1 == prow) : (tagv[0] && tag0 == prow);
    wire [1:0]  go_pre  = {prow[0], ~prow[0]} & {2{pv & ready & ~have & ~flush}} & ~act & ~start;
    // the decision is registered (the tag compare and the address sum do not fit one clock); an engine whose start is still
    // in the register is not started again
    always @(posedge clk) begin
        start <= rst ? 2'b00 : go_miss | (go_pre & {2{~(miss & missed)}});
        start_row <= (miss & missed) ? req_row : prow;
    end

    wire        more = srv && (rp < (ssel ? wc1 : wc0));
    wire [127:0] buf_q;
    always @(posedge clk) begin
        hit <= req_valid & same & ~srv & ~flush;
        missed <= miss;
        rv1 <= more; rs1 <= ssel; rv2 <= rv1; rs2 <= rs1;
        out_valid <= rv2;
        out_cnt   <= rs2 ? buf_q[127:64] : buf_q[63:0];
        if (rst) begin srv <= 0; hit <= 0; pv <= 0; missed <= 0; rv1 <= 0; rv2 <= 0; out_valid <= 0; rp <= 0; end
        else begin
            if (take) begin srv <= 1; ssel <= c; rp <= 0; hit <= 0; pv <= 1; prow <= req_row + 13'd1; end
            else if (flush || (miss & missed) || (pv && (have || |go_pre))) pv <= 0;
            if (more) begin
                rp <= rp + 10'd1;
                if (rp == ng - 10'd1) srv <= 0;
            end
        end
    end

    genvar g;
    generate for (g = 0; g < 2; g = g + 1) begin : eng
        reg         a_act, t_v, cen;
        reg  [12:0] t;
        reg  [25:0] addr;
        reg  [9:0]  todo, left;
        reg  [10:0] wc;                     // words in the buffer
        reg  [6:0]  inflight;
        reg  [5:0]  bl;
        reg  [29:0] ca;
        initial begin a_act = 0; t_v = 0; cen = 0; inflight = 0; todo = 0; left = 0; wc = 0; end
        (* ram_style = "block" *) reg [63:0] mem [0:1023];
        reg  [63:0] q, q2;
        // the MCB is at the die edge: its flags and data are registered before use. rd_en is always high, so each clock with
        // data is one word. cmd_full a clock late is safe: an engine has at most 3 commands in the 4-deep FIFO.
        reg         wv, cfull;
        reg  [63:0] wd;
        initial begin wv = 0; cfull = 0; end
        always @(posedge clk) begin wv <= ~rd_empty[g]; wd <= rd_data[64*g +: 64]; cfull <= cmd_full[g]; end
        wire        pop = a_act & wv;
        wire [5:0]  len = (todo >= 10'd32) ? 6'd32 : todo[5:0];
        wire        go  = a_act && todo != 0 && inflight <= 7'd32 && !cen && !cfull;
        always @(posedge clk) begin
            if (pop) mem[wc[9:0]] <= wd;
            q <= mem[rp]; q2 <= q;
            cen <= 1'b0;
            if (rst) begin a_act <= 0; t_v <= 0; inflight <= 0; todo <= 0; left <= 0; wc <= 0; end
            else begin
                if (start[g]) begin
                    a_act <= 1; t_v <= 1; t <= start_row; todo <= ng; left <= ng; wc <= 0;
                    addr <= base + {2'd0, start_row[12:1], 12'd0} + {3'd0, start_row[12:1], 11'd0};
                end
                if (flush) t_v <= 0;
                if (go) begin
                    cen <= 1; bl <= len - 6'd1; ca <= {4'd0, addr};
                    addr <= addr + 26'd256; todo <= todo - {4'd0, len};
                end
                inflight <= inflight + (go ? {1'b0, len} : 7'd0) - {6'd0, pop};
                if (pop) begin
                    wc <= wc + 11'd1; left <= left - 10'd1;
                    if (left == 10'd1) a_act <= 0;
                end
            end
        end
        assign cmd_en[g] = cen;
        assign cmd_bl[6*g +: 6] = bl;
        assign cmd_addr[30*g +: 30] = ca;
        assign act[g] = a_act;
        assign tagv[g] = t_v;
        assign buf_q[64*g +: 64] = q2;
        if (g == 0) begin : lo assign tag0 = t; assign wc0 = wc; end
        else begin : hi assign tag1 = t; assign wc1 = wc; end
    end endgenerate
endmodule
