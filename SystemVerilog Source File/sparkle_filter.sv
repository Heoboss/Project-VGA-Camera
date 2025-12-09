// =================================================================
// Sparkle Filter - Timing Optimized Version
// =================================================================
module sparkle_filter #(
    parameter H_RES        = 640,
    parameter V_RES        = 480,
    parameter NUM_SPARKLES = 8
) (
    input  wire       clk,
    input  wire       reset,
    input  wire       vsync,
    input  wire [9:0] x_pixel,
    input  wire [9:0] y_pixel,
    input  wire       DE,
    input  wire [1:0] color_sel,
    input  wire [3:0] r_in,
    g_in,
    b_in,
    output reg  [3:0] r_out,
    g_out,
    b_out
);

    // =================================================================
    // Stage 0: Input Pipeline Register
    // =================================================================
    reg [9:0] x_pixel_d1, y_pixel_d1;
    reg [3:0] r_in_d1, g_in_d1, b_in_d1;
    reg DE_d1;
    reg [1:0] color_sel_d1;

    always @(posedge clk) begin
        x_pixel_d1 <= x_pixel;
        y_pixel_d1 <= y_pixel;
        r_in_d1 <= r_in;
        g_in_d1 <= g_in;
        b_in_d1 <= b_in;
        DE_d1 <= DE;
        color_sel_d1 <= color_sel;
    end

    // =================================================================
    // LFSR Random Number Generator
    // =================================================================
    reg  [15:0] lfsr_state;
    wire [15:0] random_num;

    always @(posedge clk or posedge reset) begin
        if (reset) lfsr_state <= 16'hACE1;
        else
            lfsr_state <= {
                lfsr_state[14:0],
                lfsr_state[15] ^ lfsr_state[13] ^ lfsr_state[12] ^ lfsr_state[10]
            };
    end
    assign random_num = lfsr_state;

    // =================================================================
    // Sparkle Position Management
    // =================================================================
    reg [9:0] spark_x[0:NUM_SPARKLES-1];
    reg [9:0] spark_y[0:NUM_SPARKLES-1];
    reg [3:0] spark_speed[0:NUM_SPARKLES-1];
    integer i;

    reg prev_vsync;
    wire vsync_edge = (vsync && !prev_vsync);

    always @(posedge clk) begin
        if (reset) begin
            prev_vsync <= 0;
            for (i = 0; i < NUM_SPARKLES; i = i + 1) begin
                spark_x[i] <= i * 50;
                spark_y[i] <= i * 30;
                spark_speed[i] <= 1;
            end
        end else begin
            prev_vsync <= vsync;
            if (vsync_edge) begin
                for (i = 0; i < NUM_SPARKLES; i = i + 1) begin
                    spark_y[i] <= spark_y[i] + spark_speed[i] + (random_num[i%16] ? 1 : 0);
                    if (spark_y[i] >= V_RES || (random_num[10:0] == i)) begin
                        spark_y[i] <= 0;
                        // 나눗셈 최적화: AND 연산으로 범위 제한
                        spark_x[i] <= (random_num + (i * 17)) & (H_RES - 1);
                        spark_speed[i] <= 1 + random_num[0];
                    end
                end
            end
        end
    end

    // =================================================================
    // Stage 1: Distance Calculation (Parallel for all sparkles)
    // =================================================================
    reg [9:0] dist_x[0:NUM_SPARKLES-1];
    reg [9:0] dist_y[0:NUM_SPARKLES-1];
    reg [NUM_SPARKLES-1:0] is_near;

    always @(posedge clk) begin
        for (i = 0; i < NUM_SPARKLES; i = i + 1) begin
            // 절대값 계산
            dist_x[i] <= (x_pixel_d1 > spark_x[i]) ? 
                         (x_pixel_d1 - spark_x[i]) : 
                         (spark_x[i] - x_pixel_d1);
            dist_y[i] <= (y_pixel_d1 > spark_y[i]) ? 
                         (y_pixel_d1 - spark_y[i]) : 
                         (spark_y[i] - y_pixel_d1);

            // 거리 판정
            is_near[i] <= (dist_x[i] < 3) && (dist_y[i] < 3);
        end
    end

    // =================================================================
    // Stage 2: Sparkle Detection (OR all is_near signals)
    // =================================================================
    reg [9:0] x_pixel_d2, y_pixel_d2;
    reg [3:0] r_in_d2, g_in_d2, b_in_d2;
    reg DE_d2;
    reg [1:0] color_sel_d2;
    reg is_spark_active;

    always @(posedge clk) begin
        // Pipeline delay
        x_pixel_d2 <= x_pixel_d1;
        y_pixel_d2 <= y_pixel_d1;
        r_in_d2 <= r_in_d1;
        g_in_d2 <= g_in_d1;
        b_in_d2 <= b_in_d1;
        DE_d2 <= DE_d1;
        color_sel_d2 <= color_sel_d1;

        // OR reduction
        is_spark_active <= |is_near;
    end

    // =================================================================
    // Stage 3: Color Selection and Output
    // =================================================================
    always @(posedge clk) begin
        if (DE_d2 && is_spark_active) begin
            case (color_sel_d2)
                2'd0: begin  // Gold Sparkle
                    r_out <= 4'hF;
                    g_out <= 4'hD;
                    b_out <= 4'h2;
                end
                2'd1: begin  // Silver Sparkle
                    r_out <= 4'hE;
                    g_out <= 4'hE;
                    b_out <= 4'hF;
                end
                2'd2: begin  // Bronze Sparkle
                    r_out <= 4'hC;
                    g_out <= 4'h8;
                    b_out <= 4'h3;
                end
                default: begin
                    r_out <= r_in_d2;
                    g_out <= g_in_d2;
                    b_out <= b_in_d2;
                end
            endcase
        end else begin
            r_out <= r_in_d2;
            g_out <= g_in_d2;
            b_out <= b_in_d2;
        end
    end

endmodule
