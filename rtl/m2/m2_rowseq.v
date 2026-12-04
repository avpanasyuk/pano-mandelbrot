// Row sequencer: turns a frame's first edge and pitch into the row commands m2_vstage needs, one per keyframe row, in order.
// Line k covers [e(k), e(k+1)) in 1/256 rows, e(k) = (e0 + k*s) >> 16. Guarantees 1 <= w <= 256 and, for 1 <= s < 2, a line
// total of at most 512. s must be >= 1 (a row then never spans three lines); bad is raised, and no command issued, if s < 1 or s >= 2. n >= 1.
// Rows outside [0, n) are replaced by the nearest one (edge replication): no request ever leaves the keyframe.
// wide: this line's footprint is one unit wider than floor(256 s), so the scale 1/s^2 can be taken per line.
module m2_rowseq #(parameter LINES = 1080) (
    input  wire               clk,
    input  wire               rst,
    input  wire               start,    // one clock; e0, s, n steady until done
    input  wire signed [38:0] e0,       // 24 fraction bits
    input  wire [25:0]        s,        // 2.24
    input  wire [12:0]        n,
    output reg                cmd_valid,
    input  wire               cmd_ready,
    output reg  [12:0]        row,
    output reg  [8:0]         w,
    output reg                fresh, last, carry, wide,
    output reg                done,     // high after the last command is taken, until start
    output reg                bad,
    output reg                outside  // a row of this frame was outside [0, n) (latched until start)
);
    localparam IDLE = 0, NEXT = 1, CALC = 2, EMIT = 3;
    reg [1:0]  st;
    reg [10:0] line;
    reg signed [38:0] acc;              // e(line+1) after NEXT
    reg signed [22:0] ea, eb;           // this line's edges, 1/256 rows
    reg signed [14:0] r;                // current row
    reg carried;
    wire signed [22:0] lo = {r, 8'd0};
    wire signed [22:0] hi = lo + 23'sd256;
    wire signed [22:0] a  = (ea > lo) ? ea : lo;
    wire signed [22:0] b  = (eb < hi) ? eb : hi;
    wire signed [22:0] wd = b - a;
    wire signed [22:0] len = eb - ea;
    always @(posedge clk)
        if (rst) begin
            st <= IDLE; cmd_valid <= 0; done <= 0; bad <= 0; carried <= 0; line <= 0; fresh <= 0; last <= 0; carry <= 0; w <= 0; row <= 0; wide <= 0; outside <= 0;
        end else if (start) begin             // from any state
                acc <= e0 + $signed({13'd0, s}); ea <= e0[38:16]; r <= e0[38:24]; cmd_valid <= 0; outside <= 0;
                line <= 0; carried <= 0; done <= 0; bad <= (s < 26'h1000000) | (s >= 26'h2000000);
                st <= (s >= 26'h1000000 && s < 26'h2000000) ? NEXT : IDLE;  // out of range: no commands
        end else case (st)
            IDLE: ;
            NEXT: begin eb <= acc[38:16]; st <= CALC; end
            CALC: begin
                w <= wd[8:0]; fresh <= ~carried & (ea >= lo);
                last <= (eb <= hi); carry <= (eb < hi);
                wide <= (len[9:0] != {1'b0, s[24:16]});
                row <= r[14] ? 13'd0 : (r[13:0] >= {1'b0, n}) ? n - 13'd1 : r[12:0];
                if (r[14] || r[13:0] >= {1'b0, n}) outside <= 1;
                cmd_valid <= 1; st <= EMIT;
            end
            EMIT: if (cmd_ready) begin
                cmd_valid <= 0; r <= r + 15'sd1; carried <= carry;
                if (last) begin
                    ea <= eb; acc <= acc + $signed({13'd0, s}); line <= line + 11'd1;
                    if (line == LINES - 1) begin done <= 1; st <= IDLE; end
                    else st <= NEXT;
                end else st <= CALC;
            end
        endcase
endmodule
