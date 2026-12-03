`timescale 1ns / 1ps
//==============================================================================
// Module: led_control
//
// Purpose
//   Maps proportional gain, quadrature encoder channels, motor direction
//   inputs, and arm state onto a 16-bit LED status bus for hardware debug.
//
//   This is a purely combinational status display block with no clock or
//   reset; LEDs reflect current signal levels immediately. Unused bit slices
//   are tied low so unassigned LEDs stay off.
//
// Block diagram
//
//              +---------------------------------+
//   kp[3:0] --->|  led[3:0]   = kp               |
//              |  led[7:4]   = 4'b0000          |
//   enc_a ---->|  led[8]     = encoder_a        |---> led[15:0]
//   enc_b ---->|  led[9]     = encoder_b        |
//              |  led[12:10] = 3'b000           |
//   in2 ------->|  led[13]    = motor_in2        |
//   in1 ------->|  led[14]    = motor_in1        |
//   arm ------->|  led[15]    = arm              |
//              +---------------------------------+
//
// Bit mapping
//
//   led[15:0] : [15]  [14]  [13] [12:10] [9]   [8]  [7:4] [3:0]
//   signal    :  arm   in1   in2   000   enc_b enc_a 0000 kp[3:0]
//
// Inputs
//   kp        : 4-bit proportional gain value displayed in binary on led[3:0]
//   encoder_a : quadrature encoder channel A signal
//   encoder_b : quadrature encoder channel B signal
//   motor_in2 : motor reverse drive input signal
//   motor_in1 : motor forward drive input signal
//   arm       : motor arm enable status signal
//
// Outputs
//   led       : 16-bit status LED bus (bits 7:4 and 12:10 driven to 0)
//==============================================================================

module led_control(
    input logic [3:0]kp,
    input logic encoder_a, encoder_b, motor_in2, motor_in1, arm,
    input logic seq_running,                 // E2: setpoint sequence running
    input logic runaway_fault, stall_fault,   // E3: latched fault flags
 
    output logic [15:0] led
    );
    
    assign led[3:0]   = kp;           // gain Kp, in binary
    assign led[7:4]   = 4'b0000;      // unused
    assign led[8]     = encoder_a;    // encoder channel A (flickers when turning)
    assign led[9]     = encoder_b;    // encoder channel B (flickers when turning)
//    assign led[12:10] = 3'b000;       // unused
    assign led[10]    = seq_running;  // E2: setpoint sequence running (LD10)
    assign led[11]    = stall_fault;  // E3: stall fault, latched until btnC (LD11)
    assign led[12]    = runaway_fault;// E3: runaway fault, latched until btnC (LD12)    
    assign led[13]    = motor_in2;    // motor driving in reverse
    assign led[14]    = motor_in1;    // motor driving forward
    assign led[15]    = arm;          // motor armed
endmodule
