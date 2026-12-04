`timescale 1ns/1ps
// m2_resample end to end against sim/m2/gen_resample.py: rows from a memory with random latency and gaps, lines asked for
// every 1200 clocks (a short wide line is slower than the rows), then one line too early must raise underrun.
module tb_m2_resample;
    localparam LINES = 24, PIX = 192;
    reg clk = 0; always #3.367 clk = ~clk;
    reg rst = 1, frame_start = 0, line_start = 0, in_valid = 0; reg [143:0] in_smp = 0;
    reg [38:0] e0x, e0y; reg [25:0] s; reg [9:0] width, ng; reg [12:0] n, rows; reg [14:0] rec0, rec1;
    wire req_valid, out_valid, underrun, bad, outside; wire [12:0] req_row; wire [35:0] out_lin; reg req_ready = 0;
    m2_resample #(.LINES(LINES), .PIX(PIX)) dut (.clk(clk), .rst(rst), .frame_start(frame_start), .e0x(e0x), .e0y(e0y), .s(s), .width(width),
        .n(n), .rows(rows), .ng(ng), .rec0(rec0), .rec1(rec1), .req_valid(req_valid), .req_row(req_row), .req_ready(req_ready),
        .in_valid(in_valid), .in_smp(in_smp), .line_start(line_start), .out_valid(out_valid), .out_lin(out_lin), .underrun(underrun), .bad(bad), .outside(outside));
    reg [143:0] mem [0:65535];
    reg [35:0]  gold [0:LINES*PIX-1];
    integer f, r, i, k, l, want, errs = 0, got = 0, inline = 0, reqs = 0;
    always @(negedge clk) if (out_valid) begin
        if (got >= LINES*PIX || out_lin !== gold[got]) begin
            errs = errs + 1;
            if (errs < 8) $display("MISMATCH frame %0d line %0d px %0d: %h want %h", i, got / PIX, got % PIX, out_lin, gold[got]);
        end
        got = got + 1; inline = inline + 1;
    end
    // row source
    integer b; reg [12:0] rr;
    always begin
        @(negedge clk);
        if (req_valid && !rst) begin
            while ($random & 3) @(negedge clk);
            req_ready = 1; rr = req_row; reqs = reqs + 1; @(negedge clk); req_ready = 0;
            while ($random & 15) @(negedge clk);
            for (b = 0; b < ng; b = b + 1) begin
                while (($random & 7) == 0) begin in_valid = 0; @(negedge clk); end
                in_valid = 1; in_smp = mem[rr * ng + b]; @(negedge clk);
            end
            in_valid = 0;
        end
    end
    initial begin
        f = $fopen("rs.txt", "r"); r = $fscanf(f, "%d", want);
        repeat (4) @(negedge clk); rst = 0;
        for (i = 0; i < want; i = i + 1) begin
            r = $fscanf(f, "%h %h %h %h %h %h %h %h %h", e0x, e0y, s, width, n, rows, ng, rec0, rec1);
            for (k = 0; k < rows * ng; k = k + 1) r = $fscanf(f, "%h", mem[k]);
            for (k = 0; k < LINES * PIX; k = k + 1) r = $fscanf(f, "%h", gold[k]);
            got = 0;
            @(negedge clk) frame_start = 1; @(negedge clk) frame_start = 0;
            if (i == 2) begin                   // abandon this frame in mid-row and start it again
                repeat (777) @(negedge clk);
                frame_start = 1; @(negedge clk); frame_start = 0;
            end
            repeat (2500) @(negedge clk);
            for (l = 0; l < LINES; l = l + 1) begin
                inline = 0;
                line_start = 1; @(negedge clk); line_start = 0;
                repeat (1199) @(negedge clk);
                if (inline != PIX) begin errs = errs + 1; $display("MISMATCH frame %0d line %0d has %0d pixels", i, l, inline); end
            end
            if (underrun || bad || outside) begin errs = errs + 1; $display("MISMATCH frame %0d underrun %b bad %b", i, underrun, bad); end
        end
        // restart in the middle of a readout: no pixel may leave after the restart
        @(negedge clk) frame_start = 1; @(negedge clk) frame_start = 0;
        repeat (2500) @(negedge clk);
        got = 0; line_start = 1; @(negedge clk) line_start = 0;
        repeat (100) @(negedge clk);
        if (got == 0) begin errs = errs + 1; $display("MISMATCH no pixels before the restart"); end
        frame_start = 1; @(negedge clk) frame_start = 0;
        while (dut.fs !== 1) @(negedge clk);
        @(negedge clk) ; k = got; repeat (60) @(negedge clk);
        if (got != k) begin errs = errs + 1; $display("MISMATCH %0d pixels after the restart", got - k); end
        // frame start, then a line asked for at once
        @(negedge clk) frame_start = 1; @(negedge clk) begin frame_start = 0; line_start = 1; end
        @(negedge clk) line_start = 0; @(negedge clk);
        if (!underrun) begin errs = errs + 1; $display("MISMATCH underrun not raised"); end
        if (errs == 0 && want > 0 && reqs > want*LINES) $display("PASS resample %0d frames, %0d row requests", want, reqs);
        else $display("FAIL resample errs %0d got %0d reqs %0d", errs, got, reqs);
        $finish;
    end
endmodule
