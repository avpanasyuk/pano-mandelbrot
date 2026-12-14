// Pixel clock for 1080p60 from the 25 MHz SYSCLK, plus the four phases the Chrontel pads need.
// DCM_CLKGEN: 25 MHz x 107/18 = 148.61 MHz (CEA-861 asks 148.5; +0.07 %, inside any monitor's lock range).
// SYSCLK is 25 MHz only while the Ethernet PHY is held in reset; with the PHY running it is 125 MHz, and the same
// 148.61 MHz is 125 x 107/90 (CLKFX_DIVIDE 90, CLKIN_PERIOD 8.0).
// A PLL on the DCM's dedicated CLKFX route (VCO 4 x 148.61 = 594 MHz, BANDWIDTH LOW) filters the DCM's output
// jitter and gives 0/90/180/270: data leaves on 0/180, the transmitter's XCLK on 90/270, so its edges sit
// mid-eye.
// MULT, DIV and PERIOD_NS (of the result) select another pixel clock; the PLL needs at least 100 MHz (VCO 400 MHz).
module video_clocks #(parameter MULT = 107, DIV = 18, parameter real PERIOD_NS = 6.729) (
    input  wire sysclk_25,
    output wire clk0,
    output wire clk90,
    output wire clk180,
    output wire clk270,
    output wire clk_raw,       // the pixel frequency, unbuffered, for a clock multiplexer
    output wire locked,
    output wire stopped        // the DCM reports CLKFX stopped; LOCKED alone stays high when the input stops
);
    wire fx, pll_fb, c0, c90, c180, c270;
    wire gen_locked, pll_locked;
    wire [7:0] gen_status;
    reg  [7:0] pll_rst_cnt = 8'hff;

    DCM_CLKGEN #(
        .CLKFX_MULTIPLY (MULT),
        .CLKFX_DIVIDE   (DIV),
        .CLKIN_PERIOD   (40.0),
        .SPREAD_SPECTRUM("NONE"),
        .STARTUP_WAIT   ("FALSE")
    ) u_gen (
        .CLKIN     (sysclk_25),
        .CLKFX     (fx),
        .CLKFX180  (),
        .CLKFXDV   (),
        .LOCKED    (gen_locked),
        .STATUS    (gen_status),
        .FREEZEDCM (1'b0),
        .PROGCLK   (1'b0),
        .PROGDATA  (1'b0),
        .PROGEN    (1'b0),
        .PROGDONE  (),
        .RST       (1'b0)
    );

    // Hold the PLL in reset until its input clock is stable.
    always @(posedge sysclk_25)
        if (!gen_locked)           pll_rst_cnt <= 8'hff;
        else if (pll_rst_cnt != 0) pll_rst_cnt <= pll_rst_cnt - 8'd1;

    PLL_BASE #(
        .BANDWIDTH      ("LOW"),
        .COMPENSATION   ("DCM2PLL"),
        .CLKIN_PERIOD   (PERIOD_NS),
        .DIVCLK_DIVIDE  (1),
        .CLKFBOUT_MULT  (4),
        .CLKOUT0_DIVIDE (4), .CLKOUT0_PHASE (0.0),
        .CLKOUT1_DIVIDE (4), .CLKOUT1_PHASE (90.0),
        .CLKOUT2_DIVIDE (4), .CLKOUT2_PHASE (180.0),
        .CLKOUT3_DIVIDE (4), .CLKOUT3_PHASE (270.0),
        .CLKOUT4_DIVIDE (4), .CLKOUT4_PHASE (0.0)
    ) u_pll (
        .CLKIN    (fx),
        .CLKFBIN  (pll_fb),
        .CLKFBOUT (pll_fb),
        .RST      (pll_rst_cnt != 0),
        .CLKOUT0  (c0),
        .CLKOUT1  (c90),
        .CLKOUT2  (c180),
        .CLKOUT3  (c270),
        .CLKOUT4  (clk_raw),
        .CLKOUT5  (),
        .LOCKED   (pll_locked)
    );

    BUFG u_b0   (.I(c0),   .O(clk0));
    BUFG u_b90  (.I(c90),  .O(clk90));
    BUFG u_b180 (.I(c180), .O(clk180));
    BUFG u_b270 (.I(c270), .O(clk270));

    assign locked  = gen_locked & pll_locked;
    // DCM_CLKGEN STATUS[2] = CLKFX stopped (its STATUS[1] is unused, UG382)
    assign stopped = gen_status[2];
endmodule
