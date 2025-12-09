`timescale 1ns / 1ps

module Grid_Mapper(
    input  logic [7:0] x_pos,
    input  logic [6:0] y_pos,
    input  logic       valid,
    output logic [7:0] ctrl_kart
);
    // 160x120 해상도 기준

    // X: 45 ~ 115 (가운데 70픽셀 여유)
    // Y: 30 ~ 85  (가운데 55픽셀 여유, 하단 인식 개선)
    localparam X_L_BOUND = 45, X_R_BOUND = 115;
    localparam Y_U_BOUND = 30, Y_D_BOUND = 85;

    logic is_left, is_right, is_up, is_down;

    always_comb begin
        if (!valid) begin
            ctrl_kart = 8'b0;
        end else begin
            is_left   = (x_pos < X_L_BOUND);
            is_right  = (x_pos > X_R_BOUND);
            is_up     = (y_pos < Y_U_BOUND);
            is_down   = (y_pos > Y_D_BOUND);

            ctrl_kart = 8'b0;

            if (is_up) begin
                if (is_left)       ctrl_kart[7] = 1; // 좌상
                else if (is_right) ctrl_kart[1] = 1; // 우상
                else               ctrl_kart[0] = 1; // 상
            end else if (is_down) begin
                if (is_left)       ctrl_kart[5] = 1; // 좌하
                else if (is_right) ctrl_kart[3] = 1; // 우하
                else               ctrl_kart[4] = 1; // 하
            end else begin
                if (is_left)       ctrl_kart[6] = 1; // 좌
                else if (is_right) ctrl_kart[2] = 1; // 우
                // 가운데는 정지
            end
        end
    end 
endmodule