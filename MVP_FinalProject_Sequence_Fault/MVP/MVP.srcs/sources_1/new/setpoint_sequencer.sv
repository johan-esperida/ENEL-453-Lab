`timescale 1ns / 1ps
//==============================================================================
// Module: setpoint_sequencer  (Enhancement E2: automatic setpoint sequence)
//
// Purpose
//   Steps the disk through a fixed list of setpoints by itself. One press of
//   btnU starts the sequence; the next press stops it. While it runs, each
//   setpoint is held for HOLD_MS milliseconds (default 2000 ms), long enough
//   for the disk to settle, and the sequence repeats until it is stopped.
//
//   The sequencer does NOT own a setpoint. It sends each new value to
//   setpoint_control through a "load" request, so there is only one setpoint
//   register in the design. When the sequence stops, that register simply
//   keeps its last value: nothing switches back to an old value, so the
//   disk does not jump.
//
// Block diagram
//
//                  +-----------+
//   seq_button --->| edge      |--- toggle ---+----------------------+
//   (debounced)    | detector  |              |                      |
//                  +-----------+              v                      |
//                                       +-------------+  running     |
//                  +-------------+      |   control   |------------->+--> running
//   toggle --+---->| downcounter |----->|   logic     |  load        |
//   (restart)|     | (hold timer)| hold |  (index,    |------------->+--> load
//   running -+---->| 2 s period  | done |   running)  |  load_value  |
//                  +-------------+      +------+------+------------->+--> load_value
//                                              |
//                                       +------+------+
//                                       | table of    |
//                                       | setpoints   |
//                                       +-------------+
//
// Sequence table (in ENCODER COUNTS, not degrees: 2048 counts = 360 degrees)
//
//   index   counts   degrees
//     0       512      90
//     1      1024     180
//     2      1536     270
//     3      1024     180
//     4       512      90
//     5         0       0
//   (then back to index 0)
//
//   To change the sequence, edit the function sequence_value() and set
//   NUM_STEPS. Keep steps small enough for the disk to settle within HOLD_MS.
//
// Behaviour
//   - Press btnU while stopped: running goes to 1, index 0 is loaded
//     immediately, and the hold timer restarts from zero, so the FIRST
//     setpoint is held for the full HOLD_MS as well.
//   - Every HOLD_MS: the next index is loaded (index NUM_STEPS-1 wraps to 0).
//   - Press btnU while running: running goes to 0. The setpoint is left
//     where it is (the disk finishes its move to that setpoint and holds it).
//   - btnC (reset) stops the sequence.
//   - The start/stop uses the RISING EDGE of the debounced button, so one
//     press is one toggle no matter how long the button is held.
//   - Disarming (sw[15] down) does not stop the sequence; it only switches
//     the motor off, as in the MVP.
//
// Timer constant
//   HOLD_PERIOD = (CLK_FREQ / 1000) * HOLD_MS
//   Example: (100,000,000 / 1000) * 2000 = 100,000 * 2000 = 200,000,000 clocks.
//   This fits in a 32-bit int (limit 2,147,483,647). Multiplying first,
//   100,000,000 * 2000 = 2e11, would overflow, so divide first.
//
// Parameters
//   CLK_FREQ : system clock in Hz (default CLK_FREQ_HZ = 100 MHz)
//   HOLD_MS  : hold time for each setpoint, in ms (default 2000)
//
// Inputs
//   clk         : system clock
//   reset       : synchronous, active-high reset. Stops the sequence.
//   seq_button  : debounced btnU level (1 while held)
//
// Outputs
//   running     : 1 while the sequence is running (drives led[10], and
//                 locks btnL/btnR out of setpoint_control)
//   load        : one-clock-cycle pulse: load_value is a new setpoint
//   load_value  : the new setpoint, signed encoder counts
//
// Internal signals
//   button_previous : seq_button one clock earlier (for edge detection)
//   toggle          : one-cycle pulse per btnU press
//   hold_done       : one-cycle pulse from the hold timer every HOLD_MS
//   index           : which table entry is the current setpoint
//   next_index      : the entry after index, wrapping to 0 at the end
//==============================================================================

module setpoint_sequencer
    import disk_pkg::*;                       // CLK_FREQ_HZ, POSITION_WIDTH
#(
    parameter int CLK_FREQ = CLK_FREQ_HZ,     // 100 MHz
    parameter int HOLD_MS  = 2000             // 2 s per setpoint
) (
    input  logic                             clk,
    input  logic                             reset,
    input  logic                             seq_button,
    output logic                             running,
    output logic                             load,
    output logic signed [POSITION_WIDTH-1:0] load_value
);

    localparam int NUM_STEPS = 6;
    localparam int INDEX_WIDTH = $clog2(NUM_STEPS);
    localparam int MS_PER_SECOND = 1000;
    // Divide first: CLK_FREQ * HOLD_MS would overflow a 32-bit int.
    localparam int HOLD_PERIOD = (CLK_FREQ / MS_PER_SECOND) * HOLD_MS;

    logic                   button_previous;
    logic                   toggle;
    logic                   hold_done;
    logic [INDEX_WIDTH-1:0] index;
    logic [INDEX_WIDTH-1:0] next_index;

    // The sequence, in encoder counts (see the table in the header).
    function automatic logic signed [POSITION_WIDTH-1:0] sequence_value
        (input logic [INDEX_WIDTH-1:0] i);
        case (int'(i))
            0:       sequence_value = POSITION_WIDTH'(512);    //  90 deg
            1:       sequence_value = POSITION_WIDTH'(1024);   // 180 deg
            2:       sequence_value = POSITION_WIDTH'(1536);   // 270 deg
            3:       sequence_value = POSITION_WIDTH'(1024);   // 180 deg
            4:       sequence_value = POSITION_WIDTH'(512);    //  90 deg
            default: sequence_value = POSITION_WIDTH'(0);      //   0 deg
        endcase
    endfunction

    // Rising edge of btnU: pressed now, not pressed one cycle ago.
    always_ff @(posedge clk) begin
        button_previous <= seq_button;
    end

    assign toggle = seq_button && !button_previous;

    assign next_index = (index == INDEX_WIDTH'(NUM_STEPS - 1)) ? '0 : index + 1'b1;

    // Hold timer. It counts only while the sequence runs, and every press of
    // btnU (and reset) puts it back to the start, so a new run always holds
    // the first setpoint for the full HOLD_MS.
    downcounter #(
        .PERIOD(HOLD_PERIOD)
    ) HOLD_TIMER (
        .clk(clk),
        .reset(reset || toggle),
        .enable(running),
        .zero(hold_done)
    );

    // Control: start/stop, step through the table, request loads.
    always_ff @(posedge clk) begin
        if (reset) begin
            running    <= 1'b0;
            index      <= '0;
            load       <= 1'b0;
            load_value <= '0;
        end else begin
            load <= 1'b0;                       // default: no load request
            if (toggle) begin
                if (running) begin
                    running <= 1'b0;            // stop: setpoint stays as it is
                end else begin
                    running    <= 1'b1;         // start at the first entry
                    index      <= '0;
                    load       <= 1'b1;
                    load_value <= sequence_value('0);
                end
            end else if (running && hold_done) begin
                index      <= next_index;       // hold time over: next setpoint
                load       <= 1'b1;
                load_value <= sequence_value(next_index);
            end
        end
    end

endmodule
