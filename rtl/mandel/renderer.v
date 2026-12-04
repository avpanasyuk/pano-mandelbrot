// Renders PW x PH frames of escape counts into the back framebuffer with NCORE mandel_core pipelines, asks the
// display side to swap at its next vertical blank, then steps the zoom and renders the next frame.
//
// The cores are spread over the die, so nothing crosses between them and the centre in one clock without a
// register at each end:
// - Dispatch: each core has a one-deep pending register. The centre picks, from registered flags only, the
//   lowest core that is not busy and whose result FIFO has room for everything it may hold in flight, and
//   broadcasts the pixel through registers; the core takes it from pending when its ring has a free slot.
//   A core is busy from the pick until its take is seen back in the centre (3 clocks), so at most one pixel per
//   core is between the centre and its ring, and no result can overflow its FIFO.
// - Drain: one result every two clocks (choose a non-empty FIFO by fixed priority, then pop it) into the
//   framebuffer ({inside -> 0xffff, else the count}). Fixed priority cannot lose a result: a FIFO left waiting
//   only stops its core from being picked.
//
// Zoom about a fixed screen point P: per frame d -= d/64 and c -= (c - P)/64, so P keeps its place on the screen
// while everything grows around it. Below DMIN the motion reverses back to the start view, then the next P is
// drawn from a table by an LFSR. maxit grows with the depth reached.
module renderer #(
    parameter PW = 384,
    parameter PH = 216,
    parameter NCORE = 8,
    parameter [34:0] D0   = 35'h0016c16c1,     // 2.4 / 216: the start view is 4.27 x 2.4 around C0
    parameter [34:0] DMIN = 35'h000000100,     // 2^-23
    parameter [34:0] C0X  = 35'h7c0000000,     // -0.5
    parameter [34:0] C0Y  = 35'h000000000
) (
    input  wire        clk,
    input  wire        rst,
    // framebuffer write port
    output reg         fb_we,
    output reg         fb_buf,
    output reg  [16:0] fb_addr,
    output reg  [15:0] fb_data,
    // swap handshake with the display domain (toggles)
    output reg         swap_req,
    input  wire [NCORE-1:0] core_en,             // cores the dispatcher may use (all ones normally); quasi-static
    input  wire        swap_ack,       // already synchronised to clk
    output reg  [15:0] frames
);
    localparam W = 35, IDW = 17, ITW = 16;
    localparam NPIX = PW * PH;
    localparam FD = 32;                // result FIFO depth per core
    localparam MS = 6;                 // mandel_core's multiplier latency (mul35s)
    localparam INFLIGHT = MS + 5;      // pending 1 + mandel_core ring (1 + MS + 2) + its output register
    localparam ROOM = FD - INFLIGHT - 2; // the 2: room is one clock old, and one result may arrive meanwhile

    // ---------------- zoom state ----------------
    reg signed [W-1:0] cx, cy, d, tx, ty;
    reg [11:0]  level;
    reg         surf;
    reg [15:0]  lfsr;
    reg [ITW-1:0] maxit;

    reg [69:0] tgt;
    always @(*) begin
        case (lfsr[2:0])
            3'd0: tgt = {35'h7a0d046f1, 35'h010dfabd6};   // -0.743643887037151 +0.13182590420533i
            3'd1: tgt = {35'h7f30f463c, 35'h07a6798ad};   // -0.10109636384562 +0.95628651080914i
            3'd2: tgt = {35'h75fea5f85, 35'h002934acb};   // -1.25066 +0.02012i
            3'd3: tgt = {35'h7a09a0275, 35'h00e6cf41f};   // -0.7453 +0.1127i
            3'd4: tgt = {35'h72009d495, 35'h000000000};   // -1.7497 +0.0i
            3'd5: tgt = {35'h7eb6e235f, 35'h084cefaa4};   // -0.16070135 +1.0375665i
            3'd6: tgt = {35'h0240f5537, 35'h049de9601};   // 0.281717921930775 +0.5771052841488505i
            default: tgt = {35'h7981fbe99, 35'h019c8720c}; // -0.8115312340458353 +0.2014296112433656i
        endcase
    end

    // ---------------- frame sequencer state ----------------
    localparam S_SETUP = 3'd0, S_ISSUE = 3'd1, S_DRAIN = 3'd2, S_SWAP = 3'd3, S_STEP = 3'd4;
    reg [2:0]  state;
    reg [8:0]  setup_cnt;
    reg        back;                   // buffer being rendered
    reg signed [W-1:0] xl, px, py;
    reg [9:0]  ix;
    reg [8:0]  iy;
    reg [16:0] iaddr;
    reg [16:0] written;

    // per-frame corner offsets (PW/2)*d and (PH/2)*d, accumulated in S_SETUP (wrapped to W bits, as the model)
    localparam SETUP_N = (PW > PH ? PW : PH) / 2;
    reg signed [W-1:0] hwd, hhd;

    // ---------------- dispatch: pick, broadcast ----------------
    reg  [NCORE-1:0] busy;
    wire [NCORE-1:0] took_r;                     // registered at each core, seen here one clock later
    wire [NCORE-1:0] room;                       // registered at each core's FIFO

    wire [NCORE-1:0] can  = ~busy & room & core_en;
    wire [NCORE-1:0] pick = can & (~can + 1'b1);  // lowest set bit
    wire issued = (state == S_ISSUE) && (can != 0);

    reg  [NCORE-1:0]   bc_sel;
    reg  signed [W-1:0] bc_cx, bc_cy;
    reg  [IDW-1:0]     bc_id;
    always @(posedge clk) begin
        bc_sel <= issued ? pick : {NCORE{1'b0}};
        bc_cx  <= px; bc_cy <= py; bc_id <= iaddr;
        if (rst) busy <= 0;
        else     busy <= (busy | (issued ? pick : {NCORE{1'b0}})) & ~took_r;
    end

    // ---------------- cores, each with its pending register, reset copy and result FIFO ----------------
    wire [NCORE-1:0] ne;                         // FIFO non-empty
    wire [IDW+ITW:0] head [0:NCORE-1];           // FIFO head {inside, id, iter}
    reg  [NCORE-1:0] f_pop;

    genvar k;
    generate for (k = 0; k < NCORE; k = k + 1) begin : g_core
        (* equivalent_register_removal = "no" *) reg rst_c;
        always @(posedge clk) rst_c <= rst;

        reg                pv;
        reg signed [W-1:0] pcx, pcy;
        reg [IDW-1:0]      pid;
        (* equivalent_register_removal = "no" *) reg [ITW-1:0] maxit_c;
        wire               ready;
        wire               take = pv && ready;
        reg                took;
        always @(posedge clk) begin
            maxit_c <= maxit;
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
        mandel_core #(.W(W), .FRAC(31), .IDW(IDW), .ITW(ITW), .MS(MS)) u_core (
            .clk(clk), .rst(rst_c), .maxit(maxit_c),
            .in_valid(pv), .in_ready(ready), .in_cx(pcx), .in_cy(pcy), .in_id(pid),
            .out_valid(ovalid), .out_id(oid), .out_iter(oiter), .out_inside(oinside));

        reg [IDW+ITW:0] fmem [0:FD-1];
        reg [4:0] wp, rp;
        reg [5:0] fc;                            // occupancy, 0..FD
        reg       rm;
        always @(posedge clk) begin
            if (ovalid) fmem[wp] <= {oinside, oid, oiter};
            if (rst_c) begin wp <= 0; rp <= 0; fc <= 0; end
            else begin
                if (ovalid)   wp <= wp + 5'd1;
                if (f_pop[k]) rp <= rp + 5'd1;
                fc <= fc + ovalid - f_pop[k];
            end
            rm <= (fc <= ROOM);
        end
        assign room[k] = rm;
        assign ne[k]   = (fc != 0);
        assign head[k] = fmem[rp];
    end endgenerate

    // ---------------- drain ----------------
    reg [$clog2(NCORE)-1:0] sel, dsel;
    reg dr_phase;                      // 0: choose a FIFO, 1: pop it
    integer j;
    always @(*) begin
        sel = 0;
        for (j = NCORE - 1; j >= 0; j = j - 1) if (ne[j]) sel = j;
        f_pop = dr_phase ? ({{(NCORE-1){1'b0}}, 1'b1} << dsel) : {NCORE{1'b0}};
    end
    always @(posedge clk) begin
        if (rst) begin dr_phase <= 1'b0; dsel <= 0; end
        else if (!dr_phase) begin
            if (ne != 0) begin dsel <= sel; dr_phase <= 1'b1; end
        end else dr_phase <= 1'b0;
    end

    wire [IDW+ITW:0] hd = head[dsel];
    always @(posedge clk) begin
        fb_we   <= dr_phase && !rst;
        fb_buf  <= back;
        fb_addr <= hd[ITW +: IDW];
        fb_data <= hd[IDW+ITW] ? 16'hffff : hd[ITW-1:0];
    end

    // ---------------- sequencer ----------------
    always @(posedge clk) begin
        if (rst) begin
            state <= S_SETUP; setup_cnt <= 0; back <= 1'b1; swap_req <= 1'b0; frames <= 0;
            cx <= C0X; cy <= C0Y; d <= D0; level <= 0; surf <= 1'b0; lfsr <= 16'hace1; maxit <= 16'd64;
            tx <= 35'h7a0d046f1; ty <= 35'h010dfabd6;
            written <= 0;
        end else begin
            if (fb_we) written <= written + 1'b1;
            case (state)
            S_SETUP: begin                       // accumulate hwd/hhd for the new d
                setup_cnt <= setup_cnt + 1'b1;
                maxit <= 16'd64 + level[11:1];
                if (setup_cnt == 0) begin
                    hwd <= 0; hhd <= 0;
                end else if (setup_cnt <= SETUP_N) begin
                    if (setup_cnt <= PW / 2) hwd <= hwd + d;
                    if (setup_cnt <= PH / 2) hhd <= hhd + d;
                end else begin
                    xl <= cx - hwd;
                    px <= cx - hwd; py <= cy - hhd;
                    ix <= 0; iy <= 0; iaddr <= 0; written <= 0;
                    state <= S_ISSUE;
                end
            end
            S_ISSUE: if (issued) begin
                iaddr <= iaddr + 1'b1;
                if (ix == PW - 1) begin
                    ix <= 0; px <= xl; py <= py + d;
                    if (iy == PH - 1) state <= S_DRAIN; else iy <= iy + 1'b1;
                end else begin
                    ix <= ix + 1'b1; px <= px + d;
                end
            end
            S_DRAIN: if (written == NPIX) begin
                swap_req <= ~swap_req;
                state <= S_SWAP;
            end
            S_SWAP: if (swap_ack == swap_req) begin  // the display now shows what was rendered
                back <= ~back;
                frames <= frames + 1'b1;
                state <= S_STEP;
            end
            S_STEP: begin
                setup_cnt <= 0;
                state <= S_SETUP;
                lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
                if (!surf) begin
                    if (d > DMIN) begin
                        d <= d - (d >>> 6); cx <= cx - ((cx - tx) >>> 6); cy <= cy - ((cy - ty) >>> 6);
                        level <= level + 1'b1;
                    end else surf <= 1'b1;
                end else begin
                    if (d < D0) begin
                        d <= d + (d >>> 6); cx <= cx + ((cx - tx) >>> 6); cy <= cy + ((cy - ty) >>> 6);
                        if (level != 0) level <= level - 1'b1;
                    end else begin                   // back at the start view: snap, pick the next target
                        surf <= 1'b0; d <= D0; cx <= C0X; cy <= C0Y; level <= 0;
                        tx <= tgt[69:35]; ty <= tgt[34:0];
                    end
                end
            end
            default: state <= S_SETUP;
            endcase
        end
    end
endmodule
