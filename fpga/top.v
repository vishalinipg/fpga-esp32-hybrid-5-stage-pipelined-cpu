module top (
    input wire sys_clk,
    input wire sys_rst_n,
    output wire uart_tx_esp,
    output wire led
);

reg [22:0] blink_counter;
always @(posedge sys_clk or negedge sys_rst_n)
    if (!sys_rst_n)
        blink_counter <= 0;
    else
        blink_counter <= blink_counter + 1;

assign led = blink_counter[21];

// Test signals for perf monitor
reg [23:0] counter;
reg test_instr_valid;
reg test_is_branch;
reg test_branch_taken;
reg test_branch_predicted;
reg mode; // 0: Single, 1: Pipeline

performance_monitor_esp perf_mon (
    .clk(sys_clk),
    .rst_n(sys_rst_n),
    .instr_valid(test_instr_valid),
    .is_branch(test_is_branch),
    .branch_taken(test_branch_taken),
    .branch_predicted(test_branch_predicted),
    .mode(mode),
    .uart_tx(uart_tx_esp)
);

always @(posedge sys_clk or negedge sys_rst_n) begin
    if (!sys_rst_n) begin
        counter <= 24'd0;
        test_instr_valid <= 1'b0;
        test_is_branch <= 1'b0;
        test_branch_taken <= 1'b0;
        test_branch_predicted <= 1'b0;
        mode <= 1'b0; // Default to single cycle. Set to 1 for pipeline.
    end else begin
        counter <= counter + 1;
        test_instr_valid <= (counter[6:0] == 7'd0);
        test_is_branch <= (counter[7:6] == 2'b00);
        test_branch_taken <= counter[8];
        test_branch_predicted <= counter[9];
        // Optional: Switch mode mid-execution for testing
        // mode <= (counter[19]); // e.g., toggle at high counter
    end
end

endmodule
