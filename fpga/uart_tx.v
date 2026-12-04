module uart_tx #(
    parameter BIT_RATE = 115200,
    parameter CLK_HZ = 27000000
)(
    input wire clk,
    input wire resetn,
    output reg uart_txd,
    output wire uart_tx_busy,
    input wire uart_tx_en,
    input wire [7:0] uart_tx_data
);

localparam CYCLES_PER_BIT = CLK_HZ / BIT_RATE;
localparam IDLE = 2'd0;
localparam START = 2'd1;
localparam DATA = 2'd2;
localparam STOP = 2'd3;

reg [1:0] state;
reg [15:0] cycle_counter;
reg [2:0] bit_counter;
reg [7:0] data_buffer;

assign uart_tx_busy = (state != IDLE);

always @(posedge clk or negedge resetn) begin
    if (!resetn) begin
        state <= IDLE;
        uart_txd <= 1'b1;
        cycle_counter <= 16'd0;
        bit_counter <= 3'd0;
        data_buffer <= 8'd0;
    end else begin
        case (state)
            IDLE: begin
                uart_txd <= 1'b1;
                cycle_counter <= 16'd0;
                bit_counter <= 3'd0;
                if (uart_tx_en) begin
                    data_buffer <= uart_tx_data;
                    state <= START;
                end
            end
            START: begin
                uart_txd <= 1'b0;
                if (cycle_counter < CYCLES_PER_BIT - 1)
                    cycle_counter <= cycle_counter + 1;
                else begin
                    cycle_counter <= 16'd0;
                    state <= DATA;
                end
            end
            DATA: begin
                uart_txd <= data_buffer[bit_counter];
                if (cycle_counter < CYCLES_PER_BIT - 1)
                    cycle_counter <= cycle_counter + 1;
                else begin
                    cycle_counter <= 16'd0;
                    if (bit_counter < 7)
                        bit_counter <= bit_counter + 1;
                    else begin
                        bit_counter <= 3'd0;
                        state <= STOP;
                    end
                end
            end
            STOP: begin
                uart_txd <= 1'b1;
                if (cycle_counter < CYCLES_PER_BIT - 1)
                    cycle_counter <= cycle_counter + 1;
                else begin
                    cycle_counter <= 16'd0;
                    state <= IDLE;
                end
            end
            default: state <= IDLE;
        endcase
    end
end

endmodule
