// Fills one keyframe in DDR2 once, with one mandel_core: NX x NY samples of 12.4 counts (whole counts; 0xFFFF = inside),
// laid out as m2_rowread reads them. Results come out of order, so each is its own masked one-word write (one DDR2 burst).
// NX a multiple of 4. done rises 4096 clocks after the last write command. MAXIT at most 4094.
module m2_keyfill #(
    parameter NX = 2964, NY = 1668,
    parameter signed [34:0] X0 = 35'h0, Y0 = 35'h0, D = 35'h0,       // scripts/m2_tables.py prints them
    parameter [15:0] MAXIT = 16'd256
) (
    input  wire         clk, rst,
    input  wire         start,              // level: both controllers calibrated
    output reg          done,
    // write ports, chip A = bit 0, B = bit 1; address, data and mask are shared
    output reg  [1:0]   wr_en,
    output reg  [63:0]  wr_data,
    output reg  [7:0]   wr_mask,            // 1 = byte not written (UG388 p. 28)
    input  wire [1:0]   wr_full,
    output reg  [1:0]   cmd_en,
    output reg  [29:0]  cmd_addr,
    input  wire [1:0]   cmd_full
);
    // issue: at most 16 samples between here and their write, which is what the FIFO holds
    reg  [11:0] col, row;
    reg signed [34:0] px, py;
    reg  [4:0]  credit;
    reg         issuing, over;
    wire        rdy, ov, oin;
    wire [23:0] oid;
    wire [15:0] oit;
    wire        iv = issuing && credit != 5'd0;
    wire        take = iv && rdy;
    mandel_core #(.IDW(24)) u_core (.clk(clk), .rst(rst), .maxit(MAXIT), .in_valid(iv), .in_ready(rdy), .in_cx(px), .in_cy(py),
        .in_id({row, col}), .out_valid(ov), .out_id(oid), .out_iter(oit), .out_inside(oin));

    reg  [39:0] fm [0:15];
    reg  [3:0]  wp, rp;
    reg  [40:0] hd;                          // {valid, id, count}
    reg  [1:0]  ph;                          // 0 wait, 1 data, 2 command, 3 gap (the flags catch up)
    reg  [11:0] tail;
    wire [11:0] hr = hd[39:28], hc = hd[27:16];
    reg  [1:0]  blocked;                     // registered: the MCBs are at the die edges; ph leaves the flags the time
    always @(posedge clk) blocked <= wr_full | cmd_full;
    wire        go = hd[40] && ph == 2'd0 && !blocked[hr[0]];
    always @(posedge clk) begin
        if (ov) fm[wp] <= {oid, oin ? 16'hffff : {oit[11:0], 4'd0}};
        wr_en <= 2'b00; cmd_en <= 2'b00;
        if (rst) begin
            col <= 0; row <= 0; px <= X0; py <= Y0; credit <= 5'd16; issuing <= 0; over <= 0; wp <= 0; rp <= 0;
            hd <= 0; ph <= 0; done <= 0; tail <= 0;
        end else begin
            if (start && !over) issuing <= 1;
            if (take) begin
                if (col == NX - 1) begin
                    col <= 0; px <= X0; py <= py + D; row <= row + 12'd1;
                    if (row == NY - 1) begin issuing <= 0; over <= 1; end
                end else begin col <= col + 12'd1; px <= px + D; end
            end
            if (ov) wp <= wp + 4'd1;
            credit <= credit - {4'd0, take} + {4'd0, ph == 2'd3};
            if (!hd[40] && wp != rp) begin hd <= {1'b1, fm[rp]}; rp <= rp + 4'd1; end
            case (ph)
                2'd0: if (go) begin
                    wr_en[hr[0]] <= 1; wr_data <= {4{hd[15:0]}}; wr_mask <= ~(8'h03 << {hc[1:0], 1'b0});
                    cmd_addr <= ({19'd0, hr[11:1]} << 12) + ({19'd0, hr[11:1]} << 11) + {17'd0, hc[11:2], 3'd0};
                    ph <= 2'd1;
                end
                2'd1: begin cmd_en[hr[0]] <= 1; ph <= 2'd2; end
                2'd2: ph <= 2'd3;
                default: begin ph <= 2'd0; hd[40] <= 0; end
            endcase
            if (over && credit == 5'd16) begin
                if (&tail) done <= 1; else tail <= tail + 12'd1;
            end
        end
    end
endmodule
