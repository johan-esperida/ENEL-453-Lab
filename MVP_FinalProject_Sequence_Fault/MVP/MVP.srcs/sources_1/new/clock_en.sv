`timescale 1ns / 1ps
//==============================================================================
// Module: clock_en  (clock-enable pulse generator)
//
// Purpose
//   Generates one-cycle synchronous clock-enable pulses from the main clock
//   for slower subsystems without creating secondary clock domains.
//
//   Uses two downcounters to produce a 100 Hz control sample tick
//   and a higher-rate PWM step tick (approximately 2.56 MHz for 255 steps per
//   10 kHz PWM period).
//
// Block diagram
//
//            +-------------+  control_tick (100 Hz)
//   clk ---->| downcounter |----------------------->
//   reset -->|  (CTRL_GEN) |
//   1'b1  -->|             |
//            +-------------+
//
//            +-------------+  pwm_tick (~2.56 MHz)
//   clk ---->| downcounter |------------------------------------>
//   reset -->|  (PWM_GEN)  |
//   1'b1  -->|             |
//            +-------------+
//
// Inputs
//   clk          : system clock (default 100 MHz)
//   reset        : synchronous active-high reset
//
// Outputs
//   control_tick : one-cycle high pulse at CTRL_FREQ (default 100 Hz)
//   pwm_tick     : one-cycle high pulse stepping the PWM counter
//
// Internal signals
//   CTRL_PERIOD     : localparam downcounter reload value for control_tick
//   PWM_TICK_PERIOD : localparam downcounter reload value for pwm_tick
//==============================================================================

module clock_en
    import disk_pkg::*;
#(
    parameter int CLK_FREQ  = CLK_FREQ_HZ,
    parameter int CTRL_FREQ = CONTROL_FREQ_HZ,
    parameter int PWM_FREQ  = PWM_FREQ_HZ
)(
    input  logic clk,
    input  logic reset,
    output logic control_tick,
    output logic pwm_tick
);

    localparam int CTRL_PERIOD     = CLK_FREQ / CTRL_FREQ;
    localparam int PWM_TICK_PERIOD = CLK_FREQ / (PWM_FREQ * COMMAND_MAX);

    // 100 Hz pulse: tells the controller when to take a sample.
    downcounter #(
        .PERIOD(CTRL_PERIOD)
    ) CONTROL_TICK_GEN (
        .clk(clk),
        .reset(reset),
        .enable(1'b1),
        .zero(control_tick)
    );

    // 2.56 MHz pulse: steps the PWM counter (255 steps = one 10 kHz period).
    downcounter #(
        .PERIOD(PWM_TICK_PERIOD)
    ) PWM_TICK_GEN (
        .clk(clk),
        .reset(reset),
        .enable(1'b1),
        .zero(pwm_tick)
    );

endmodule