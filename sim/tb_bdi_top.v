// bdi_top (epm570/: the Beta Disk glue, the VG93 model, fdd_glue) at SYSCLK 50 MHz with a Z80 bus at 3.5 MHz and a
// model of a drive: a track of one MFM sector (track 0, side 0, sector 1, 256 bytes) played in a loop at 250 kbit/s
// with the speed SPEED and a jitter of the flux transitions, an index pulse per revolution, STEP / DIRC moving the
// head, TR00.
//   the Restore after /MR (h = 0), then Restore (h = 1, rate 6 ms): the head steps from track 3 to 0, the steps 3 ms apart (VG93_TURBO_STEP);
//   Read Sector: 256 bytes by DRQ (status at #FF, data at #7F), equal to the track, status 0;
//   Write Sector: 256 bytes by DRQ, status 0; the /WDATA pulses decoded back here (sync, FB, data, CRC).
// The model is built with the macros of epm570/vg93_config.vh, but with the microcode ROM of rtl/ (vg93_urom,
// vg93_ucode.vh) instead of the UFM: run_sim.sh. DOS_BOOT = 1: TR-DOS is active from reset, the ports are open.
// Register writes are at least 10 us apart (two F1 periods, the shared input latch: datasheet section 4.2).
// After the test of the Profi core for the Karabas Go (github.com/andykarpov/karabas-go-core-profi,
// src/sim/tb_hrdy_fdc.v).
`timescale 1ns / 1ps
`default_nettype wire

module tb_bdi_top;

parameter real SPEED = 1.0;           // drive speed factor: > 1 the disk turns slower (longer cells)
parameter GAP = 20;                   // T states of the CPU between two accesses

reg clk = 1'b0;
always #10 clk = ~clk;                // SYSCLK 50 MHz
localparam real T = 285.714;          // a T state of the 3.5 MHz CPU

integer errors = 0;

// ---- CPU bus ----
reg reset_n = 1'b0;
reg [15:0] a = 16'hFFFF;
reg [7:0] dw = 8'hFF;
reg dw_oe = 1'b0;
wire [7:0] D = dw_oe ? dw : 8'bz;
reg wr_n = 1'b1, rd_n = 1'b1, iorq_n = 1'b1;

// ---- drive ----
reg RDATA_n = 1'b1, IP_n = 1'b1;
wire TR00_n;
wire STEP, DIRC, WG, HLD, SIDE1, DS0, DS1, WDATA_n;

