// fdd_glue with SYSCLK switched at run time (CE_HALF = 0, HALF = 56 at 28.125 MHz, HALF_ALT = 48 at 24.107 MHz,
// half_alt follows the switch): the free running RCLK period is 4 us in both modes, and with flux transitions every
// 4 us * SPEED (a 1010 MFM pattern) the separator locks: each /RAWREAD pulse lands near the centre of an RCLK half
// period (within 1/4 of it), after the first 64 pulses.
`timescale 1ns / 1ps
`default_nettype wire

module tb_fdd_glue;

parameter ALT = 0;                    // 0: 28.125 MHz, HALF; 1: 24.107 MHz, HALF_ALT
parameter real SPEED = 1.0;

real CLK_HALF = ALT ? 20.741 : 17.778;
reg clk = 1'b0;
always #(CLK_HALF) clk = ~clk;

integer errors = 0;
reg rdata_n = 1'b1;
wire rclk, rawread_n, wdata_n;

fdd_glue #(.CE_HALF(0), .HALF(6'd56), .HALF_ALT(6'd48)) dut (
    .clk(clk), .half_alt(ALT != 0), .rdata_n(rdata_n), .rclk(rclk), .rawread_n(rawread_n),
    .wd(1'b0), .early(1'b0), .late(1'b0), .tg43(1'b0), .wdata_n(wdata_n)
);

realtime edge_t = 0, edge_p = 0;
always @(rclk) begin edge_p = edge_t; edge_t = $realtime; end

integer pulses = 0, worst = 0;
real ph, dev;
always @(negedge rawread_n) begin
    pulses = pulses + 1;
    if (pulses > 64) begin
        ph = ($realtime - edge_t) / 2000.0 / SPEED;     // phase in the half period, 0..1 (nominal 0.5)
        dev = ph - 0.5;
        if (dev < 0) dev = -dev;
        if (dev * 100 > worst) worst = dev * 100;
        if (dev > 0.25) errors = errors + 1;
    end
end

initial begin : test
    integer i;
    real per;
    #20000;
    per = edge_t - edge_p;
    $display("tb_fdd_glue: ALT=%0d: free running RCLK half period %.0f ns", ALT, per);
    if (per < 1950 || per > 2050) errors = errors + 1;
    for (i = 0; i < 400; i = i + 1) begin
        #(4000.0 * SPEED - 200); rdata_n = 1'b0; #200; rdata_n = 1'b1;
    end
    $display("tb_fdd_glue: ALT=%0d SPEED=%.2f: %0d pulses, worst phase %0d %% off the centre: %0d errors",
             ALT, SPEED, pulses, worst, errors);
    $finish;
end

endmodule
