module Background_Renderer (
    input  logic       clk,
    input  logic       DE,
    input  logic [9:0] x_pixel,
    input  logic [9:0] y_pixel,
    input  logic [10:0] cam_x, 
    input  logic [10:0] cam_y,

    output logic [11:0] map_addr,
    input  logic [3:0] map_tile_id,
    output logic [13:0] tile_rom_addr,
    input  logic [11:0] tile_rom_data,
    output logic [3:0] r_out, g_out, b_out
);

    // 1. 실제 맵 상의 좌표 계산
    logic [10:0] map_real_x, map_real_y;
    assign map_real_x = cam_x + x_pixel;
    assign map_real_y = cam_y + y_pixel;

    // 2. Grid 좌표 계산 (x_pixel 대신 map_real_x 사용)
    logic map_range_ok;

    logic [5:0] grid_x;
    logic [5:0] grid_y;

    assign map_range_ok = (map_real_x < 2048) && (map_real_y < 2048);

    assign grid_x = map_range_ok ? map_real_x[10:5] : 0;
    assign grid_y = map_range_ok ? map_real_y[10:5] : 0;

    assign map_addr = {grid_y, grid_x};

    // 3. 파이프라인 지연 (offset 계산도 map_real_x 사용)
    logic [4:0] offset_x_d1, offset_x_d2;
    logic [4:0] offset_y_d1, offset_y_d2;
    logic DE_d1, DE_d2;
    // 맵 범위 밖이면 아예 그리지 않도록 신호 추가
    logic draw_en_d1, draw_en_d2; 

    always_ff @(posedge clk) begin
        // Stage 1
        offset_x_d1 <= map_real_x[4:0];
        offset_y_d1 <= map_real_y[4:0];
        DE_d1       <= DE;
        draw_en_d1  <= map_range_ok && DE;

        // Stage 2
        offset_x_d2 <= offset_x_d1;
        offset_y_d2 <= offset_y_d1;
        DE_d2       <= DE_d1;
        draw_en_d2  <= draw_en_d1;
    end

    assign tile_rom_addr = {map_tile_id, offset_y_d1, offset_x_d1};

    // 4. 최종 출력
    always_comb begin
        // DE와 맵 범위 모두 만족해야 그린다
        if (draw_en_d2) begin
            {r_out, g_out, b_out} = tile_rom_data;
        end else begin
            {r_out, g_out, b_out} = 0; // 범위 밖은 검은색
        end
    end

endmodule