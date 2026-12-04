`timescale 1ns/1ps
// m2_keyfill into a byte-masked memory model of two write ports: every sample written once, right place and value, before done.
module tb_m2_keyfill;
    localparam NX = 32, NY = 10;
    reg clk = 0; always #3.367 clk = ~clk;
    reg rst = 1, start = 0; wire done; wire [1:0] we, ce; wire [63:0] wd; wire [7:0] wm; wire [29:0] ca;
    reg [1:0] wf = 0, cf = 0;
    m2_keyfill #(.NX(NX), .NY(NY), .X0(-35'sd3221225472), .Y0(-35'sd1073741824), .D(35'sd134217728), .MAXIT(16'd64))
        dut (.clk(clk), .rst(rst), .start(start), .done(done), .wr_en(we), .wr_data(wd), .wr_mask(wm), .wr_full(wf),
             .cmd_en(ce), .cmd_addr(ca), .cmd_full(cf));
    reg [15:0] want [0:NX*NY-1]; reg [15:0] mem [0:NX*NY-1]; integer cnt [0:NX*NY-1];
    reg [63:0] pd [0:1]; reg [7:0] pm [0:1]; reg [1:0] have = 0;
    integer i, g, j, row, col, errs = 0, cmds = 0, t;
    always @(posedge clk) begin
        for (g = 0; g < 2; g = g + 1) begin
            if (ce[g]) begin
                cmds = cmds + 1;
                if (!have[g]) begin errs = errs + 1; $display("MISMATCH command without its word"); end
                have[g] = 0;
                row = (ca / 6144) * 2 + g; col = (ca % 6144) / 2;
                if (ca[2:0] != 0 || col >= NX || row >= NY) begin errs = errs + 1; $display("MISMATCH address %h chip %0d", ca, g); end
                else for (j = 0; j < 4; j = j + 1) if (pm[g][2*j +: 2] == 0) begin
                    mem[row * NX + col + j] = pd[g][16*j +: 16]; cnt[row * NX + col + j] = cnt[row * NX + col + j] + 1;
                end else if (pm[g][2*j +: 2] != 3) begin errs = errs + 1; $display("MISMATCH mask %b", pm[g]); end
            end
            if (we[g]) begin
                pd[g] = wd; pm[g] = wm; have[g] = 1;
            end
        end
        wf <= {2{$random & 1}} & {($random & 3) == 0, ($random & 3) == 0};
        cf <= {($random & 3) == 0, ($random & 3) == 0};
    end
    initial begin
        $readmemh("key.txt", want);
        for (i = 0; i < NX * NY; i = i + 1) cnt[i] = 0;
        repeat (5) @(negedge clk); rst = 0; repeat (50) @(negedge clk);
        if (cmds != 0) begin errs = errs + 1; $display("MISMATCH wrote before start"); end
        start = 1; t = 0;
        while (!done && t < 100000) begin @(negedge clk); t = t + 1; end
        for (i = 0; i < NX * NY; i = i + 1)
            if (cnt[i] != 1 || mem[i] !== want[i]) begin errs = errs + 1; if (errs < 8) $display("MISMATCH sample %0d: %h x%0d want %h", i, mem[i], cnt[i], want[i]); end
        if (errs == 0 && done) $display("PASS keyfill %0d samples %0d clocks", cmds, t); else $display("FAIL keyfill errs %0d done %b", errs, done);
        $finish;
    end
endmodule
