// Renders one NX x NY keyframe with NCORE mandel_core pipelines into DDR2: for each row pair and column, both rows' samples, so
// the two chips (even rows A, odd rows B) each get half of the writes. Results come back out of order; each is its own masked
// write through a m2_wport, so their order does not matter. Dispatch and drain are renderer.v's (see there for why the
// registers sit where they do): each core has a pending register and a 32-entry result FIFO, the drain is one result every
// two clocks, and it stops while a write port has no room (so FIFOs fill and the dispatcher stops picking).
// start (a pulse while idle): base, x0, y0, d, maxit are taken. done (level, until the next start): every sample has been
// accepted by the MCB and 4096 clocks have passed. Samples: 12.4 smooth counts, 16 n + smooth.hex[8 |z|^2] (scripts/m2_smooth.py), 0xffff = inside.
// |z|^2 < 64 at the escape: |c| <= 2 after the first iteration, so |z| <= 6. maxit at most 4094. NX a multiple of 4, NY even.
module m2_render #(
    parameter NX = 2964, NY = 1668, NCORE = 16
) (
    input  wire        clk, rst,
    input  wire        start,
    output reg         done,
    input  wire [25:0] base,
    input  wire signed [44:0] x0, y0, d,    // 4.31 and 10 more fraction bits, dropped (rounded down) for each pixel
    input  wire [15:0] maxit,
    output wire [1:0]  wr_en,               // chip A = bit 0
    output wire [127:0] wr_data,
    output wire [15:0] wr_mask,
    input  wire [1:0]  wr_full,
    output wire [1:0]  cmd_en,
    output wire [59:0] cmd_addr,
    input  wire [1:0]  cmd_full
);
    localparam IDW = 23, ITW = 16;
    localparam FD = 32, MS = 6, INFLIGHT = MS + 5, ROOM = FD - INFLIGHT - 2;
    localparam [22:0] NPIX = NX * NY;

    // ---------------- sequencer ----------------
    reg               run;
    reg signed [44:0] dr, xl, px, py;       // py: the pair's first row
    reg [25:0]        baser;
    reg [15:0]        mr;
    reg [11:0]        ix;
    reg [10:0]        pair;                 // row >> 1
    reg               lsb, issuing;
    reg [22:0]        acc_n;
    reg [11:0]        tail;

    // ---------------- dispatch ----------------
    reg  [NCORE-1:0] busy;
    wire [NCORE-1:0] took_r, room;
    wire [NCORE-1:0] can  = ~busy & room;
    wire [NCORE-1:0] pick = can & (~can + 1'b1);
    wire             issued = issuing && (can != 0);
    wire signed [44:0]  pyd = py + dr;
    reg  [NCORE-1:0]    bc_sel;
    reg  signed [34:0]  bc_cx, bc_cy;
    reg  [IDW-1:0]      bc_id;
    always @(posedge clk) begin
        bc_sel <= issued ? pick : {NCORE{1'b0}};
        bc_cx <= px[44:10]; bc_cy <= lsb ? pyd[44:10] : py[44:10]; bc_id <= {pair[9:0], lsb, ix};
        if (rst) busy <= 0;
        else     busy <= (busy | (issued ? pick : {NCORE{1'b0}})) & ~took_r;
    end

    // ---------------- cores ----------------
    wire [NCORE-1:0] ne;
    wire [IDW+ITW:0] head [0:NCORE-1];
    wire [8:0]       hmag [0:NCORE-1];
    reg  [NCORE-1:0] f_pop;
    genvar k;
    generate for (k = 0; k < NCORE; k = k + 1) begin : g_core
        (* equivalent_register_removal = "no" *) reg rst_c;
        always @(posedge clk) rst_c <= rst;
        reg                 pv;
        reg signed [34:0]   pcx, pcy;
        reg [IDW-1:0]       pid;
        (* equivalent_register_removal = "no" *) reg [ITW-1:0] maxit_c;
        wire                ready;
        wire                take = pv && ready;
        reg                 took;
        always @(posedge clk) begin
            maxit_c <= mr;
            if (bc_sel[k]) begin pcx <= bc_cx; pcy <= bc_cy; pid <= bc_id; end
            if (rst_c)          pv <= 1'b0;
            else if (bc_sel[k]) pv <= 1'b1;
            else if (take)      pv <= 1'b0;
            took <= take;
        end
        assign took_r[k] = took;
        wire           ovalid, oinside;
        wire [IDW-1:0] oid;
        wire [ITW-1:0] oiter;
        wire [8:0]     omag;
        mandel_core #(.W(35), .FRAC(31), .IDW(IDW), .ITW(ITW), .MS(MS)) u_core (
            .clk(clk), .rst(rst_c), .maxit(maxit_c),
            .in_valid(pv), .in_ready(ready), .in_cx(pcx), .in_cy(pcy), .in_id(pid),
            .out_valid(ovalid), .out_id(oid), .out_iter(oiter), .out_inside(oinside),
            .out_mag(omag));
        reg [IDW+ITW:0] fmem [0:FD-1];
        reg [8:0]       fmag [0:FD-1];      // apart from fmem: ISim misses a change in a read of a 49-bit memory
        reg [4:0] wp, rp;
        reg [5:0] fc;
        reg       rm, ner;                  // ner: not empty after this clock's pop (an arrival shows one clock late)
        always @(posedge clk) begin
            if (ovalid) begin fmem[wp] <= {oinside, oid, oiter}; fmag[wp] <= omag; end
            if (rst_c) begin wp <= 0; rp <= 0; fc <= 0; end
            else begin
                if (ovalid)   wp <= wp + 5'd1;
                if (f_pop[k]) rp <= rp + 5'd1;
                fc <= fc + ovalid - f_pop[k];
            end
            rm <= (fc <= ROOM);
            ner <= !rst_c && (fc[5:1] != 0 || (fc[0] && !f_pop[k]));
        end
        assign room[k] = rm;
        assign ne[k]   = ner;
        assign head[k] = fmem[rp];
        assign hmag[k] = fmag[rp];
    end endgenerate

    // ---------------- drain into the two write ports ----------------
    reg [$clog2(NCORE)-1:0] sel, dsel;
    reg dr_phase;
    wire [1:0] prdy;
    integer j;
    always @(*) begin
        sel = 0;
        for (j = NCORE - 1; j >= 0; j = j - 1) if (ne[j]) sel = j;
        f_pop = dr_phase ? ({{(NCORE-1){1'b0}}, 1'b1} << dsel) : {NCORE{1'b0}};
    end
    always @(posedge clk) begin
        if (rst) begin dr_phase <= 1'b0; dsel <= 0; end
        else if (!dr_phase) begin
            if (ne != 0 && prdy == 2'b11) begin dsel <= sel; dr_phase <= 1'b1; end
        end else dr_phase <= 1'b0;
    end
    wire [IDW+ITW:0] hd = head[dsel];
    (* rom_style = "distributed" *) reg [5:0] smooth [0:511];
    initial $readmemh("smooth.hex", smooth);
    reg  [1:0]  jv, kv, iv;                 // drained, fraction looked up, added
    reg  [10:0] jrowh, krowh, irowh; reg [11:0] jcol, kcol, icol; reg [15:0] icnt;
    reg  [11:0] jn, kn; reg jin, kin; reg [8:0] jmag; reg signed [5:0] kfr;
    always @(posedge clk) begin
        jv[0] <= dr_phase && !rst && !hd[ITW+12];
        jv[1] <= dr_phase && !rst &&  hd[ITW+12];
        jrowh <= {1'b0, hd[ITW+13 +: 10]}; jcol <= hd[ITW +: 12];
        jn    <= hd[11:0]; jin <= hd[IDW+ITW]; jmag <= hmag[dsel];
        kv    <= rst ? 2'b00 : jv; krowh <= jrowh; kcol <= jcol;
        kn    <= jn; kin <= jin; kfr <= smooth[jmag];
        iv    <= rst ? 2'b00 : kv; irowh <= krowh; icol <= kcol;
        icnt  <= kin ? 16'hffff : {kn, 4'd0} + {{10{kfr[5]}}, kfr};
    end
    wire [1:0] acc;
    genvar g;
    generate for (g = 0; g < 2; g = g + 1) begin : wp
        m2_wport u_wp (.clk(clk), .rst(rst), .base(baser), .in_valid(iv[g]), .in_ready(prdy[g]), .in_rowh(irowh), .in_col(icol),
            .in_cnt(icnt), .accepted(acc[g]), .wr_en(wr_en[g]), .wr_data(wr_data[64*g +: 64]), .wr_mask(wr_mask[8*g +: 8]),
            .wr_full(wr_full[g]), .cmd_en(cmd_en[g]), .cmd_addr(cmd_addr[30*g +: 30]), .cmd_full(cmd_full[g]));
    end endgenerate

    always @(posedge clk) begin
        if (rst) begin
            run <= 0; issuing <= 0; done <= 0; acc_n <= 0; tail <= 0; ix <= 0; pair <= 0; lsb <= 0;
        end else begin
            acc_n <= acc_n + {22'd0, acc[0]} + {22'd0, acc[1]};
            if (start && !run) begin
                run <= 1; issuing <= 1; done <= 0; acc_n <= 0; tail <= 0; ix <= 0; pair <= 0; lsb <= 0;
                baser <= base; dr <= d; xl <= x0; px <= x0; py <= y0; mr <= maxit;
            end
            if (issued) begin
                lsb <= ~lsb;
                if (lsb) begin
                    if (ix == NX - 1) begin
                        ix <= 0; px <= xl; py <= py + (dr <<< 1); pair <= pair + 11'd1;
                        if (pair == NY / 2 - 1) issuing <= 0;
                    end else begin ix <= ix + 12'd1; px <= px + dr; end
                end
            end
            if (run && !issuing && acc_n == NPIX) begin
                if (&tail) begin run <= 0; done <= 1; end else tail <= tail + 12'd1;
            end
        end
    end
endmodule
