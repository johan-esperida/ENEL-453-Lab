`timescale 1ns / 1ps
//==============================================================================
// Module: fault_detector  (Enhancement E3: runaway and stall detection)
//
// Purpose
//   Watches the control loop and shuts the motor off if the disk misbehaves.
//   Two faults are detected, each LATCHED until the reset button (btnC):
//
//   RUNAWAY  The disk keeps moving AWAY from the setpoint. Typical cause: the
//            two encoder wires are swapped, so the controller sees the
//            opposite direction and pushes harder the further the disk goes.
//   STALL    The motor is at full power but the disk does not move. Typical
//            cause: the disk is held, or the motor or shaft is jammed.
//
//   The module only produces flags. disk_top uses "fault" to force the motor
//   off through arm: motor_drive then drives ALL THREE motor signals low
//   (motor_en, motor_in1 and motor_in2), not only motor_en.
//
// Why not "|error| too large"?
//   A big step (+90 deg is 512 counts of error) or several quick button
//   presses give a big error in normal use. A fault is not a large error; it
//   is the wrong BEHAVIOUR, so both rules look at how the disk MOVES.
//
// Rule 1, runaway (checked once per control sample, 100 Hz)
//   A sample is "moving away" when the position changed by at least
//   AWAY_STEP counts in the direction that increases |error|:
//        error > 0 (disk below setpoint) and position fell by >= AWAY_STEP, or
//        error < 0 (disk above setpoint) and position rose by >= AWAY_STEP.
//   Count consecutive "moving away" samples. Trip when BOTH hold:
//        count >= RUNAWAY_SAMPLES   (default 20 samples = 0.2 s), and
//        the disk has travelled >= RUNAWAY_COUNTS (default 100 counts = 17.6
//        degrees) since the run began.
//   Because the rule uses the position change, not the error, a setpoint
//   jump (a button press) cannot trip it. Normal overshoot lasts only a few
//   samples, and a high-Kp oscillation (period about 0.12 s) moves away for
//   about 6 samples at a time, well under 20, so neither trips it.
//
// Rule 2, stall (checked once per control sample)
//   While the command is at full power (|command| = 255) in one direction,
//   remember the position where full power began (stall_ref). If the position
//   moves more than STALL_COUNTS from stall_ref, the disk is moving: take a
//   new reference and start counting again. Otherwise count samples. Trip at
//   STALL_SAMPLES samples (default 50 = 0.5 s). Comparing with the position
//   where full power began, not with the previous sample, means a slow but
//   steady move is not mistaken for a stall. Any sample that is not at full
//   power, or reverses direction, clears the count.
//
// Both rules
//   - count SAMPLES (control_tick), not clock cycles, so they work at any
//     clock rate;
//   - are held cleared while the motor is disarmed (arm = 0): a disarmed
//     motor still has a full command, but it is not being driven, so no
//     fault may trip;
//   - latch: once a flag is 1 it stays 1 until reset, and the other rule stops
//     checking (a runaway that switches the motor off must not then also
//     report a stall, because the stopped disk would look stalled).
//
// Block diagram
//
//   position ---+--> [moving away?] --> [consecutive count + distance] --> runaway
//   setpoint ---+                                                           |
//                                                                           +--> fault
//   position ---+--> [full power and not moving?] --> [sample count] --> stall
//   command  ---+
//   arm, control_tick, reset
//
// Parameters
//   RUNAWAY_SAMPLES : consecutive moving-away samples to trip      (20)
//   RUNAWAY_COUNTS  : distance moved away, in encoder counts       (100)
//   AWAY_STEP       : smallest position change that counts as moving (2)
//   STALL_SAMPLES   : samples at full power without moving         (50)
//   STALL_COUNTS    : movement that proves the disk is not stalled (8)
//
// Inputs
//   clk          : system clock
//   reset        : synchronous active-high reset (btnC). Clears both flags.
//   control_tick : one-cycle pulse at the control sample rate (100 Hz)
//   arm          : motor armed (the sw[15] level after synchronizing)
//   position     : disk position, signed encoder counts
//   setpoint     : desired position, signed encoder counts
//   command      : motor command, signed -255 ... +255
//
// Outputs
//   runaway : latched, 1 after a runaway (LD12)
//   stall   : latched, 1 after a stall (LD11)
//   fault   : runaway or stall; disk_top uses it to switch the motor off
//==============================================================================

module fault_detector
    import disk_pkg::*;                 // POSITION_WIDTH, COMMAND_WIDTH, COMMAND_MAX
#(
    parameter int RUNAWAY_SAMPLES = 10,
    parameter int RUNAWAY_COUNTS  = 100,
    parameter int AWAY_STEP       = 2,
    parameter int STALL_SAMPLES   = 50,
    parameter int STALL_COUNTS    = 8
) (
    input  logic                             clk,
    input  logic                             reset,
    input  logic                             control_tick,
    input  logic                             arm,
    input  logic signed [POSITION_WIDTH-1:0] position,
    input  logic signed [POSITION_WIDTH-1:0] setpoint,
    input  logic signed [COMMAND_WIDTH-1:0]  command,
    output logic                             runaway,
    output logic                             stall,
    output logic                             fault
);

    // Wide enough that differences of two positions never wrap.
    localparam int DIFF_WIDTH  = POSITION_WIDTH + 1;
    localparam int COUNT_WIDTH = 8;                       // counts samples up to 255
    localparam logic signed [COMMAND_WIDTH-1:0] FULL_POS =  COMMAND_WIDTH'(COMMAND_MAX);
    localparam logic signed [COMMAND_WIDTH-1:0] FULL_NEG = -COMMAND_WIDTH'(COMMAND_MAX);

    // Runaway state
    logic signed [POSITION_WIDTH-1:0] prev_position;       // position at the last sample
    logic signed [POSITION_WIDTH-1:0] away_start;          // position when this away-run began
    logic        [COUNT_WIDTH-1:0]    away_count;          // consecutive moving-away samples

    // Stall state
    logic signed [POSITION_WIDTH-1:0] stall_ref;           // position when full power began
    logic        [COUNT_WIDTH-1:0]    stall_count;         // samples at full power, not moving
    logic                             full_prev;           // last sample was at full power
    logic                             dir_prev;            // last full-power direction (1 = forward)

    logic signed [DIFF_WIDTH-1:0] error;
    logic signed [DIFF_WIDTH-1:0] step;                    // position change in this sample
    logic signed [DIFF_WIDTH-1:0] away_distance;
    logic signed [DIFF_WIDTH-1:0] stall_distance;
    logic                         moving_away;
    logic                         full_power;
    logic                         full_dir;

    assign error  = DIFF_WIDTH'(setpoint) - DIFF_WIDTH'(position);
    assign step   = DIFF_WIDTH'(position) - DIFF_WIDTH'(prev_position);

    // Moving away: |error| is growing because the disk moved, by at least AWAY_STEP.
    assign moving_away = ((error > 0) && (step <= -DIFF_WIDTH'(AWAY_STEP))) ||
                         ((error < 0) && (step >=  DIFF_WIDTH'(AWAY_STEP)));

    assign away_distance  = DIFF_WIDTH'(position) - DIFF_WIDTH'(away_start);
    assign stall_distance = DIFF_WIDTH'(position) - DIFF_WIDTH'(stall_ref);

    assign full_power = (command == FULL_POS) || (command == FULL_NEG);
    assign full_dir   = (command == FULL_POS);

    assign fault = runaway || stall;

    always_ff @(posedge clk) begin
        if (reset) begin
            runaway       <= 1'b0;
            stall         <= 1'b0;
            prev_position <= '0;
            away_start    <= '0;
            away_count    <= '0;
            stall_ref     <= '0;
            stall_count   <= '0;
            full_prev     <= 1'b0;
            dir_prev      <= 1'b0;
        end else if (control_tick && !fault) begin
            // Once a fault is latched the rules stop: after a runaway trips, the
            // motor is off, so the disk stops and would otherwise look like a
            // stall. Only the FIRST fault is reported, until reset.
            prev_position <= position;

            if (!arm) begin
                // Disarmed: the motor is not driven, so nothing can be a fault.
                // Keep the counts cleared (the flags, if set, stay latched).
                away_count  <= '0;
                stall_count <= '0;
                full_prev   <= 1'b0;
            end else begin
                //------------------------------------------------------------------
                // Rule 1: runaway
                //------------------------------------------------------------------
                if (moving_away) begin
                    if (away_count == '0)
                        away_start <= prev_position;         // run began at the last sample
                    if (away_count != '1)
                        away_count <= away_count + 1'b1;     // saturate, do not wrap
                    // away_count has not counted this sample yet, so this is
                    // sample number away_count + 1: trip when that reaches N.
                    if ((away_count >= COUNT_WIDTH'(RUNAWAY_SAMPLES - 1)) &&
                        ((away_distance >=  DIFF_WIDTH'(RUNAWAY_COUNTS)) ||
                         (away_distance <= -DIFF_WIDTH'(RUNAWAY_COUNTS))))
                        runaway <= 1'b1;
                end else begin
                    away_count <= '0;
                end

                //------------------------------------------------------------------
                // Rule 2: stall
                //------------------------------------------------------------------
                full_prev <= full_power;
                dir_prev  <= full_dir;
                if (!full_power) begin
                    stall_count <= '0;
                end else if (!full_prev || (full_dir != dir_prev)) begin
                    stall_ref   <= position;                 // full power just began
                    stall_count <= '0;
                end else if ((stall_distance >  DIFF_WIDTH'(STALL_COUNTS)) ||
                             (stall_distance < -DIFF_WIDTH'(STALL_COUNTS))) begin
                    stall_ref   <= position;                 // it is moving: not a stall
                    stall_count <= '0;
                end else begin
                    if (stall_count != '1)
                        stall_count <= stall_count + 1'b1;
                    if (stall_count >= COUNT_WIDTH'(STALL_SAMPLES - 1))   // this is sample number STALL_SAMPLES
                        stall <= 1'b1;
                end
            end
        end
    end

endmodule
