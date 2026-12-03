`timescale 1ns / 1ps
//==============================================================================
// Module: controls  (closed-loop position control & motor drive)
//
// Purpose
//   Implements the closed-loop disk position control path: decodes quadrature
//   encoder pulses into signed position counts, updates the target setpoint
//   from debounced step inputs, runs a proportional (P) controller at
//   control_tick, and drives L298N direction and PWM signals when armed.
//
// Block diagram
//
//   encoder_a, b --->+--------------+  position  +---------------+
//                    | quad_decoder |----------->|               |
//                    +--------------+            |               |
//                                                |               |  command
//   step_up, down -->+------------------+ setpoint | p_controller  |----------+
//                    | setpoint_control |--------->|               |          |
//                    +------------------+          +---------------+          |
//   control_tick --------------------------------^       ^                   |
//   kp --------------------------------------------------+                  |
//                                                                           v
//   arm ---------------------------------------->+-------------+---> motor_en
//   pwm_tick ----------------------------------->| motor_drive |---> motor_in1
//                                                +-------------+---> motor_in2
//
// Inputs
//   clk          : system clock
//   reset        : synchronous active-high reset
//   encoder_a    : synchronized quadrature encoder channel A
//   encoder_b    : synchronized quadrature encoder channel B
//   step_up      : debounced step-up button input (+90 deg / +512 counts)
//   step_down    : debounced step-down button input (-90 deg / -512 counts)
//   control_tick : one-cycle clock-enable pulse for P-controller sampling
//   pwm_tick     : one-cycle clock-enable pulse stepping PWM duty logic
//   arm          : synchronized motor enable signal (1 = enabled)
//   kp           : proportional gain value
//
// Outputs
//   position     : measured disk position in signed encoder counts
//   setpoint     : desired disk position in signed encoder counts
//   command      : signed motor effort command (-COMMAND_MAX to +COMMAND_MAX)
//   motor_en     : PWM enable output to L298N driver
//   motor_in1    : motor direction output IN1 to L298N driver
//   motor_in2    : motor direction output IN2 to L298N driver
//
// Internal signals
//   None (sub-module outputs connect directly to module ports; p_controller
//         error output is left unconnected)
//==============================================================================

module controls
    import disk_pkg::*;
#(
    parameter int POSITION_WIDTH = disk_pkg::POSITION_WIDTH,
    parameter int KP_WIDTH       = disk_pkg::KP_WIDTH,
    parameter int COMMAND_WIDTH  = disk_pkg::COMMAND_WIDTH,
    parameter int COMMAND_MAX    = disk_pkg::COMMAND_MAX
)(
    input  logic                        clk,
    input  logic                        reset,
    input  logic                        encoder_a,
    input  logic                        encoder_b,
    input  logic                        step_up,
    input  logic                        step_down,
    input  logic                        control_tick,
    input  logic                        pwm_tick,
    input  logic                        arm,
    input  logic [KP_WIDTH-1:0]         kp,
    input  logic                        seq_load,        // E2
    input  logic signed [POSITION_WIDTH-1:0] seq_load_value,  // E2
    input  logic                        seq_running,     // E2

    output logic signed [POSITION_WIDTH-1:0] position,
    output logic signed [POSITION_WIDTH-1:0] setpoint,
    output logic signed [COMMAND_WIDTH-1:0]  command,
    output logic                        motor_en,
    output logic                        motor_in1,
    output logic                        motor_in2
);

    // Measure: encoder channels -> position in counts.
    quad_decoder QUAD_DECODER (
        .clk(clk),
        .reset(reset),
        .a(encoder_a),
        .b(encoder_b),
        .position(position)
    );

    // Setpoint: +/-90 degrees per button press.
    setpoint_control SETPOINT_CONTROL (
        .clk(clk),
        .reset(reset),
        .step_up(step_up),
        .step_down(step_down),
        .load(seq_load),                 // E2
        .load_value(seq_load_value),     // E2
        .lock(seq_running),              // E2        
        
        .setpoint(setpoint)
    );

    // Compare: command = Kp x (setpoint - position), limited to +/-255.
    p_controller #(
        .IN_WIDTH(POSITION_WIDTH),
        .KP_WIDTH(KP_WIDTH),
        .FRAC_BITS(0),
        .OUT_WIDTH(COMMAND_WIDTH),
        .OUT_MAX(COMMAND_MAX),
        .OUT_MIN(-COMMAND_MAX)
    ) P_CONTROLLER (
        .clk(clk),
        .reset(reset),
        .sample_tick(control_tick),
        .reference(setpoint),
        .measured(position),
        .kp(kp),
        .error(),
        .p_action(command)
    );

    // Drive: command -> L298N direction and PWM signals.
    motor_drive MOTOR_DRIVE (
        .clk(clk),
        .reset(reset),
        .arm(arm),
        .pwm_tick(pwm_tick),
        .command(command),
        .motor_en(motor_en),
        .motor_in1(motor_in1),
        .motor_in2(motor_in2)
    );

endmodule