bdi_top dut (
    .SYSCLK(clk), .RESET_n(reset_n), .A1(a[1]), .A(a[15:5]), .D(D),
    .IORQ_n(iorq_n), .MREQ_n(1'b1), .RD_n(rd_n), .WR_n(wr_n), .M1_n(1'b1),
    .DOS_BOOT(1'b1), .DOS_DIS(1'b0), .DOS_n(),
    .STEP(STEP), .DIRC(DIRC), .WG(WG), .HLD(HLD), .SIDE1(SIDE1), .DS0(DS0), .DS1(DS1),
    .WDATA_n(WDATA_n), .RDATA_n(RDATA_n), .TR00_n(TR00_n), .IP_n(IP_n), .WPRT_n(1'b1)
);

// head position, the times of the steps
integer track = 0, steps = 0;      // the head at track 0: the Restore after /MR ends at once
realtime step_t0 = 0, step_t1 = 0;
assign TR00_n = !(track == 0);
always @(posedge STEP) begin
    track = DIRC ? track + 1 : (track > 0 ? track - 1 : 0);
    steps = steps + 1;
    step_t0 = step_t1;
    step_t1 = $realtime;
end

// ---- the track: MFM channel words ----
function [15:0] crc_byte(input [15:0] crc, input [7:0] b);
    integer i;
    begin
        crc_byte = crc ^ {b, 8'h00};
        for (i = 0; i < 8; i = i + 1)
            crc_byte = crc_byte[15] ? {crc_byte[14:0], 1'b0} ^ 16'h1021 : {crc_byte[14:0], 1'b0};
    end
endfunction

reg [7:0] sector [0:255];
reg [7:0] tbytes [0:1023];
reg       tsync  [0:1023];
reg [15:0] chan  [0:1023];
integer tlen = 0;

task put(input [7:0] b, input s);
    begin tbytes[tlen] = b; tsync[tlen] = s; tlen = tlen + 1; end
endtask

task build_track;
    integer i;
    reg [15:0] crc;
    reg prev;
    reg [7:0] b;
    begin
        for (i = 0; i < 256; i = i + 1) sector[i] = (i * 7 + 8'h35) ^ (i >> 3);
        for (i = 0; i < 40; i = i + 1) put(8'h4E, 0);
        for (i = 0; i < 12; i = i + 1) put(8'h00, 0);
        crc = 16'hFFFF;
        for (i = 0; i < 3; i = i + 1) begin put(8'hA1, 1); crc = crc_byte(crc, 8'hA1); end
        put(8'hFE, 0); crc = crc_byte(crc, 8'hFE);
        put(8'h00, 0); crc = crc_byte(crc, 8'h00);   // C
        put(8'h00, 0); crc = crc_byte(crc, 8'h00);   // H
        put(8'h01, 0); crc = crc_byte(crc, 8'h01);   // R
        put(8'h01, 0); crc = crc_byte(crc, 8'h01);   // N: 256
        put(crc[15:8], 0); put(crc[7:0], 0);
        for (i = 0; i < 22; i = i + 1) put(8'h4E, 0);
        for (i = 0; i < 12; i = i + 1) put(8'h00, 0);
        crc = 16'hFFFF;
        for (i = 0; i < 3; i = i + 1) begin put(8'hA1, 1); crc = crc_byte(crc, 8'hA1); end
        put(8'hFB, 0); crc = crc_byte(crc, 8'hFB);
        for (i = 0; i < 256; i = i + 1) begin put(sector[i], 0); crc = crc_byte(crc, sector[i]); end
        put(crc[15:8], 0); put(crc[7:0], 0);
        for (i = 0; i < 60; i = i + 1) put(8'h4E, 0);
        // MFM: a clock bit between two data zeros; the sync A1 with the missing clock: 4489
        prev = 1'b0;
        for (i = 0; i < tlen; i = i + 1) begin
            b = tbytes[i];
            if (tsync[i])
                chan[i] = 16'h4489;
            else
                chan[i] = {!prev && !b[7], b[7], !b[7] && !b[6], b[6], !b[6] && !b[5], b[5], !b[5] && !b[4], b[4],
                           !b[4] && !b[3], b[3], !b[3] && !b[2], b[2], !b[2] && !b[1], b[1], !b[1] && !b[0], b[0]};
            prev = b[0];
        end
    end
endtask

// the disk turns: flux transitions (200 ns pulses, jitter 0..120 ns), index pulse 1 ms per revolution
real CELL = 2000.0 * SPEED;
integer seed = 1;
initial begin : disk
    integer i, k, j;
    #1;
    build_track;
    forever begin
        IP_n = 1'b0;
        fork begin #1000000; IP_n = 1'b1; end join_none
        for (i = 0; i < tlen; i = i + 1)
            for (k = 15; k >= 0; k = k - 1)
                if (chan[i][k]) begin
                    j = {$random(seed)} % 121;
                    #(j); RDATA_n = 1'b0; #200; RDATA_n = 1'b1; #(CELL - 200 - j);
                end else
                    #(CELL);
    end
end

// ---- the written stream decoded back: cells of 2 us, sync 4489 x 3, FB, 256 bytes, CRC ----
reg [7:0] wbuf [0:255];
reg [7:0] wgot [0:257];
integer wcount = 0, wstate = 0, wbits = 0;
reg [47:0] wsr = 48'd0;
realtime wprev = 0;
reg wfirst = 1'b1;
function [7:0] mfm_data(input [15:0] w);
    mfm_data = {w[14], w[12], w[10], w[8], w[6], w[4], w[2], w[0]};
endfunction
always @(negedge WG) wfirst = 1'b1;
always @(negedge WDATA_n) if (WG) begin : wdec
    integer n, i;
    if (wfirst) begin
        wfirst = 1'b0; wstate = 0;
        n = 1;
    end else
        n = ($realtime - wprev) / 2000.0;   // number of cells since the last transition (real -> integer rounds)
    wprev = $realtime;
    for (i = 0; i < n; i = i + 1) begin
        wsr = {wsr[46:0], i == n - 1};
        if (wstate == 0) begin
            if (wsr == {16'h4489, 16'h4489, 16'h4489}) begin wstate = 1; wbits = 0; end
        end else begin
            wbits = wbits + 1;
            if (wbits == 16) begin
                wbits = 0;
                if (wstate == 1) begin
                    if (mfm_data(wsr[15:0]) != 8'hFB) begin
                        $display("tb_bdi_top: written mark %h, expected FB", mfm_data(wsr[15:0]));
                        errors = errors + 1;
                    end
                    wstate = 2; wcount = 0;
                end else if (wstate == 2 && wcount < 258) begin
                    wgot[wcount] = mfm_data(wsr[15:0]);
                    wcount = wcount + 1;
                end
            end
        end
    end
end

// ---- Z80 I/O cycles at 3.5 MHz (IN / OUT: the address in T1, IORQ with RD / WR from T2 to T3, sample in T3) ----
// ports: ff = 0: a VG93 register r (#1F / #3F / #5F / #7F), ff = 1: #FF
task io_wr(input ff, input [1:0] r, input [7:0] v);
    begin
        a = {8'h00, ff, r, 5'b11111}; dw = v; dw_oe = 1'b1;
        #(T * 1.5);
        iorq_n = 1'b0; wr_n = 1'b0;
        #(T * 2.5);
        iorq_n = 1'b1; wr_n = 1'b1;
        #(T * 0.5);
        dw_oe = 1'b0;
        #(T * GAP);
    end
endtask

task io_rd(input ff, input [1:0] r, output [7:0] v);
    begin
        a = {8'h00, ff, r, 5'b11111};
        #(T * 1.5);
        iorq_n = 1'b0; rd_n = 1'b0;
        #(T * 2.5);
        v = D;
        iorq_n = 1'b1; rd_n = 1'b1;
        #(T * 0.5);
        #(T * GAP);
    end
endtask

reg [7:0] st;
task wait_intrq(input integer ms);
    realtime t;
    begin
        t = $realtime;
        st = 8'h00;
        while (!st[7] && $realtime - t < ms * 1000000.0) io_rd(1, 0, st);
        if (!st[7]) begin $display("tb_bdi_top: no INTRQ in %0d ms", ms); errors = errors + 1; end
    end
endtask

// ---- the test ----
initial begin : test
    integer i, n;
    reg [7:0] v;
    reg [15:0] crc;
    realtime t;
    #1000;
    reset_n = 1'b1;
    #1000;
    io_wr(1, 0, 8'h00);                  // #FF: /MR low
    #2000;
    io_wr(1, 0, 8'h3C);                  // #FF: drive A, /MR high, HLT, side 0
    // the end of /MR starts a Restore of its own (h = 0, as the chip): a command written meanwhile is not started
    t = $realtime;
    v = 8'h01;
    while (v[0] && $realtime - t < 100.0e6) io_rd(0, 0, v);   // BUSY
    $display("tb_bdi_top: restore after /MR: %0d steps, %.2f ms, track %0d, status %h", steps,
             ($realtime - t) / 1.0e6, track, v);
    if (track != 0 || v[0]) errors = errors + 1;
    track = 3; steps = 0;                // the head moved away by hand
    #1000000;

    // Restore, h = 1, rate 6 ms (3 ms with VG93_TURBO_STEP)
    io_wr(0, 0, 8'h08);
    wait_intrq(100);
    io_rd(0, 0, v);
    $display("tb_bdi_top: restore: %0d steps, step period %.2f ms, track %0d, status %h", steps,
             (step_t1 - step_t0) / 1000000.0, track, v);
    if (steps != 3 || track != 0) errors = errors + 1;
    if ((step_t1 - step_t0) < 2.9e6 || (step_t1 - step_t0) > 3.1e6) errors = errors + 1;
    if (v[0] || !v[2]) errors = errors + 1;   // busy, TR00

    // Read Sector 1
    io_wr(0, 2, 8'h01);
    #10000;                              // two F1 periods before the next register write
    io_wr(0, 0, 8'h80);
    n = 0; st = 8'h00;
    t = $realtime;
    while (!st[7] && $realtime - t < 200.0e6) begin
        io_rd(1, 0, st);
        if (st[6]) begin
            io_rd(0, 3, v);
            if (n < 256 && v !== sector[n]) begin
                if (errors < 10) $display("tb_bdi_top: read byte %0d = %h, expected %h", n, v, sector[n]);
                errors = errors + 1;
            end
            n = n + 1;
        end
    end
    io_rd(0, 0, v);
    $display("tb_bdi_top: read sector: %0d bytes, status %h", n, v);
    if (n != 256 || v != 8'h00) errors = errors + 1;

    // Write Sector 1
    for (i = 0; i < 256; i = i + 1) wbuf[i] = 8'hFF - i * 3;
    io_wr(0, 2, 8'h01);
    #10000;
    io_wr(0, 0, 8'hA0);
    n = 0; st = 8'h00;
    t = $realtime;
    while (!st[7] && $realtime - t < 200.0e6) begin
        io_rd(1, 0, st);
        if (st[6]) begin
            io_wr(0, 3, n < 256 ? wbuf[n] : 8'h00);
            n = n + 1;
        end
    end
    io_rd(0, 0, v);
    #50000;
    crc = 16'hFFFF;
    crc = crc_byte(crc, 8'hA1); crc = crc_byte(crc, 8'hA1); crc = crc_byte(crc, 8'hA1); crc = crc_byte(crc, 8'hFB);
    for (i = 0; i < 256; i = i + 1) crc = crc_byte(crc, wbuf[i]);
    $display("tb_bdi_top: write sector: %0d bytes, status %h, %0d bytes decoded from /WDATA", n, v, wcount);
    if (n != 256 || v != 8'h00 || wcount != 258) errors = errors + 1;
    for (i = 0; i < 256; i = i + 1)
        if (wgot[i] !== wbuf[i]) begin
            if (errors < 10) $display("tb_bdi_top: written byte %0d = %h, expected %h", i, wgot[i], wbuf[i]);
            errors = errors + 1;
        end
    if ({wgot[256], wgot[257]} !== crc) begin
        $display("tb_bdi_top: written CRC %h%h, expected %h", wgot[256], wgot[257], crc);
        errors = errors + 1;
    end

    $display("tb_bdi_top: SPEED=%.2f: %0d errors", SPEED, errors);
    $finish;
end

endmodule
