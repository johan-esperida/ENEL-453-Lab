`timescale 1ns / 1ps
//==============================================================================
// Module: selector
//
// Purpose
//   Selects between a raw sensor/value bus and an angle bus to drive the
//   16-bit output bus based on a single mode select signal.
//
//   This is a purely combinational 2:1 multiplexer with no clock or reset;
//   the output updates immediately whenever mode, raw_value, or angle
//   changes. DEGREES_WIDTH is declared as a parameter for downstream or
//   naming consistency, though the current port widths are fixed at 16 bits.
//
// Block diagram
//
//                 +-------------------+
//   raw_value --->| 1                 |
//                 |    mux (mode)     |---> value[15:0]
//   angle ------->| 0                 |
//                 +-------------------+
//                   ^
//                   |
//                  mode
//
// Selection logic
//
//   mode = 1 -> value = raw_value
//   mode = 0 -> value = angle
//
// Parameters
//   DEGREES_WIDTH : bit-width parameter (default 9); not currently used to
//                   size the 16-bit ports
//
// Inputs
//   mode      : select control (1 selects raw_value, 0 selects angle)
//   raw_value : 16-bit raw value input selected when mode is 1
//   angle     : 16-bit angle input selected when mode is 0
//
// Outputs
//   value     : 16-bit selected output bus
//==============================================================================

module selector #(
    parameter DEGREES_WIDTH = 9
)(
    input logic mode,
    input logic [15:0] raw_value, 
    input logic [15:0] angle,
    output logic [15:0]value
    );
    
    assign value = mode ? raw_value : angle;
endmodule
