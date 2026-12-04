// Resampler: row sequencer + vertical stage + column buffer with horizontal stage, for one keyframe (hard cut).
// Row source: req_valid/req_row/req_ready ask for one keyframe row; its NG = ceil(n/4) beats of 4 coloured samples then
// arrive on in_valid/in_smp in column order,
// from the clock after req_ready on, with any gaps; beats beyond NG are ignored. One row is in flight at a time.
// Display: line_start (one clock) once per output line; PIX pixels of it leave on out_valid, then the buffer is free.
// A line asked for before it is ready raises underrun (latched until the next frame) and leaves out_valid low; the
// frame's later lines then come out one slot late (a one-line shift down; the bottom line is lost). A source that never answers shows as underrun too.
// Frame values (e0x, e0y, s, width, n, rows, ng, rec0, rec1) are one record, steady from frame_start to the next one.
// frame_start may come at any time: a row in flight is finished and dropped first, then the frame starts clean. Every footprint must lie inside the keyframe:
// what the stages do beyond its edge (rows replicate, columns weigh zero) is only there to stay safe, not a picture.
// Scale: rec0 for a line floor(256 s) units high, rec1 for one unit more; both 2^30 / (width * height), at most 2^14.
module m2_resample #(parameter LINES = 1080, PIX = 1920) (
    input  wire               clk, rst,
    input  wire               frame_start,
    input  wire signed [38:0] e0x, e0y,
    input  wire [25:0]        s,
    input  wire [9:0]         width,
    input  wire [12:0]        n, rows,          // keyframe samples per row, rows; both at least 1
    input  wire [9:0]         ng,               // beats per row
    input  wire [14:0]        rec0, rec1,
    output wire               req_valid,
    output wire [12:0]        req_row,
    input  wire               req_ready,
    input  wire               in_valid,
    input  wire [143:0]       in_smp,
    input  wire               line_start,
    output wire               out_valid,
    output wire [35:0]        out_lin,
    output reg                underrun,
    output wire               bad, outside     // frame record out of range; a row outside the keyframe
);
    wire        cv, cfresh, clast, ccarry, cwide, cdone;
    wire [12:0] crow;
    wire [8:0]  cw;
    reg         busy, issued;                   // a row's beats are coming; the request was taken
    reg  [9:0]  beat;
    reg  [1:0]  full;                           // per buffer: complete, not yet shown
    reg  [1:0]  fwide;
    reg         wbuf, rbuf;
    wire        beat_last = in_valid && busy && beat == ng - 10'd1;
    // a row that ends a line writes to wbuf: hold it back until that buffer is free and the previous line has drained
    reg  [3:0]  drain;
    reg         pend;                           // a frame start waiting for the row in flight
    wire        fs = pend && !busy && !issued;
    wire        go = cv && !pend && !busy && !issued && (!clast || (!full[wbuf] && drain == 0));

    m2_rowseq #(.LINES(LINES)) u_seq (.clk(clk), .rst(rst), .start(fs), .e0(e0y), .s(s), .n(rows),
        .cmd_valid(cv), .cmd_ready(beat_last), .row(crow), .w(cw), .fresh(cfresh), .last(clast), .carry(ccarry), .wide(cwide),
        .done(cdone), .bad(bad), .outside(outside));

    reg rq;
    assign req_valid = rq;
    assign req_row   = crow;
    always @(posedge clk)
        if (rst) begin busy <= 0; issued <= 0; rq <= 0; beat <= 0; pend <= 0; end
        else begin
            if (frame_start) pend <= 1;
            else if (fs) pend <= 0;
            if (go) begin rq <= 1; issued <= 1; end
            if (rq && req_ready) begin rq <= 0; busy <= 1; beat <= 0; end
            if (busy && in_valid) begin
                beat <= beat + 10'd1;
                if (beat_last) begin busy <= 0; issued <= 0; end
            end
        end

    wire         ov;
    wire [9:0]   oa;
    wire [167:0] os;
    m2_vstage u_v (.clk(clk), .in_valid(in_valid & busy), .in_addr(beat), .in_smp(in_smp), .w(cw), .fresh(cfresh),
                   .last(clast), .carry(ccarry), .out_valid(ov), .out_addr(oa), .out_sum(os));

    // buffer hand-over: the vertical sums leave m2_vstage 5 clocks after their beat; drain covers that and the RAM write
    reg        late;
    reg  [4:0] hold;
    reg        active;
    reg [10:0] px;
    wire       start_ok = line_start && full[rbuf] && !active && !pend;
    always @(posedge clk)
        if (rst || fs) begin
            full <= 0; wbuf <= 0; rbuf <= 0; drain <= 0; active <= 0; px <= 0; hold <= 0; fwide <= 0; underrun <= !rst && (line_start || late); late <= 0;
        end else begin
            if (line_start && pend) late <= 1;   // asked for while a restart waits: still an underrun
            if (beat_last && clast) drain <= 4'd8;
            else if (drain != 0) drain <= drain - 4'd1;
            if (beat_last && clast) fwide[wbuf] <= cwide;
            if (drain == 4'd1) begin full[wbuf] <= 1; wbuf <= ~wbuf; end
            if (line_start && !start_ok) underrun <= 1;
            if (start_ok) begin active <= 1; px <= 0; hold <= 0; end
            else if (active) begin
                if (px != PIX) px <= px + 11'd1;
                else begin
                    hold <= hold + 5'd1;
                    if (hold == 5'd20) begin active <= 0; full[rbuf] <= 0; rbuf <= ~rbuf; end
                end
            end
        end
    wire [14:0] rec = fwide[rbuf] ? rec1 : rec0;
    // the cycle after start_ok the accumulator holds pixel 0 and px is 0
    m2_hstage u_h (.clk(clk), .flush(fs | rst), .in_valid(ov), .wr_buf(wbuf), .in_addr(oa), .in_sum(os), .rd_load(start_ok), .rd_adv(active && px != PIX),
                   .rd_valid(active && px != PIX), .rd_buf(rbuf), .e0(e0x), .s(s), .width(width), .n(n), .rec(rec),
                   .out_valid(out_valid), .out_lin(out_lin));
endmodule
