`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/18/2026 12:47:55 PM
// Design Name: 
// Module Name: selector_tb
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


module selector_tb;
    logic mode = 0;
    logic [15:0]raw_value = 16'ha5a5;
    logic [15:0]angle = 16'ha5a5;
    logic [15:0]value;
    logic clk = 0;
    int errors = 0;
    
    selector DUT(
        .mode(mode),
        .raw_value(raw_value),
        .angle(angle),
        .value(value)
    );
    
    always #5 clk = ~clk;
    
    task automatic check(int in, logic [15:0] expected);
        @(negedge clk);
        mode = in;
        repeat (40) @(negedge clk);
        if (value !== expected) begin
            errors++;
            if (errors <= 10)
                $display("FAIL %0d: value = %h, expected %h", in, value, expected);
        end
    endtask
    
    initial begin
        check(0, 16'ha5a5);
        
        angle = 16'h5a5a;
        check(0, 16'h5a5a);
        
        check(1, 16'ha5a5);
        
        raw_value = 16'h5a5a;
        check(1, 16'h5a5a);
        
        if (errors == 0) $display("PASS tb_selector");
        else             $display("FAIL tb_selector: %0d errors", errors);
        $finish;
    end
    
    
endmodule
