`timescale 1ns / 1ps
//==============================================================================
// Module: module_inputs  (input conditioning / synchronizers & debouncers)
//
// Purpose
//   Synchronizes asynchronous buttons, switches, and 
//   encoder channels into the 100 MHz clock domain, and debounces the step
//   push-buttons to produce clean, chatter-free control signals.
//
//   Groups input conditioning logic so top-level wiring stays clean and
//   asynchronous inputs are safely conditioned before downstream logic uses them.
//
// Block diagram
//
//                    +--------------+
//   reset_button --->| synchronizer |---> reset
//                    +--------------+
//
//                    +--------------+
//   ch_a ----------->| synchronizer |---> encoder_a
//                    +--------------+
//
//                    +--------------+
//   ch_b ----------->| synchronizer |---> encoder_b
//                    +--------------+
//
//                    +--------------+
//   kp_switches ---->| synchronizer |---> kp
//                    +--------------+
//
//                    +--------------+
//   arm_switch ----->| synchronizer |---> arm
//                    +--------------+
//
//                    +--------------+
//   sel_sw --------->| synchronizer |---> sync_mode
//                    +--------------+
//
//                    +----------+
//   step_up_button ->| debounce |---> step_up
//                    +----------+
//
//                    +----------+
//   step_down_button ->| debounce |---> step_down
//                    +----------+
//
// Inputs
//   clk              : 100 MHz system clock
//   reset_button     : raw reset button input (btnC), active high
//   step_up_button   : raw step-up button input (btnR), active high
//   step_down_button : raw step-down button input (btnL), active high
//   kp_switches      : raw proportional gain switch bus (sw[3:0])
//   arm_switch       : raw motor arm switch input (sw[15])
//   ch_a             : raw quadrature encoder channel A
//   ch_b             : raw quadrature encoder channel B
//   sel_sw           : raw display/mode select switch input
//
// Outputs
//   reset            : clock-synchronized synchronous active-high reset
//   step_up          : debounced step-up button level
//   step_down        : debounced step-down button level
//   kp               : synchronized proportional gain value
//   arm              : synchronized motor arm enable
//   encoder_a        : clock-synchronized encoder channel A
//   encoder_b        : clock-synchronized encoder channel B
//   sync_mode        : clock-synchronized display/mode select signal
//
// 
//==============================================================================

module inputs
    import disk_pkg::*;
#(
    parameter int CLK_FREQ    = CLK_FREQ_HZ,
    parameter int DEBOUNCE_MS = DEBOUNCE_TIME_MS,
    parameter int KP_WIDTH    = disk_pkg::KP_WIDTH
)(
    input  logic                clk,
    input  logic                reset_button,
    input  logic                step_up_button,
    input  logic                step_down_button,
    input  logic                seq_button,      // E2: btnU

    
    input  logic [KP_WIDTH-1:0] kp_switches,
    input  logic                arm_switch,
    input  logic                ch_a,
    input  logic                ch_b,
    input  logic                sel_sw,

    output logic                reset,
    output logic                step_up,
    output logic                step_down,
    output logic                seq,             // E2: debounced btnU

    
    output logic [KP_WIDTH-1:0] kp,
    output logic                arm,
    output logic                encoder_a,
    output logic                encoder_b,
    output logic                sync_mode
);

    // Reset button.
    synchronizer #(
        .WIDTH(1)
    ) RESET_SYNC (
        .clk(clk),
        .d(reset_button),
        .q(reset)
    );

    // Encoder channel A.
    synchronizer #(
        .WIDTH(1)
    ) ENCODER_A_SYNC (
        .clk(clk),
        .d(ch_a),
        .q(encoder_a)
    );

    // Encoder channel B.
    synchronizer #(
        .WIDTH(1)
    ) ENCODER_B_SYNC (
        .clk(clk),
        .d(ch_b),
        .q(encoder_b)
    );

    // Gain switches.
    synchronizer #(
        .WIDTH(KP_WIDTH)
    ) KP_SYNC (
        .clk(clk),
        .d(kp_switches),
        .q(kp)
    );

    // Arm switch.
    synchronizer #(
        .WIDTH(1)
    ) ARM_SYNC (
        .clk(clk),
        .d(arm_switch),
        .q(arm)
    );

    // Display mode select switch.
    synchronizer #(
        .WIDTH(1)
    ) SEL_SYNC (
        .clk(clk),
        .d(sel_sw),
        .q(sync_mode)
    );

    // Step-up button (btnR).
    debounce #(
        .CLK_FREQ(CLK_FREQ),
        .STABLE_TIME_MS(DEBOUNCE_MS)
    ) STEP_UP_DEBOUNCE (
        .clk(clk),
        .reset(reset),
        .button(step_up_button),
        .result(step_up)
    );

    // Step-down button (btnL).
    debounce #(
        .CLK_FREQ(CLK_FREQ),
        .STABLE_TIME_MS(DEBOUNCE_MS)
    ) STEP_DOWN_DEBOUNCE (
        .clk(clk),
        .reset(reset),
        .button(step_down_button),
        .result(step_down)
    );
    
    // E2: sequence start/stop button (btnU).
    debounce #(
        .CLK_FREQ(CLK_FREQ),
        .STABLE_TIME_MS(DEBOUNCE_MS)
    ) SEQ_DEBOUNCE (
        .clk(clk),
        .reset(reset),
        .button(seq_button),
        .result(seq)
    );

endmodule