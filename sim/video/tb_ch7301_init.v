`timescale 1ns/1ps
// ch7301_init against an I2C slave model. Default: the first pass is NACKed throughout and the second ACKed; the
// bytes of the final pass are checked. +never: nothing is ever ACKed; all 8 passes must run and end with done and nack.
// Both check the standard-mode bus timing (UM10204 Table 10).
module tb_ch7301_init;
    reg clk = 0, rst = 1;
    always #20 clk = ~clk;                       // 25 MHz

    wire scl_oe, sda_oe, done, nack;
    reg  slave_ack = 0;
    wire scl = ~scl_oe;
    wire sda = ~(sda_oe | slave_ack);

    ch7301_init dut (.clk(clk), .rst(rst), .scl_oe(scl_oe), .sda_oe(sda_oe), .sda_in(sda), .done(done), .nack(nack));

    // ---- bus timing ----
    realtime t_scl_rise = 0, t_scl_fall = 0, t_sda_fall = 0, t_sda_rise = 0;
    realtime min_hd_sta = 1e9, min_su_sto = 1e9, min_low = 1e9, min_high = 1e9, min_buf = 1e9, min_su_sta = 1e9;
    realtime t_stop = 0;
    reg started = 0;
    always @(negedge sda) if (scl) begin                // START
        if (t_stop > 0 && $realtime - t_stop < min_buf) min_buf = $realtime - t_stop;
        if (started && $realtime - t_scl_rise < min_su_sta) min_su_sta = $realtime - t_scl_rise;
        t_sda_fall = $realtime; started = 1;
    end
    always @(posedge sda) if (scl && started) begin     // STOP
        if ($realtime - t_scl_rise < min_su_sto) min_su_sto = $realtime - t_scl_rise;
        t_stop = $realtime;
    end
    always @(negedge scl) begin
        if (started && t_sda_fall > t_scl_rise && $realtime - t_sda_fall < min_hd_sta) min_hd_sta = $realtime - t_sda_fall;
        if (t_scl_rise > 0 && $realtime - t_scl_rise < min_high) min_high = $realtime - t_scl_rise;
        t_scl_fall = $realtime;
    end
    always @(posedge scl) begin
        if (t_scl_fall > 0 && $realtime - t_scl_fall < min_low) min_low = $realtime - t_scl_fall;
        t_scl_rise = $realtime;
    end

    // ---- slave: shift bytes on SCL rise, drive ACK through the ninth clock ----
    integer bitc = 0, nbyte = 0, pass = 0, ntx = 0, errs = 0;
    reg [7:0] sh;
    reg [7:0] txb [0:2];
    reg [7:0] got [0:63];
    always @(negedge sda) if (scl) begin bitc = 0; nbyte = 0; end
    always @(posedge sda) if (scl) begin               // STOP ends a 3-byte write
        if (nbyte == 3 && pass == 1 && !never) begin
            got[ntx*3] = txb[0]; got[ntx*3+1] = txb[1]; got[ntx*3+2] = txb[2]; ntx = ntx + 1;
        end
    end
    always @(posedge scl) begin                        // rising edges count the bits; the ninth is the ACK
        if (bitc < 8) sh = {sh[6:0], sda};
        bitc = bitc + 1;
    end
    always @(negedge scl) begin
        if (bitc == 8) begin
            if (nbyte < 3) txb[nbyte] = sh;
            slave_ack <= (pass == 1) && !never;
        end else if (bitc == 9) begin
            slave_ack <= 0;
            nbyte = nbyte + 1;
            bitc = 0;
        end
    end

    // expected writes, chip 0x75 then 0x76
    reg [15:0] regs [0:8];
    integer i, c;
    reg never;
    initial begin #500_000_000; $display("FAIL: watchdog, done never asserted (tries %0d)", dut.tries); $finish; end
    initial begin
        never = $test$plusargs("never");
        regs[0] = 16'h1c00; regs[1] = 16'h1d40; regs[2] = 16'h1f80; regs[3] = 16'h2109; regs[4] = 16'h3306;
        regs[5] = 16'h3426; regs[6] = 16'h36a0; regs[7] = 16'h4818; regs[8] = 16'h49c0;
        #1000 rst = 0;
        wait (dut.tries == 1); pass = 1;
        wait (done);
        #1000;
        if (never) begin
            if (!nack || dut.tries != 7) begin $display("ERROR: gave up with nack %0d tries %0d, want 1 and 7", nack, dut.tries); errs = errs + 1; end
        end else begin
        if (nack) begin $display("ERROR: nack set after an ACKed pass"); errs = errs + 1; end
        if (ntx != 18) begin $display("ERROR: %0d transactions in the final pass, want 18", ntx); errs = errs + 1; end
        for (c = 0; c < 2; c = c + 1)
            for (i = 0; i < 9; i = i + 1)
                if ({got[(c*9+i)*3], got[(c*9+i)*3+1], got[(c*9+i)*3+2]} !== {(c ? 8'hec : 8'hea), regs[i]}) begin
                    $display("ERROR tx %0d: %h %h %h", c*9+i, got[(c*9+i)*3], got[(c*9+i)*3+1], got[(c*9+i)*3+2]);
                    errs = errs + 1;
                end
        end
        $display("tBUF %0.2f us (min 4.7), tSU;STA %0.2f us (min 4.7)", min_buf/1000, min_su_sta/1000);
        if (min_buf < 4700 || min_su_sta < 4700) errs = errs + 1;
        $display("tHD;STA %0.2f us (min 4.0), tSU;STO %0.2f us (min 4.0), tLOW %0.2f us (min 4.7), tHIGH %0.2f us (min 4.0)",
                 min_hd_sta/1000, min_su_sto/1000, min_low/1000, min_high/1000);
        if (min_hd_sta < 4000 || min_su_sto < 4000 || min_low < 4700 || min_high < 4000) errs = errs + 1;
        $display("%s: %0d errors, tries %0d, done at %0.1f ms", errs ? "FAIL" : "PASS", errs, dut.tries, $realtime/1e6);
        $finish;
    end
endmodule
