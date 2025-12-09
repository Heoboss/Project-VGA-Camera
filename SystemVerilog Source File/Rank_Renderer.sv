`timescale 1ns / 1ps

module Rank_Renderer (
    input  wire        clk,
    input  wire        reset,
    input  wire        v_sync,
    input  wire        DE,
    input  wire  [9:0] x_pixel,
    input  wire  [9:0] y_pixel,
    input  wire  [3:0] rank,
    output logic [3:0] r_out,
    g_out,
    b_out,
    output logic       is_active
);
    // =========================================================
    // 1. 위치 설정 (Lap 하단으로 이동)
    // =========================================================
    localparam X_START = 20;
    localparam Y_START = 60;
    localparam WIDTH = 100;
    localparam HEIGHT = 60;

    logic in_box_area;
    assign in_box_area = (x_pixel >= X_START) && (x_pixel < X_START + WIDTH) &&
                         (y_pixel >= Y_START) && (y_pixel < Y_START + HEIGHT);

    // =========================================================
    // 2. 색상 설정 (금, 은, 동, 회색)
    // =========================================================
    logic [11:0] rank_color;
    logic [ 7:0] char_code_1;
    logic [ 7:0] char_code_2;
    logic [ 7:0] char_code_3;

    always_comb begin
        case (rank)
            4'd1: begin
                rank_color  = 12'hFB0;  // Gold
                char_code_1 = "1";
                char_code_2 = "s";
                char_code_3 = "t";
            end
            4'd2: begin
                rank_color  = 12'hDDD;  // Silver
                char_code_1 = "2";
                char_code_2 = "n";
                char_code_3 = "d";
            end
            4'd3: begin
                rank_color  = 12'hD84;  // Bronze
                char_code_1 = "3";
                char_code_2 = "r";
                char_code_3 = "d";
            end
            4'd4: begin
                rank_color  = 12'h888;  // Gray
                char_code_1 = "4";
                char_code_2 = "t";
                char_code_3 = "h";
            end
            default: begin
                rank_color  = 12'h000;
                char_code_1 = 0;
                char_code_2 = 0;
                char_code_3 = 0;
            end
        endcase
    end

    // =========================================================
    // 3. 폰트 비트맵 패턴 (8x8 Font)
    // =========================================================
    function automatic logic [7:0] get_font_row(input [7:0] char_in,
                                                input [2:0] row_in);
        logic [7:0] data;
        data = 8'h00;

        case (char_in)
            "1":
            case (row_in)
                0: data = 8'h18;
                1: data = 8'h38;
                2: data = 8'h18;
                3: data = 8'h18;
                4: data = 8'h18;
                5: data = 8'h18;
                6: data = 8'h18;
                7: data = 8'h7E;
                default: data = 0;
            endcase
            "2":
            case (row_in)
                0: data = 8'h3C;
                1: data = 8'h66;
                2: data = 8'h06;
                3: data = 8'h0C;
                4: data = 8'h18;
                5: data = 8'h30;
                6: data = 8'h60;
                7: data = 8'h7E;
                default: data = 0;
            endcase
            "3":
            case (row_in)
                0: data = 8'h3C;
                1: data = 8'h66;
                2: data = 8'h06;
                3: data = 8'h1C;
                4: data = 8'h06;
                5: data = 8'h06;
                6: data = 8'h66;
                7: data = 8'h3C;
                default: data = 0;
            endcase
            "4":
            case (row_in)
                0: data = 8'h0C;
                1: data = 8'h1C;
                2: data = 8'h2C;
                3: data = 8'h4C;
                4: data = 8'h7E;
                5: data = 8'h0C;
                6: data = 8'h0C;
                7: data = 8'h0C;
                default: data = 0;
            endcase

            "s":
            case (row_in)
                0: data = 8'h00;
                1: data = 8'h00;
                2: data = 8'h3C;
                3: data = 8'h60;
                4: data = 8'h3C;
                5: data = 8'h06;
                6: data = 8'h60;
                7: data = 8'h3C;
                default: data = 0;
            endcase
            "t":
            case (row_in)
                0: data = 8'h20;
                1: data = 8'h20;
                2: data = 8'h7C;
                3: data = 8'h20;
                4: data = 8'h20;
                5: data = 8'h20;
                6: data = 8'h24;
                7: data = 8'h18;
                default: data = 0;
            endcase
            "n":
            case (row_in)
                0: data = 8'h00;
                1: data = 8'h00;
                2: data = 8'h5C;
                3: data = 8'h66;
                4: data = 8'h66;
                5: data = 8'h66;
                6: data = 8'h66;
                7: data = 8'h00;
                default: data = 0;
            endcase
            "d":
            case (row_in)
                0: data = 8'h06;
                1: data = 8'h06;
                2: data = 8'h3E;
                3: data = 8'h66;
                4: data = 8'h66;
                5: data = 8'h66;
                6: data = 8'h66;
                7: data = 8'h3E;
                default: data = 0;
            endcase
            "r":
            case (row_in)
                0: data = 8'h00;
                1: data = 8'h00;
                2: data = 8'h56;
                3: data = 8'h6C;
                4: data = 8'h60;
                5: data = 8'h60;
                6: data = 8'h60;
                7: data = 8'h00;
                default: data = 0;
            endcase
            "h":
            case (row_in)
                0: data = 8'h40;
                1: data = 8'h40;
                2: data = 8'h5C;
                3: data = 8'h66;
                4: data = 8'h66;
                5: data = 8'h66;
                6: data = 8'h66;
                7: data = 8'h00;
                default: data = 0;
            endcase
            default: data = 8'h00;
        endcase
        return data;
    endfunction

    // =========================================================
    // 4. 픽셀 렌더링 로직
    // =========================================================
    logic pixel_on;
    logic shadow_on;

    logic [9:0] rel_x, rel_y;
    assign rel_x = x_pixel - X_START;
    assign rel_y = y_pixel - Y_START;

    always_comb begin
        pixel_on  = 0;
        shadow_on = 0;

        if (in_box_area && rank != 0) begin
            // 1) 큰 숫자 (1, 2, 3, 4) - Scale x4
            if (rel_x < 32 && rel_y < 32) begin
                logic [7:0] row_data;
                row_data = get_font_row(char_code_1, rel_y[4:2]);
                if (row_data[7-rel_x[4:2]]) pixel_on = 1;
            end
            // 그림자
            if (rel_x >= 4 && rel_x < 36 && rel_y >= 4 && rel_y < 36) begin
                logic [7:0] row_data_s;
                row_data_s = get_font_row(char_code_1, (rel_y - 4) >> 2);
                if (row_data_s[7-((rel_x-4)>>2)]) shadow_on = 1;
            end

            // 2) 접미사 1 (s, n, r, t) - Scale x2
            if (rel_x >= 34 && rel_x < 50 && rel_y >= 16 && rel_y < 32) begin
                logic [7:0] row_data;
                row_data = get_font_row(char_code_2, (rel_y - 16) >> 1);
                if (row_data[7-((rel_x-34)>>1)]) pixel_on = 1;
            end
            // 그림자
            if (rel_x >= 36 && rel_x < 52 && rel_y >= 18 && rel_y < 34) begin
                logic [7:0] row_data_s;
                row_data_s = get_font_row(char_code_2, (rel_y - 18) >> 1);
                if (row_data_s[7-((rel_x-36)>>1)]) shadow_on = 1;
            end

            // 3) 접미사 2 (t, d, h) - Scale x2
            if (rel_x >= 50 && rel_x < 66 && rel_y >= 16 && rel_y < 32) begin
                logic [7:0] row_data;
                row_data = get_font_row(char_code_3, (rel_y - 16) >> 1);
                if (row_data[7-((rel_x-50)>>1)]) pixel_on = 1;
            end
            // 그림자
            if (rel_x >= 52 && rel_x < 68 && rel_y >= 18 && rel_y < 34) begin
                logic [7:0] row_data_s;
                row_data_s = get_font_row(char_code_3, (rel_y - 18) >> 1);
                if (row_data_s[7-((rel_x-52)>>1)]) shadow_on = 1;
            end
        end
    end

    // =========================================================
    // 5. 최종 출력
    // =========================================================
    always_comb begin
        if (pixel_on) begin
            is_active = 1'b1;
            {r_out, g_out, b_out} = rank_color;
        end else if (shadow_on) begin
            is_active = 1'b1;
            {r_out, g_out, b_out} = 12'h000;
        end else begin
            is_active = 1'b0;
            {r_out, g_out, b_out} = 12'h000;
        end
    end

endmodule
