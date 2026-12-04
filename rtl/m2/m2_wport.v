// Renderer side of one chip's MCB write port: samples in, each a masked single-word write (one DDR2 burst, as m2_keyfill).
// Rows alternate between the chips: row r of the keyframe is on chip r[0], at base + (r >> 1) * 6144 + col * 2 bytes.
// The port runs on clk (an MCB's user clocks are asynchronous to its own). A 32-entry FIFO absorbs what the MCB does not
// take at once; in_ready falls with 8 places left, so the source may be up to 7 samples late in stopping.
// accepted counts samples whose write command went to the MCB: the caller's test for "all written", plus 4096 clocks for the
// MCB's own queue.
module m2_wport (
    input  wire        clk, rst,
    input  wire [25:0] base,                // byte address of the keyframe, steady while it is written
    input  wire        in_valid,
    output reg         in_ready,
    input  wire [10:0] in_rowh,             // row >> 1
    input  wire [11:0] in_col,
    input  wire [15:0] in_cnt,
    output reg         accepted,            // pulse, one per sample commanded
    output reg         wr_en,
    output reg  [63:0] wr_data,
    output reg  [7:0]  wr_mask,
    input  wire        wr_full,
    output reg         cmd_en,
    output reg  [29:0] cmd_addr,
    input  wire        cmd_full
);
    (* ram_style = "distributed" *) reg [38:0] mem [0:31];
    reg  [4:0]  wp, rp;
    reg  [5:0]  fc;
    reg  [38:0] hd;
    reg         hv;
    reg  [1:0]  ph;                         // 0 wait, 1 data, 2 command, 3 gap: the next write starts 4 clocks after the last, so
    reg         wf, cf;                    // the flag registered one clock ago is current
    always @(posedge clk) begin wf <= wr_full; cf <= cmd_full; end
    wire [10:0] hr = hd[38:28];
    wire [11:0] hc = hd[27:16];
    wire        go   = hv && ph == 2'd0 && !wf && !cf;
    wire        pop  = !hv && fc != 6'd0;
    always @(posedge clk) begin
        if (in_valid) mem[wp] <= {in_rowh, in_col, in_cnt};
        wr_en <= 1'b0; cmd_en <= 1'b0; accepted <= 1'b0;
        if (rst) begin
            wp <= 0; rp <= 0; fc <= 0; hv <= 0; ph <= 0; in_ready <= 0;
        end else begin
            if (in_valid) wp <= wp + 5'd1;
            if (pop) begin hd <= mem[rp]; rp <= rp + 5'd1; hv <= 1; end
            fc <= fc + {5'd0, in_valid} - {5'd0, pop};
            in_ready <= (fc < 6'd24);
            case (ph)
                2'd0: if (go) begin
                    wr_en <= 1; wr_data <= {4{hd[15:0]}}; wr_mask <= ~(8'h03 << {hc[1:0], 1'b0});
                    cmd_addr <= {4'd0, base} + ({19'd0, hr} << 12) + ({19'd0, hr} << 11) + {17'd0, hc[11:2], 3'd0};
                    ph <= 2'd1;
                end
                2'd1: begin cmd_en <= 1; ph <= 2'd2; end
                2'd2: begin accepted <= 1; ph <= 2'd3; end
                default: begin ph <= 2'd0; hv <= 0; end
            endcase
        end
    end
endmodule
