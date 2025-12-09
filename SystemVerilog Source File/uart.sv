module uart_tx #(
    parameter CLK_FREQ  = 100000000,
    parameter BAUD_RATE = 115200
) (
    input wire clk,
    input wire reset,
    input wire tx_start,
    input wire [7:0] tx_data,
    output reg tx,
    output wire tx_busy
);
    localparam CLK_PER_BIT = CLK_FREQ / BAUD_RATE;
    reg [13:0] clk_cnt;
    reg [3:0] bit_idx;
    reg [7:0] data_reg;
    reg state;
    assign tx_busy = state;

    always @(posedge clk) begin
        if (reset) begin
            state <= 0;
            tx <= 1;
        end else begin
            if (state == 0) begin
                if (tx_start) begin
                    state <= 1;
                    data_reg <= tx_data;
                    clk_cnt <= 0;
                    bit_idx <= 0;
                    tx <= 0;
                end
            end else begin
                if (clk_cnt < CLK_PER_BIT - 1) clk_cnt <= clk_cnt + 1;
                else begin
                    clk_cnt <= 0;
                    if (bit_idx < 8) begin
                        tx <= data_reg[bit_idx];
                        bit_idx <= bit_idx + 1;
                    end else if (bit_idx == 8) begin
                        tx <= 1;
                        bit_idx <= bit_idx + 1;
                    end else state <= 0;
                end
            end
        end
    end
endmodule

module uart_rx #(
    parameter CLK_FREQ  = 100000000,
    parameter BAUD_RATE = 115200
) (
    input wire clk,
    input wire reset,
    input wire rx,
    output reg [7:0] rx_data,
    output reg rx_done
);
    localparam CLK_PER_BIT = CLK_FREQ / BAUD_RATE;

    reg [13:0] clk_cnt;
    reg [2:0] bit_idx; // 0~7까지 세므로 3비트면 충분하지만 4비트도 무방

    // 상태 정의
    localparam S_IDLE = 0;
    localparam S_START = 1;  // Start bit 중간 지점 확인용
    localparam S_DATA = 2;
    localparam S_STOP = 3;

    reg [1:0] state;

    always @(posedge clk) begin
        if (reset) begin
            state   <= S_IDLE;
            rx_done <= 0;
            clk_cnt <= 0;
            bit_idx <= 0;
            rx_data <= 0;
        end else begin
            rx_done <= 0;  // 기본값

            case (state)
                // 1. IDLE: Start Bit(Falling Edge) 감지
                S_IDLE: begin
                    if (rx == 0) begin
                        state   <= S_START;
                        clk_cnt <= 0;
                    end
                end

                // 2. START: Start Bit의 중간 지점(50%)까지 대기 후 검증
                S_START: begin
                    if (clk_cnt == (CLK_PER_BIT / 2) - 1) begin
                        if (rx == 0) begin // 여전히 0이면 진짜 Start Bit
                            clk_cnt <= 0;
                            state   <= S_DATA;
                            bit_idx <= 0;
                        end else begin  // 노이즈로 판단하고 IDLE 복귀
                            state <= S_IDLE;
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 1;
                    end
                end

                // 3. DATA: 이후 1 비트 주기(100%)마다 샘플링 (Start 중간지점 + 1주기 = D0 중간지점)
                S_DATA: begin
                    if (clk_cnt < CLK_PER_BIT - 1) begin
                        clk_cnt <= clk_cnt + 1;
                    end else begin
                        clk_cnt <= 0;
                        rx_data[bit_idx] <= rx;  // 데이터 샘플링

                        if (bit_idx < 7) begin
                            bit_idx <= bit_idx + 1;
                        end else begin
                            state <= S_STOP;
                        end
                    end
                end

                // 4. STOP: Stop Bit 중간 지점까지 대기 후 종료
                S_STOP: begin
                    if (clk_cnt < CLK_PER_BIT - 1) begin
                        clk_cnt <= clk_cnt + 1;
                    end else begin
                        rx_done <= 1;  // 수신 완료 신호
                        state   <= S_IDLE;
                        clk_cnt <= 0;
                    end
                end
            endcase
        end
    end
endmodule