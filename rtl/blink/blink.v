// Toolchain smoke test: cycles the front-panel RGB LED once a second off the 25 MHz SYSCLK.
module blink (
    input  wire SYSCLK,
    output wire LED_RED,
    output wire LED_BLUE,
    output wire LED_GREEN
);
    reg [2:0]  led = 3'd0;
    reg [24:0] count = 25'd0;

    assign {LED_GREEN, LED_BLUE, LED_RED} = led;

    always @(posedge SYSCLK) begin
        if (count == 25'd24_999_999) begin
            count <= 25'd0;
            led   <= led + 3'd1;
        end else begin
            count <= count + 25'd1;
        end
    end
endmodule
