module performance_monitor_esp (
    input wire clk,
    input wire rst_n,
    input wire instr_valid,
    input wire is_branch,
    input wire branch_taken,
    input wire branch_predicted,
    input wire [0:0] mode, // 0 = single-cycle, 1 = pipelined 5-cycle
    output wire uart_tx
);

parameter CLK_FREQ = 27000000;
parameter BAUD_RATE = 115200;
parameter UPDATE_INTERVAL = CLK_FREQ; // ~1 second

reg [31:0] cycle_counter, instr_counter, branch_counter, mispred_counter;
reg [31:0] pipe_cycle_counter, sing_cycle_counter;
reg [31:0] current_cpi, current_mispred_rate;
reg [27:0] update_timer;
reg update_trigger;
reg uart_tx_en;
reg [7:0] uart_tx_data;
wire uart_tx_busy;

reg [7:0] tx_state;
reg [7:0] data_packet [0:26]; // More room for extra outputs
reg [7:0] tx_index;

// --- Counters ---
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        cycle_counter <= 0; instr_counter <= 0;
        branch_counter <= 0; mispred_counter <= 0;
    end else begin
        cycle_counter <= cycle_counter + 1;
        if (instr_valid) instr_counter <= instr_counter + 1;
        if (instr_valid && is_branch) branch_counter <= branch_counter + 1;
        if (instr_valid && is_branch && (branch_taken != branch_predicted))
            mispred_counter <= mispred_counter + 1;
    end
end

// --- Single/Five Cycle Outputs (combinational) ---
always @* begin
    sing_cycle_counter = instr_counter;         // Each instr = 1 cycle (single)
    if (instr_counter > 0)
        pipe_cycle_counter = instr_counter + 4; // Five-stage pipeline
    else
        pipe_cycle_counter = 0;
end

// --- Timer logic (same as before) ---
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        update_timer <= 0; update_trigger <= 0;
    end else if (update_timer >= UPDATE_INTERVAL) begin
        update_timer <= 0;
        update_trigger <= 1;
    end else begin
        update_timer <= update_timer + 1;
        update_trigger <= 0;
    end
end

// --- Calculate metrics ---
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        current_cpi <= 0; current_mispred_rate <= 0;
    end else if (update_trigger && tx_state == 0) begin
        // Mode select: current_cpi is single or pipeline based on mode
        if (mode == 1'b0) begin
            current_cpi <= (instr_counter > 0) ? ((sing_cycle_counter << 16) / instr_counter) : 0;
        end else begin
            current_cpi <= (instr_counter > 0) ? ((pipe_cycle_counter << 16) / instr_counter) : 0;
        end
        current_mispred_rate <= (branch_counter > 0) ? ((mispred_counter << 16) / branch_counter) : 0;
    end
end

// --- UART transmit state machine (slightly extended for both counter outputs) ---
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        tx_state <= 0; tx_index <= 0; uart_tx_en <= 0;
    end else begin
        case (tx_state)
            0: if (update_trigger) begin
                data_packet[0] <= 8'hAA; data_packet[1] <= 8'h55;
                data_packet[2] <= current_cpi[31:24];
                data_packet[3] <= current_cpi[23:16];
                data_packet[4] <= current_cpi[15:8];
                data_packet[5] <= current_cpi[7:0];
                data_packet[6] <= mispred_counter[31:24];
                data_packet[7] <= mispred_counter[23:16];
                data_packet[8] <= mispred_counter[15:8];
                data_packet[9] <= mispred_counter[7:0];
                data_packet[10] <= instr_counter[31:24];
                data_packet[11] <= instr_counter[23:16];
                data_packet[12] <= instr_counter[15:8];
                data_packet[13] <= instr_counter[7:0];
                data_packet[14] <= branch_counter[31:24];
                data_packet[15] <= branch_counter[23:16];
                data_packet[16] <= branch_counter[15:8];
                data_packet[17] <= branch_counter[7:0];
                data_packet[18] <= current_mispred_rate[31:24];
                data_packet[19] <= current_mispred_rate[23:16];
                data_packet[20] <= current_mispred_rate[15:8];
                data_packet[21] <= current_mispred_rate[7:0];
                data_packet[22] <= sing_cycle_counter[31:24];
                data_packet[23] <= sing_cycle_counter[23:16];
                data_packet[24] <= pipe_cycle_counter[31:24];
                data_packet[25] <= pipe_cycle_counter[23:16];
                data_packet[26] <= 8'hFF;
                tx_index <= 0; tx_state <= 1;
            end
            1: if (!uart_tx_busy && tx_index < 27) begin
                uart_tx_data <= data_packet[tx_index];
                uart_tx_en <= 1;
                tx_index <= tx_index + 1;
            end else if (tx_index >= 27) begin
                tx_state <= 0; uart_tx_en <= 0;
            end else uart_tx_en <= 0;
            default: tx_state <= 0;
        endcase
    end
end

uart_tx #(
    .BIT_RATE(BAUD_RATE),
    .CLK_HZ(CLK_FREQ)
) uart_transmitter (
    .clk(clk),
    .resetn(rst_n),
    .uart_txd(uart_tx),
    .uart_tx_busy(uart_tx_busy),
    .uart_tx_en(uart_tx_en),
    .uart_tx_data(uart_tx_data)
);

endmodule
