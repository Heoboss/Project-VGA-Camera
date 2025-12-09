`timescale 1ns / 1ps

module Item_Renderer (
    input  logic        clk,
    input  logic        DE,
    input  logic [9:0]  x_pixel,
    input  logic [9:0]  y_pixel,
    
    // 플레이어 절대 좌표
    input  logic [10:0] player_x,
    input  logic [10:0] player_y,
    
    // 3개 아이템 정보
    input  logic [32:0] item_x_flat, 
    input  logic [32:0] item_y_flat,
    input  logic [ 2:0] item_active,

    output logic [3:0]  r_out,
    output logic [3:0]  g_out,
    output logic [3:0]  b_out,
    output logic        is_item_pixel
);
    localparam SIZE = 32;
    localparam HALF_SIZE = 16; // 중앙 정렬용 오프셋

    // Unpack vectors
    logic [10:0] item_x [0:2];
    logic [10:0] item_y [0:2];

    assign item_x[0] = item_x_flat[10:0];
    assign item_x[1] = item_x_flat[21:11];
    assign item_x[2] = item_x_flat[32:22];

    assign item_y[0] = item_y_flat[10:0];
    assign item_y[1] = item_y_flat[21:11];
    assign item_y[2] = item_y_flat[32:22];

    // ROM 설정
    logic [11:0] item_mem [0:1023];
    initial $readmemh("item.mem", item_mem);

    logic [11:0] pixel_data;
    logic [9:0]  rom_addr;
    integer i;

    // ★ 변수 선언을 always 밖으로 이동 (문법 오류 방지)
    logic signed [12:0] diff_x_signed;
    logic signed [12:0] diff_y_signed;
    logic signed [12:0] draw_start_x;
    logic signed [12:0] draw_start_y;
    logic signed [12:0] dist_x;
    logic signed [12:0] dist_y;
    
    always_comb begin
        is_item_pixel = 0;
        {r_out, g_out, b_out} = 0;
        
        // 기본값 할당 (Latch 방지)
        diff_x_signed = 0;
        diff_y_signed = 0;
        draw_start_x = 0;
        draw_start_y = 0;
        dist_x = 0;
        dist_y = 0;
        rom_addr = 0;
        pixel_data = 0;
        
        if (DE) begin
            for (i = 0; i < 3; i = i + 1) begin
                if (!is_item_pixel && item_active[i]) begin
                    
                    // 1. 상대 좌표 계산
                    diff_x_signed = $signed({1'b0, item_x[i]}) - $signed({1'b0, player_x});
                    diff_y_signed = $signed({1'b0, item_y[i]}) - $signed({1'b0, player_y});

                    // 2. 화면 그리기 좌표 계산 (중앙 320, 240 기준)
                    // ★ [핵심 수정] -16을 해서 스프라이트 중앙을 실제 좌표와 일치시킴
                    draw_start_x = 320 + diff_x_signed - HALF_SIZE;
                    draw_start_y = 240 + diff_y_signed - HALF_SIZE;

                    // 3. 현재 픽셀과의 거리 계산
                    dist_x = $signed({1'b0, x_pixel}) - draw_start_x;
                    dist_y = $signed({1'b0, y_pixel}) - draw_start_y;

                    // 4. 렌더링 범위 체크 (0 ~ 31)
                    if (dist_x >= 0 && dist_x < SIZE && dist_y >= 0 && dist_y < SIZE) begin
                        rom_addr = (dist_y[4:0] << 5) | dist_x[4:0];
                        pixel_data = item_mem[rom_addr];
                        
                        if (pixel_data != 12'h000) begin
                            is_item_pixel = 1;
                            {r_out, g_out, b_out} = pixel_data;
                        end
                    end
                end
            end
        end
    end
endmodule