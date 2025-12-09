`timescale 1ns / 1ps

module Minimap_Renderer (
    input logic       clk,
    input logic       DE,
    input logic [9:0] x_pixel,
    input logic [9:0] y_pixel,

    // 플레이어 좌표
    input logic [10:0] p1_x, p1_y,
    input logic [10:0] p2_x, p2_y,
    input logic [10:0] p3_x, p3_y,
    input logic [10:0] p4_x, p4_y,

    // 아이템 3개 정보 입력 (Flat Vector)
    input logic [32:0] item_x_flat,
    input logic [32:0] item_y_flat,
    input logic [ 2:0] item_active,

    output logic [3:0] r_out, g_out, b_out,
    output logic       is_minimap_pixel
);

    localparam MINI_X = 10;
    localparam MINI_Y = 340;

    logic in_minimap;
    assign in_minimap = (x_pixel >= MINI_X && x_pixel < MINI_X + 128) &&
                        (y_pixel >= MINI_Y && y_pixel < MINI_Y + 128);

    logic [11:0] mini_map_addr;
    logic [ 3:0] mini_tile_id;
    
    wire [5:0] tile_x = (x_pixel - MINI_X) >> 1;
    wire [5:0] tile_y = (y_pixel - MINI_Y) >> 1;
    assign mini_map_addr = {tile_y, tile_x};
    
    MapROM U_MiniMapROM (.clk(clk), .addr(mini_map_addr), .tile_id(mini_tile_id));

    // Unpack item vectors (3개)
    logic [10:0] item_x [0:2];
    logic [10:0] item_y [0:2];

    assign item_x[0] = item_x_flat[10:0];
    assign item_x[1] = item_x_flat[21:11];
    assign item_x[2] = item_x_flat[32:22];

    assign item_y[0] = item_y_flat[10:0];
    assign item_y[1] = item_y_flat[21:11];
    assign item_y[2] = item_y_flat[32:22];

    // 플레이어 점 좌표 계산 (축소)
    logic [6:0] dot1_x, dot1_y, dot2_x, dot2_y, dot3_x, dot3_y, dot4_x, dot4_y;
    assign dot1_x = p1_x[10:4]; assign dot1_y = p1_y[10:4];
    assign dot2_x = p2_x[10:4]; assign dot2_y = p2_y[10:4];
    assign dot3_x = p3_x[10:4]; assign dot3_y = p3_y[10:4];
    assign dot4_x = p4_x[10:4]; assign dot4_y = p4_y[10:4];

    // 플레이어 점 그리기 판별
    logic is_p1, is_p2, is_p3, is_p4;
    assign is_p1 = (x_pixel - MINI_X >= dot1_x - 1 && x_pixel - MINI_X <= dot1_x + 1) && (y_pixel - MINI_Y >= dot1_y - 1 && y_pixel - MINI_Y <= dot1_y + 1);
    assign is_p2 = (x_pixel - MINI_X >= dot2_x - 1 && x_pixel - MINI_X <= dot2_x + 1) && (y_pixel - MINI_Y >= dot2_y - 1 && y_pixel - MINI_Y <= dot2_y + 1);
    assign is_p3 = (x_pixel - MINI_X >= dot3_x - 1 && x_pixel - MINI_X <= dot3_x + 1) && (y_pixel - MINI_Y >= dot3_y - 1 && y_pixel - MINI_Y <= dot3_y + 1);
    assign is_p4 = (x_pixel - MINI_X >= dot4_x - 1 && x_pixel - MINI_X <= dot4_x + 1) && (y_pixel - MINI_Y >= dot4_y - 1 && y_pixel - MINI_Y <= dot4_y + 1);

    // 아이템 3개 점 그리기 (3x3 크기로 확대)
    logic is_item_dot;
    integer i;

    logic [6:0] ix, iy;
    
    always_comb begin
        is_item_dot = 0;
        if (in_minimap) begin
            for (i=0; i<3; i=i+1) begin
                if (item_active[i]) begin
                    ix = item_x[i][10:4];
                    iy = item_y[i][10:4];
                    
                    // 3x3 크기 점으로 표시 (좌우/상하 1픽셀씩 여유)
                    if ((x_pixel - MINI_X >= ix - 1 && x_pixel - MINI_X <= ix + 1) &&
                        (y_pixel - MINI_Y >= iy - 1 && y_pixel - MINI_Y <= iy + 1)) begin
                        is_item_dot = 1;
                    end
                end
            end
        end
    end

    // Latency 고려 (1클럭 딜레이)
    logic in_minimap_d;
    logic p1_d, p2_d, p3_d, p4_d;
    logic item_d; 

    always_ff @(posedge clk) begin
        in_minimap_d <= in_minimap;
        p1_d <= is_p1;
        p2_d <= is_p2;
        p3_d <= is_p3;
        p4_d <= is_p4;
        item_d <= is_item_dot;
    end

    always_comb begin
        if (DE && in_minimap_d) begin
            is_minimap_pixel = 1'b1;

            if (p1_d)      {r_out, g_out, b_out} = 12'hF00;  // 나 (빨강)
            else if (p2_d) {r_out, g_out, b_out} = 12'h00F;  // P2 (파랑)
            else if (p3_d) {r_out, g_out, b_out} = 12'h0F0;  // P3 (초록)
            else if (p4_d) {r_out, g_out, b_out} = 12'hFF0;  // P4 (노랑)
            else if (item_d) {r_out, g_out, b_out} = 12'h0FF; // 아이템 (하늘색)
            else begin
                case (mini_tile_id)
                    4'd0: {r_out, g_out, b_out} = 12'h040;  // 잔디
                    4'd1: {r_out, g_out, b_out} = 12'h888;  // 도로
                    4'd2: {r_out, g_out, b_out} = 12'hFFF;  // 골인
                    default: {r_out, g_out, b_out} = 12'h000;
                endcase
            end
        end else begin
            {r_out, g_out, b_out} = 0;
            is_minimap_pixel = 1'b0;
        end
    end
endmodule