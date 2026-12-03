`timescale 1ns / 1ps
//==============================================================================
// Testbench: tb_setpoint_sequencer  (self-checking, enhancement E2)
//
// Purpose
//   Checks setpoint_sequencer together with setpoint_control:
//     1. After reset the sequence is stopped and the setpoint is 0.
//     2. One press of btnU (held for many clocks) starts the sequence once:
//        running = 1 and the first table entry (512) is loaded at once.
//     3. Every HOLD_MS the next entry is loaded, in table order, and the
//        sequence wraps from the last entry back to the first.
//     4. The time between loads equals the hold period (+/- 2 clocks); a
//        monitor checks every load, including the first hold after a restart.
//     5. btnL / btnR (step_down / step_up) are ignored while it runs.
//     6. A second press stops it: running = 0, the setpoint stays where it
//        was (no jump) and no more loads happen.
//     7. After a stop, btnR works again (+512), and a held button does not
//        make a false step when the sequence stops.
//     8. A new start loads entry 0 again and holds it for the FULL time.
//     9. Reset stops a running sequence.
//
// The clock is slowed down so the test is short:
//   CLK_FREQ = 100,000 Hz, HOLD_MS = 20  ->  HOLD_PERIOD = 100 * 20 = 2,000 clocks
//
// Prints PASS or FAIL at the end.
//==============================================================================

module tb_setpoint_sequencer;
    import disk_pkg::*;

    localparam int CLK_FREQ_TB    = 100_000;
    localparam int HOLD_MS_TB     = 20;
    localparam int HOLD_PERIOD_TB = (CLK_FREQ_TB / 1000) * HOLD_MS_TB;   // 2000
    localparam int CLK_PERIOD_NS  = 10;

    logic                             clk = 1'b0;
    logic                             reset;
    logic                             seq_button;
    logic                             step_up;
    logic                             step_down;
    logic                             running;
    logic                             load;
    logic signed [POSITION_WIDTH-1:0] load_value;
    logic signed [POSITION_WIDTH-1:0] setpoint;

    int errors = 0;

    always #(CLK_PERIOD_NS/2) clk = ~clk;

    setpoint_sequencer #(
        .CLK_FREQ(CLK_FREQ_TB),
        .HOLD_MS(HOLD_MS_TB)
    ) DUT (
        .clk(clk),
        .reset(reset),
        .seq_button(seq_button),
        .running(running),
        .load(load),
        .load_value(load_value)
    );

    setpoint_control SETPOINT_CONTROL (
        .clk(clk),
        .reset(reset),
        .step_up(step_up),
        .step_down(step_down),
        .load(load),
        .load_value(load_value),
        .lock(running),
        .setpoint(setpoint)
    );

    // The setpoint table, as written in setpoint_sequencer.sv.
    logic signed [POSITION_WIDTH-1:0] expected_table [6];
    initial begin
        expected_table[0] = 512;
        expected_table[1] = 1024;
        expected_table[2] = 1536;
        expected_table[3] = 1024;
        expected_table[4] = 512;
        expected_table[5] = 0;
    end

    task automatic check(input string what, input logic condition);
        if (!condition) begin
            errors++;
            $display("FAIL @%0t: %s", $time, what);
        end
    endtask

    // Press and release a button, holding it for `hold` clock cycles.
    task automatic press_seq(input int hold);
        seq_button = 1'b1;
        repeat (hold) @(posedge clk);
        seq_button = 1'b0;
        repeat (5) @(posedge clk);
    endtask

    // Wait for the next load pulse and return the number of clocks it took.
    task automatic wait_for_load(output int clocks);
        clocks = 0;
        do begin
            @(posedge clk);
            clocks++;
        end while (!load && clocks < 3 * HOLD_PERIOD_TB);
    endtask

    // Hold-time monitor: every load that follows another load while running
    // must come exactly one hold period later (+/- 2 clocks). The first load of
    // a run is not checked; the load after it is, so it also proves that a
    // restart holds the FIRST setpoint for the full time.
    int   since_load   = 0;
    logic timing_valid = 1'b0;
    int   loads_timed  = 0;
    always @(posedge clk) begin
        since_load <= since_load + 1;
        if (!running) timing_valid <= 1'b0;
        if (load) begin
            if (timing_valid && running) begin
                loads_timed++;
                check($sformatf("hold time is %0d clocks, expected %0d", since_load, HOLD_PERIOD_TB),
                      since_load >= HOLD_PERIOD_TB - 2 && since_load <= HOLD_PERIOD_TB + 2);
            end
            since_load   <= 1;
            timing_valid <= running;
        end
    end

    int          clocks;
    int          i;
    logic signed [POSITION_WIDTH-1:0] previous;

    initial begin
        reset      = 1'b1;
        seq_button = 1'b0;
        step_up    = 1'b0;
        step_down  = 1'b0;
        repeat (5) @(posedge clk);
        reset = 1'b0;
        repeat (5) @(posedge clk);

        // 1. After reset: stopped, setpoint 0.
        check("stopped after reset", running === 1'b0);
        check("setpoint 0 after reset", setpoint === 16'sd0);

        // 2. Start with a long button hold: only one toggle.
        seq_button = 1'b1;
        repeat (20) @(posedge clk);
        check("running after btnU press", running === 1'b1);
        check("first entry loaded at once", setpoint === expected_table[0]);
        repeat (3 * HOLD_PERIOD_TB / 4) @(posedge clk);   // button still held
        check("long hold is one toggle (still running)", running === 1'b1);
        seq_button = 1'b0;
        repeat (5) @(posedge clk);

        // 3 and 4. Walk through the table twice (wrap-around), timing the holds.
        for (i = 1; i <= 12; i++) begin
            wait_for_load(clocks);
            @(posedge clk);
            check($sformatf("setpoint step %0d", i), setpoint === expected_table[i % 6]);
            check($sformatf("running step %0d", i), running === 1'b1);
            // 5. Buttons are ignored while running (try once, mid-way).
            if (i == 3) begin
                previous = setpoint;
                step_up = 1'b1; repeat (10) @(posedge clk); step_up = 1'b0;
                step_down = 1'b1; repeat (10) @(posedge clk); step_down = 1'b0;
                repeat (5) @(posedge clk);
                check("btnR/btnL ignored while running", setpoint === previous);
            end
        end

        // 6. Stop: the setpoint stays, and no more loads happen.
        previous = setpoint;
        step_up = 1'b1;                       // hold btnR across the stop
        press_seq(5);
        check("stopped by second press", running === 1'b0);
        check("no jump on stop", setpoint === previous);
        repeat (2 * HOLD_PERIOD_TB) @(posedge clk);
        check("setpoint unchanged after stop", setpoint === previous);
        check("still stopped", running === 1'b0);
        // 7. btnR was held across the stop: it must NOT count as a new press.
        check("held button no false step", setpoint === previous);
        step_up = 1'b0;
        repeat (5) @(posedge clk);
        step_up = 1'b1; repeat (5) @(posedge clk); step_up = 1'b0;
        repeat (5) @(posedge clk);
        check("btnR works again after stop", setpoint === previous + 16'sd512);

        // 8. Restart: entry 0 at once, held for the full time.
        press_seq(5);
        check("running after restart", running === 1'b1);
        check("restart loads entry 0", setpoint === expected_table[0]);
        wait_for_load(clocks);   // the hold monitor checks this time is the full period
        check("second entry after restart", setpoint === expected_table[1]);

        // 9. Reset stops a running sequence.
        reset = 1'b1;
        repeat (3) @(posedge clk);
        reset = 1'b0;
        repeat (3) @(posedge clk);
        check("reset stops the sequence", running === 1'b0);
        check("reset clears the setpoint", setpoint === 16'sd0);

        check("hold times were measured", loads_timed >= 12);

        if (errors == 0) $display("PASS: tb_setpoint_sequencer");
        else             $display("FAIL: tb_setpoint_sequencer, %0d error(s)", errors);
        $finish;
    end

    // Safety net: stop the simulation if something hangs.
    initial begin
        #(CLK_PERIOD_NS * HOLD_PERIOD_TB * 80);
        $display("FAIL: tb_setpoint_sequencer timed out");
        $finish;
    end

endmodule
