`timescale 1ns / 1ps
//==============================================================================
// Testbench: tb_fault_detector  (self-checking, enhancement E3)
//
// Purpose
//   Drives fault_detector directly with made-up position / setpoint / command
//   values, one control sample at a time, and checks the two flags:
//     1. Normal approach to a +90 deg setpoint (full power, then fading): no fault.
//     2. Quick setpoint jumps (several button presses): no fault.
//     3. Overshoot and a high-Kp oscillation (moves away for 6 samples at a
//        time): no fault.
//     4. Disarmed (arm = 0): a frozen disk at full power, and a disk running
//        away, for 100 samples each: no fault.
//     5. Slow but steady movement at full power: not a stall.
//     6. Stall (disk frozen at full power): trips at sample STALL_SAMPLES, not
//        before; runaway stays 0; fault = 1.
//     7. The stall flag stays latched when the disk later moves normally.
//     8. Reset clears both flags.
//     9. Runaway (position moving away from the setpoint): trips after
//        RUNAWAY_SAMPLES samples and RUNAWAY_COUNTS counts; stall stays 0,
//        even if the (now stopped) disk freezes with a full command.
//    10. A runaway in the negative direction also trips.
//    11. A disk held for fewer than STALL_SAMPLES samples, then released: no fault.
//
//   The detector counts control samples, not clock cycles, so this test uses
//   one control_tick pulse every 4 clock cycles. Prints PASS or FAIL.
//==============================================================================

module tb_fault_detector;
    import disk_pkg::*;

    localparam int RUNAWAY_SAMPLES = 20;
    localparam int RUNAWAY_COUNTS  = 100;
    localparam int STALL_SAMPLES   = 50;

    logic                             clk = 1'b0;
    logic                             reset;
    logic                             control_tick;
    logic                             arm;
    logic signed [POSITION_WIDTH-1:0] position;
    logic signed [POSITION_WIDTH-1:0] setpoint;
    logic signed [COMMAND_WIDTH-1:0]  command;
    logic                             runaway, stall, fault;

    int errors = 0;

    always #5 clk = ~clk;

    fault_detector #(
        .RUNAWAY_SAMPLES(RUNAWAY_SAMPLES),
        .RUNAWAY_COUNTS(RUNAWAY_COUNTS),
        .AWAY_STEP(2),
        .STALL_SAMPLES(STALL_SAMPLES),
        .STALL_COUNTS(8)
    ) DUT (
        .clk(clk),
        .reset(reset),
        .control_tick(control_tick),
        .arm(arm),
        .position(position),
        .setpoint(setpoint),
        .command(command),
        .runaway(runaway),
        .stall(stall),
        .fault(fault)
    );

    task automatic check(input string what, input logic condition);
        if (!condition) begin
            errors++;
            $display("FAIL @%0t: %s (runaway=%b stall=%b)", $time, what, runaway, stall);
        end
    endtask

    // One control sample: apply the inputs, give one control_tick pulse.
    task automatic sample(input int pos, input int sp, input int cmd);
        position = POSITION_WIDTH'(pos);
        setpoint = POSITION_WIDTH'(sp);
        command  = COMMAND_WIDTH'(cmd);
        @(posedge clk); control_tick = 1'b1;
        @(posedge clk); control_tick = 1'b0;
        repeat (2) @(posedge clk);
    endtask

    task automatic do_reset();
        reset = 1'b1;
        repeat (3) @(posedge clk);
        reset = 1'b0;
        repeat (3) @(posedge clk);
    endtask

    int i, p, tripped_at;

    initial begin
        control_tick = 1'b0;
        arm          = 1'b1;
        position     = '0;
        setpoint     = '0;
        command      = '0;
        do_reset();
        check("no fault after reset", !runaway && !stall && !fault);

        // 1. Normal +90 deg step: setpoint 512, the disk accelerates at full
        //    power, then slows down and settles (Kp = 2).
        p = 0;
        for (i = 0; i < 12; i++) begin   // full power, speeding up
            sample(p, 512, 255);
            p += i * 3;
        end
        for (i = 0; i < 40; i++) begin   // fading command, approach
            int e;
            e = 512 - p;
            sample(p, 512, (2 * e > 255) ? 255 : 2 * e);
            p += (e > 20) ? e / 8 : (e > 0 ? 1 : 0);
        end
        check("normal step: no runaway", !runaway);
        check("normal step: no stall", !stall);

        // 2. Several quick button presses: the setpoint jumps, the disk follows.
        p = 512;
        for (i = 1; i <= 6; i++) begin
            repeat (8) begin
                int e;
                e = 512 * (i + 1) - p;
                sample(p, 512 * (i + 1), (2 * e > 255) ? 255 : 2 * e);
                p += (e > 20) ? 20 : 0;
            end
        end
        check("quick presses: no fault", !fault);

        // 3. Overshoot / oscillation: position swings +/-60 around the
        //    setpoint with a half period of 6 samples, command saturated.
        for (i = 0; i < 120; i++) begin
            int phase, swing;
            phase = (i / 6) % 2;
            swing = (phase == 0) ? ((i % 6) * 20) : (120 - (i % 6) * 20);
            p     = 512 - 60 + swing;
            sample(p, 512, (p < 512) ? 255 : -255);
        end
        check("oscillation: no fault", !fault);

        // 4. Disarmed: frozen disk at full power, then a disk running away.
        arm = 1'b0;
        for (i = 0; i < 100; i++) sample(0, 512, 255);
        for (i = 0; i < 100; i++) sample(-4 * i, 512, 255);
        check("disarmed: no fault", !fault);
        arm = 1'b1;
        do_reset();

        // 5. Slow steady movement at full power (1 count per sample): not a stall.
        for (i = 0; i < 200; i++) sample(i, 1000, 255);
        check("slow steady movement is not a stall", !stall && !runaway);
        do_reset();

        // 11. Held for fewer than STALL_SAMPLES samples, then released.
        for (i = 0; i < STALL_SAMPLES - 5; i++) sample(0, 512, 255);
        for (i = 0; i < 30; i++) sample(i * 15, 512, 255);
        check("brief hold: no fault", !fault);
        do_reset();

        // 6. Stall: frozen disk at full power.
        tripped_at = 0;
        for (i = 1; i <= 2 * STALL_SAMPLES; i++) begin
            sample(100, 612, 255);
            if (stall && tripped_at == 0) tripped_at = i;
        end
        $display("stall tripped at sample %0d (limit %0d)", tripped_at, STALL_SAMPLES);
        check("stall trips", tripped_at != 0);
        check("stall not too early", tripped_at >= STALL_SAMPLES - 1);
        check("stall not too late", tripped_at <= STALL_SAMPLES + 2);
        check("stall: runaway stays 0", !runaway);
        check("stall: fault = 1", fault);

        // 7. Latched: the disk now moves normally, the flag stays.
        for (i = 0; i < 40; i++) sample(100 + 10 * i, 612, 0);
        check("stall stays latched", stall && fault);

        // 8. Reset clears the flags.
        do_reset();
        check("reset clears stall", !stall && !runaway && !fault);

        // 9. Runaway (positive error, position falling 4 counts per sample).
        tripped_at = 0;
        for (i = 1; i <= 60; i++) begin
            sample(-4 * i, 512, 255);
            if (runaway && tripped_at == 0) tripped_at = i;
        end
        $display("runaway tripped at sample %0d (limit %0d)", tripped_at, RUNAWAY_SAMPLES);
        check("runaway trips", tripped_at != 0);
        check("runaway not too early", tripped_at >= RUNAWAY_SAMPLES);
        check("runaway not too late", tripped_at <= RUNAWAY_SAMPLES + 8);
        check("runaway: stall stays 0", !stall);
        // The motor is now off: the disk freezes with a full command. Still no stall.
        for (i = 0; i < 2 * STALL_SAMPLES; i++) sample(-240, 512, 255);
        check("runaway then frozen disk: still no stall", runaway && !stall);
        do_reset();

        // 10. Runaway in the other direction (negative error, position rising).
        for (i = 1; i <= 60; i++) sample(4 * i, -512, -255);
        check("negative runaway trips", runaway && !stall);
        do_reset();

        if (errors == 0) $display("PASS: tb_fault_detector");
        else             $display("FAIL: tb_fault_detector, %0d error(s)", errors);
        $finish;
    end

    // Safety net.
    initial begin
        #5_000_000;
        $display("FAIL: tb_fault_detector timed out");
        $finish;
    end

endmodule
