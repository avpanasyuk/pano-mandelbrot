// Double framebuffer of 16-bit words: 2 x NPIX words, NPIX a multiple of 1024. Built from 1024-word banks, one
// block RAM each, so it costs exactly 2*NPIX/1024 BRAM18 (xst would round one big array up to a power of 2).
// Write port in the render clock domain, read port in the pixel clock domain: the dual-port RAMs are the crossing.
//
// The banks spread over most of the die, so each group of 16 banks gets its own copy of the address and write
// registers (kept apart from xst's equivalent-register merging) with the bank write enables decoded one-hot, and the read mux is split over three registered
// stages. Read latency 6 (raddr to rdata): group address copy, RAM, RAM output register, 16:1 within the group,
// 4:1 over groups, final select.
module fb #(
    parameter NPIX = 384 * 216
) (
    input  wire        wclk,
    input  wire        we,
    input  wire        wbuf,
    input  wire [16:0] waddr,
    input  wire [15:0] wdata,
    input  wire        rclk,
    input  wire        rbuf,
    input  wire [16:0] raddr,
    output reg  [15:0] rdata
);
    localparam NB1 = NPIX / 1024;               // banks per buffer
    localparam NB  = 2 * NB1;
    localparam NG  = (NB + 15) / 16;            // 16-bank groups, at most 16
    localparam NH  = (NG + 3) / 4;              // 4-group sets for the second select, at most 4

    // ---------------- write side ----------------
    reg        we_r;
    reg [7:0]  wbank;
    reg [9:0]  wlo;
    reg [15:0] wd;
    always @(posedge wclk) begin
        we_r  <= we;
        wbank <= (wbuf ? NB1 : 0) + waddr[16:10];
        wlo   <= waddr[9:0];
        wd    <= wdata;
    end

    // ---------------- read side: the bank index travels alongside, rbank[s] valid s+1 clocks after raddr ----
    reg [7:0] rbank [0:4];
    integer s;
    always @(posedge rclk) begin
        rbank[0] <= (rbuf ? NB1 : 0) + raddr[16:10];
        for (s = 1; s < 5; s = s + 1) rbank[s] <= rbank[s-1];
    end

    wire [15:0] gq [0:NG-1];                    // each group's 16:1 output, 4 clocks after raddr

    genvar gi, bi;
    generate for (gi = 0; gi < NG; gi = gi + 1) begin : g_grp
        (* equivalent_register_removal = "no" *) reg [15:0] gwen;      // one-hot bank write enable
        (* equivalent_register_removal = "no" *) reg [9:0]  gwlo;
        (* equivalent_register_removal = "no" *) reg [15:0] gwd;
        (* equivalent_register_removal = "no" *) reg [9:0]  gra;
        always @(posedge wclk) begin
            gwen <= {15'd0, we_r && (wbank[7:4] == gi)} << wbank[3:0];
            gwlo <= wlo;
            gwd  <= wd;
        end
        always @(posedge rclk) gra <= raddr[9:0];

        wire [15:0] bq [0:15];
        for (bi = 0; bi < 16; bi = bi + 1) begin : g_bank
            if (gi * 16 + bi < NB) begin : g_ram
                reg [15:0] mem [0:1023];
                reg [15:0] q, q2;
                always @(posedge wclk) if (gwen[bi]) mem[gwlo] <= gwd;
                always @(posedge rclk) begin
                    q  <= mem[gra];
                    q2 <= q;                        // the RAM's output register
                end
                assign bq[bi] = q2;
            end else begin : g_none
                assign bq[bi] = 16'd0;
            end
        end

        reg [15:0] gsel;
        always @(posedge rclk) gsel <= bq[rbank[2][3:0]];
        assign gq[gi] = gsel;
    end endgenerate

    reg [15:0] hsel [0:NH-1];
    integer h;
    always @(posedge rclk) begin
        for (h = 0; h < NH; h = h + 1)
            hsel[h] <= (h * 4 + rbank[3][5:4] < NG) ? gq[h * 4 + rbank[3][5:4]] : 16'd0;
        rdata <= hsel[rbank[4][7:6]];
    end
endmodule
