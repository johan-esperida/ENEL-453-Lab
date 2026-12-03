`timescale 1ns / 1ps
//==============================================================================
// Module: display  (angle / raw-count 7-segment display subsystem)
//
// Purpose
//   Converts signed disk position counts into either shaft angle in degrees
//   (0 to 359) or raw revolution count bits (0 to 2047) based on sychronized mode select,
//   converts the selected value to decimal, and drives the seven-segment display,
//   turning off the 4th digit of seven-segment display for the angle.
//
// Block diagram
//
//   position ---+-->+---------------------+  degrees   +----------+
//               |   | position_to_degrees |------------>|          |
//               |   +---------------------+             |          |  disp_value
//               |                                       | selector |------------+
//               +-->{5'b0, position[10:0]}------------->|          |            |
//   sync_mode ----------------------------------------->|          |            |
//                                                       +----------+            |
//                                                                               v
//   clk, reset ---------------------------------------->+------------+  disp_value_bcd
//                                                       | bin_to_bcd |--------+
//                                                       +------------+        |
//                                                                             v
//   clk, reset ---------------------------------------->+-----------------------------------+
//   sync_mode ----------------------------------------->| seven_segment_display_subsystem |--> CA..CG, DP, AN1..AN4
//                                                       +-----------------------------------+
//
// Inputs
//   clk       : system clock
//   reset     : synchronous active-high reset
//   sync_mode : display mode select (selects between raw count and angle)
//   position  : measured disk position in signed encoder counts (16-bit)
//
// Outputs
//   CA..CG, DP : 7-segment cathode segment outputs (active low)
//   AN1..AN4   : 7-segment digit anode enable outputs (active low)
//
// Internal signals
//   degrees        : shaft angle within one revolution (0 to 359)
//   disp_value     : 16-bit binary value selected for BCD conversion
//   disp_value_bcd : four BCD digits driving the 7-segment display controller
//==============================================================================

module display
    import disk_pkg::*;
#(
    parameter int DEGREES_WIDTH = disk_pkg::DEGREES_WIDTH
)(
    input  logic               clk,
    input  logic               reset,
    input  logic               sync_mode,
    input  logic signed [15:0] position,

    output logic               CA, CB, CC, CD, CE, CF, CG,
    output logic               DP,
    output logic               AN1, AN2, AN3, AN4
);

    logic [DEGREES_WIDTH-1:0] degrees;
    logic [15:0]              disp_value;
    logic [15:0]              disp_value_bcd;

    position_to_degrees POSITION_TO_DEGREES (
        .position(position),
        .degrees(degrees)
    );

    selector #(
        .DEGREES_WIDTH(DEGREES_WIDTH)
    ) SELECTOR (
        .mode(sync_mode),
        .raw_value({5'b0, position[10:0]}),
        .angle({{(16-DEGREES_WIDTH){1'b0}}, degrees}),
        .value(disp_value)
    );

    bin_to_bcd BIN_TO_BCD (
        .clk(clk),
        .reset(reset),
        .bin_in(disp_value),
        .bcd_out(disp_value_bcd)
    );

    seven_segment_display_subsystem SEVEN_SEGMENT_DISPLAY (
        .clk(clk),
        .reset(reset),
        .digit1(disp_value_bcd[3:0]),
        .digit2(disp_value_bcd[7:4]),
        .digit3(disp_value_bcd[11:8]),
        .digit4(disp_value_bcd[15:12]),
        .decimal_point(4'b0000),
        .digit_blank({~sync_mode, 3'b000}),
        .CA(CA),
        .CB(CB),
        .CC(CC),
        .CD(CD),
        .CE(CE),
        .CF(CF),
        .CG(CG),
        .DP(DP),
        .AN1(AN1),
        .AN2(AN2),
        .AN3(AN3),
        .AN4(AN4)
    );

endmodule