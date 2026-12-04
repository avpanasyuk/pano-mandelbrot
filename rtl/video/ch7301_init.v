// Writes the CH7301 register set into both Chrontel chips (I2C 0x75 and 0x76) after power-up, then idles.
// The chips power up powered-down, so DVI shows nothing without this. Register values are Verbeure's
// (spinal/sw/dvi.c, proven on the G2) for pixel clocks above 65 MHz.
// I2C at ~100 kHz from a 25 MHz clock, open drain: *_oe = 1 pulls the line low.
// A pass with any NACK is repeated after the power-up wait, up to 8 passes in all.
module ch7301_init (
    input  wire clk,           // 25 MHz
    input  wire rst,
    output reg  scl_oe,
    output reg  sda_oe,
    input  wire sda_in,
    output reg  done,
    output reg  nack           // the last attempt had a byte not acknowledged (set with done)
);
    localparam QTR = 7'd62;    // 25 MHz / (4 * 62) = 100.8 kHz
    localparam NREG = 9;

    function [15:0] regval;    // {register, value}
        input [3:0] i;
        case (i)
            4'd0: regval = 16'h1c_00;   // 1x clocking, DDR data
            4'd1: regval = 16'h1d_40;   // internal clock delay
            4'd2: regval = 16'h1f_80;   // input data format
            4'd3: regval = 16'h21_09;   // DAC/VGA path enable
            4'd4: regval = 16'h33_06;   // PLL charge pump, >65 MHz (datasheet table 10)
            4'd5: regval = 16'h34_26;
            4'd6: regval = 16'h36_a0;
            4'd7: regval = 16'h48_18;   // no test image
            4'd8: regval = 16'h49_c0;   // DVI on
            default: regval = 16'h00_00;
        endcase
    endfunction

    // Sequencer state
    localparam S_WAIT = 3'd0, S_START = 3'd1, S_BIT = 3'd2, S_ACK = 3'd3, S_STOP = 3'd4, S_GAP = 3'd5, S_DONE = 3'd6;
    reg [2:0]  state;
    reg [6:0]  qcnt;           // clocks within a quarter
    reg [1:0]  q;              // quarter of the current bit
    reg [2:0]  bitn;           // 7..0
    reg [1:0]  byten;          // 0: address, 1: register, 2: value
    reg        chip;           // 0: 0x75, 1: 0x76
    reg [3:0]  regi;
    reg [1:0]  sda_s;          // sda_in synchroniser
    always @(posedge clk) sda_s <= {sda_s[0], sda_in};
    reg [19:0] wait_cnt;       // power-up wait, ~42 ms
    reg        nack_cur;       // a NACK in the current pass
    reg [2:0]  tries;

    wire [15:0] rv = regval(regi);
    wire [7:0]  cur_byte = (byten == 2'd0) ? {(chip ? 7'h76 : 7'h75), 1'b0} :
                           (byten == 2'd1) ? rv[15:8] : rv[7:0];
    wire tick = (qcnt == QTR - 1);

    always @(posedge clk) begin
        if (rst) begin
            state <= S_WAIT; qcnt <= 0; q <= 0; bitn <= 3'd7; byten <= 0; chip <= 0; regi <= 0;
            wait_cnt <= 20'hfffff; scl_oe <= 0; sda_oe <= 0; done <= 0; nack <= 0; nack_cur <= 0; tries <= 0;
        end else begin
            qcnt <= tick ? 7'd0 : qcnt + 7'd1;
            case (state)
            S_WAIT: begin
                scl_oe <= 0; sda_oe <= 0;
                if (wait_cnt != 0) wait_cnt <= wait_cnt - 20'd1;
                else if (tick) begin state <= S_START; q <= 0; end
            end
            S_START: if (tick) begin   // SDA falls while SCL is high; SCL falls two quarters later (tHD;STA >= 4 us)
                case (q)
                    2'd0: begin scl_oe <= 0; sda_oe <= 0; end
                    2'd1: sda_oe <= 1;
                    2'd2: ;
                    2'd3: begin scl_oe <= 1; state <= S_BIT; bitn <= 3'd7; end
                endcase
                q <= q + 2'd1;
            end
            S_BIT: if (tick) begin     // data changes with SCL low, held through SCL high
                case (q)
                    2'd0: sda_oe <= ~cur_byte[bitn];
                    2'd1: scl_oe <= 0;
                    2'd2: ;
                    2'd3: begin
                        scl_oe <= 1;
                        if (bitn == 0) state <= S_ACK; else bitn <= bitn - 3'd1;
                    end
                endcase
                q <= q + 2'd1;
            end
            S_ACK: if (tick) begin     // release SDA; the slave pulls it low to acknowledge
                case (q)
                    2'd0: sda_oe <= 0;
                    2'd1: scl_oe <= 0;
                    2'd2: if (sda_s[1]) nack_cur <= 1;
                    2'd3: begin
                        scl_oe <= 1;
                        if (byten == 2'd2) begin state <= S_STOP; byten <= 0; end
                        else begin state <= S_BIT; byten <= byten + 2'd1; bitn <= 3'd7; end
                    end
                endcase
                q <= q + 2'd1;
            end
            S_STOP: if (tick) begin    // SDA rises two quarters after SCL (tSU;STO >= 4 us)
                case (q)
                    2'd0: sda_oe <= 1;
                    2'd1: scl_oe <= 0;
                    2'd2: ;
                    2'd3: begin sda_oe <= 0; state <= S_GAP; end
                endcase
                q <= q + 2'd1;
            end
            S_GAP: if (tick) begin
                q <= 0;
                if (regi == NREG - 1) begin
                    regi <= 0;
                    if (!chip) begin
                        chip <= 1; state <= S_START;
                    end else if (nack_cur && tries != 3'd7) begin
                        chip <= 0; tries <= tries + 3'd1; nack_cur <= 0; wait_cnt <= 20'hfffff; state <= S_WAIT;
                    end else begin
                        nack <= nack_cur; state <= S_DONE;
                    end
                end else begin
                    regi <= regi + 4'd1; state <= S_START;
                end
            end
            S_DONE: begin scl_oe <= 0; sda_oe <= 0; done <= 1; end
            default: state <= S_DONE;
            endcase
        end
    end
endmodule
