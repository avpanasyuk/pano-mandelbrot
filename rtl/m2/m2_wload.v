// DDR2 write-load test for one chip, beside the running display: masked single-sample writes (as m2_keyfill makes them) at a
// paced rate over 2^AW samples from byte address BASE, in an order scrambled within 2^SCR samples; then all of it is read back
// in 32-word bursts and compared. The pattern changes with each pass, so a stale or a dropped write shows. The pace steps
// through eight periods (clocks per write), each for at least 2^STEP clocks, then the load stops.
// While writing, a 32-word read (data dropped) goes out every RDP clocks (0 = none): the display's extra reads in a fade.
// One write or burst is under way at a time, so min. period is 4. All flags are registered once (the MCB is at the die edge).
module m2_wload #(
    parameter AW = 21, STEP = 29, SCR = 5, RDP = 0,
    parameter [29:0] BASE = 30'h0800000
) (
    input  wire        clk, rst,
    input  wire        start,               // level
    output reg  [3:0]  step,                // current pace; 8 = finished
    output reg         bad,                 // a sample read back differs, ever
    output reg         late,                // the writes fell more than 64 behind the pace, ever
    output reg         wr_en,
    output reg  [63:0] wr_data,
    output reg  [7:0]  wr_mask,
    input  wire        wr_full,
    output reg         cmd_en,
    output reg  [2:0]  cmd_instr,
    output reg  [5:0]  cmd_bl,
    output reg  [29:0] cmd_addr,
    input  wire        cmd_full,
    output wire        rd_en,
    input  wire        rd_empty,
    input  wire [63:0] rd_data
);
    assign rd_en = 1'b1;
    reg blocked, wv; reg [63:0] wd;
    always @(posedge clk) begin blocked <= wr_full | cmd_full; wv <= ~rd_empty; wd <= rd_data; end

    function [5:0] period(input [2:0] k);
        case (k) 0: period = 44; 1: period = 22; 2: period = 16; 3: period = 11; 4: period = 8; 5: period = 6; 6: period = 5; default: period = 4; endcase
    endfunction
    function [15:0] pat(input [AW-1:0] i, input [7:0] p);      // sample i of pass p
        pat = i ^ {p, p} ^ (i >> 16);
    endfunction

    reg  [1:0]    st;                       // 0 idle, 1 writing, 2 wait for the last write, 3 reading
    reg  [AW-1:0] n;                        // samples issued
    reg  [7:0]    pass;
    reg  [5:0]    tick;
    reg  [7:0]    debt;                     // writes due and not yet issued
    reg  [1:0]    ph;
    reg  [STEP:0] tmr;
    reg  [11:0]   gap;
    reg  [AW-3:0] rw;                       // words read back
    reg  [AW-8:0] bn;                       // bursts commanded
    reg  [7:0]    rt; reg rdue; reg [AW-8:0] ra;
    reg           outst;                    // a burst under way
    reg           last;                     // all bursts commanded
    reg  [AW-1:0] i; integer b;
    always @(*) begin i = n; for (b = 0; b < SCR; b = b + 1) i[b] = n[SCR-1-b]; end
    wire          due = (tick == period(step[2:0]) - 6'd1);
    wire          go  = (st == 2'd1) && ph == 2'd0 && debt != 0 && !blocked && !rdue;
    wire          rgo = (st == 2'd1) && ph == 2'd0 && rdue && !blocked;
    wire [15:0]   pt  = pat(i, pass);
    integer k;
    reg           chk; reg [63:0] chk_d; reg [AW-3:0] chk_w;
    always @(posedge clk) begin
        wr_en <= 0; cmd_en <= 0; chk <= 0;
        if (rst) begin
            st <= 0; n <= 0; pass <= 0; tick <= 0; debt <= 0; ph <= 0; tmr <= 0; step <= 0; bad <= 0; late <= 0; gap <= 0;
            rw <= 0; bn <= 0; outst <= 0; last <= 0; rt <= 0; rdue <= 0; ra <= 0;
        end else begin
            if (st != 2'd0 && !tmr[STEP]) tmr <= tmr + 1'b1;
            if (st == 2'd0) begin
                if (start && step < 4'd8) st <= 2'd1;
            end
            // writes
            if (st == 2'd1) begin
                tick <= due ? 6'd0 : tick + 6'd1;
                debt <= debt + {7'd0, due & ~&debt} - {7'd0, go};
                if (debt > 8'd64) late <= 1;
                if (go) begin
                    wr_en <= 1; wr_data <= {4{pt}}; wr_mask <= ~(8'h03 << {i[1:0], 1'b0});
                    cmd_instr <= 3'b000; cmd_bl <= 6'd0; cmd_addr <= BASE + {{(29-AW){1'b0}}, i[AW-1:2], 3'd0};
                    ph <= 2'd1; n <= n + 1'b1;
                    if (&n) begin st <= 2'd2; gap <= 0; end
                end
                if (RDP != 0) begin
                    rt <= (rt == RDP - 1) ? 8'd0 : rt + 8'd1;
                    if (rgo) rdue <= 0; else if (rt == RDP - 1) rdue <= 1;
                    if (rgo) begin
                        cmd_en <= 1; cmd_instr <= 3'b001; cmd_bl <= 6'd31; cmd_addr <= BASE + {{(29-AW){1'b0}}, ra, 8'd0};
                        ra <= ra + 1'b1; ph <= 2'd2;
                    end
                end
            end else begin tick <= 0; debt <= 0; rt <= 0; rdue <= 0; end
            case (ph)
                2'd1: begin cmd_en <= 1; ph <= 2'd2; end
                2'd2: ph <= 2'd3;
                2'd3: ph <= 2'd0;
                default: ;
            endcase
            // the writes have left the FIFOs after 4096 clocks
            if (st == 2'd2) begin
                gap <= gap + 12'd1;
                if (&gap) begin st <= 2'd3; rw <= 0; bn <= 0; outst <= 0; last <= 0; gap <= 0; end
            end
            // reads: a burst every 1024 clocks at most (a light load beside the display)
            if (st == 2'd3) begin
                gap <= gap + 12'd1;
                if (!outst && !last && gap[9:0] == 10'd0 && !blocked) begin
                    cmd_en <= 1; cmd_instr <= 3'b001; cmd_bl <= 6'd31; cmd_addr <= BASE + {{(29-AW){1'b0}}, bn, 8'd0};
                    outst <= 1; bn <= bn + 1'b1; last <= &bn;
                end
                if (wv) begin
                    rw <= rw + 1'b1; chk <= 1; chk_d <= wd; chk_w <= rw;
                    if (&rw[4:0]) outst <= 0;
                    if (&rw) begin st <= 2'd0; n <= 0; pass <= pass + 8'd1; if (tmr[STEP]) begin step <= step + 4'd1; tmr <= 0; end end
                end
            end
            if (chk) for (k = 0; k < 4; k = k + 1)
                if (chk_d[16*k +: 16] != pat({chk_w, 2'd0} + k, pass - {7'd0, st == 2'd0})) bad <= 1;
        end
    end
endmodule
