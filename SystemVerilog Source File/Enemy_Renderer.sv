// // ---------------------------------------------------------
// //  적(Enemy) 플레이어 렌더링 모듈
// //  - 내 위치(my_world)를 기준으로 상대 좌표를 계산하여 그립니다.
// // ---------------------------------------------------------

//  Enemy_Renderer.sv
module Enemy_Renderer (
    input logic       clk,
    input logic       DE,
    input logic [9:0] x_pixel,
    input logic [9:0] y_pixel,

    // 좌표 정보 (World Coordinate)
    input logic [10:0] my_world_x,    // 나 (기준)
    input logic [10:0] my_world_y,
    input logic [10:0] enemy_world_x, // 적 (상대)
    input logic [10:0] enemy_world_y,
    input logic [ 2:0] enemy_dir,     // 적 방향

    // 카트 ROM 연결
    output logic [12:0] rom_addr,
    input  logic [11:0] rom_data,

    // 출력
    output logic [3:0] r_out,
    output logic [3:0] g_out,
    output logic [3:0] b_out,
    output logic       is_enemy_pixel
);

    // 1. 상대 좌표 계산 (Signed 12-bit)
    //    (적 위치 - 내 위치)
    logic signed [11:0] diff_x, diff_y;
    assign diff_x = $signed(
        {1'b0, enemy_world_x}
    ) - $signed(
        {1'b0, my_world_x}
    );
    assign diff_y = $signed(
        {1'b0, enemy_world_y}
    ) - $signed(
        {1'b0, my_world_y}
    );

    // 2. 화면 그리기 좌표 계산 (Top-Left)
    //    중앙(320) + 차이(diff) - 반폭(16)
    logic signed [11:0] draw_x, draw_y;
    assign draw_x = 320 + diff_x - 12'd16;
    assign draw_y = 240 + diff_y - 12'd16;

    // 3. 현재 픽셀과의 거리 계산 (Distance)
    logic signed [11:0] dist_x, dist_y;
    assign dist_x = $signed({1'b0, x_pixel}) - draw_x;
    assign dist_y = $signed({1'b0, y_pixel}) - draw_y;

    // 4. 렌더링 판별
    //    거리가 0 이상 32 미만이면 그리기 영역 안임
    logic in_sprite_area;
    logic [4:0] dx, dy;

    always_comb begin
        if (dist_x >= 0 && dist_x < 32 && dist_y >= 0 && dist_y < 32) begin
            in_sprite_area = 1'b1;
            dx = dist_x[4:0];  // 0~31
            dy = dist_y[4:0];  // 0~31
        end else begin
            in_sprite_area = 1'b0;
            dx = 0;
            dy = 0;
        end
    end

    // 5. ROM 주소 매핑
    //    [방향(3bit)][Y(5bit)][X(5bit)]
    assign rom_addr = {enemy_dir, dy, dx};

    // 6. 출력 로직 (Pipeline Delay 보정)
    //    ROM 데이터를 읽어오는데 1클럭이 걸리므로, in_sprite_area 신호도 1클럭 지연시킴
    logic in_area_d;
    always_ff @(posedge clk) begin
        in_area_d <= in_sprite_area;
    end

    always_comb begin
        // DE(Data Enable)가 켜져있고, 스프라이트 영역 안이며, 투명색(0x000, 검정)이 아닐 때
        if (DE && in_area_d && rom_data != 12'h000) begin
            is_enemy_pixel = 1'b1;
            {r_out, g_out, b_out} = rom_data;
        end else begin
            is_enemy_pixel = 1'b0;
            {r_out, g_out, b_out} = 12'h000;
        end
    end

endmodule
