module Kart_Renderer (
    input logic       clk,      // BRAM 읽기 타이밍용
    input logic       DE,
    input logic [9:0] x_pixel,  // 현재 VGA 스캔 좌표
    input logic [9:0] y_pixel,

    // 카트 제어 신호
    input logic [9:0] kart_x,   // 카트 현재 위치 X
    input logic [9:0] kart_y,   // 카트 현재 위치 Y
    input logic [2:0] kart_dir, // 방향 (0~7)

    // ROM 인터페이스
    output logic [12:0] rom_addr,  // ROM에 요청할 주소
    input  logic [11:0] rom_data,  // ROM에서 나온 데이터

    // 출력
    output logic [3:0] r_out,
    output logic [3:0] g_out,
    output logic [3:0] b_out,
    output logic       is_kart_pixel // "지금 카트 그리는 중이니 배경 덮어써라" 신호
);

    // 1. 카트 영역 판별
    logic in_sprite_area;
    logic [9:0] dx, dy;  // 스프라이트 내부 좌표 (0~31)

    always_comb begin
        // 현재 픽셀이 카트 박스(32x32) 안에 있는가?
        if (x_pixel >= kart_x && x_pixel < kart_x + 32 &&
            y_pixel >= kart_y && y_pixel < kart_y + 32) begin
            in_sprite_area = 1'b1;
            dx = x_pixel - kart_x;
            dy = y_pixel - kart_y;
        end else begin
            in_sprite_area = 1'b0;
            dx = 0;
            dy = 0;
        end
    end

    // 2. ROM 주소 계산
    // 주소 = (방향 * 32*32) + (dy * 32) + dx
    // 32를 곱하는 건 shift 연산(<<5)과 같음
    assign rom_addr = {kart_dir, dy[4:0], dx[4:0]};

    // 3. 출력 데이터 처리 (투명색 제거)
    // 주의: ROM 데이터는 클럭 한 박자 뒤에 나옴 (Latency = 1)
    // 따라서 in_sprite_area 신호도 한 박자 늦춰서 동기화를 맞춰야함

    logic in_sprite_area_d;
    always_ff @(posedge clk) begin
        in_sprite_area_d <= in_sprite_area;
    end

    always_comb begin
        if (DE && in_sprite_area_d) begin
            // 투명색(예: 완전 검정 0x000)이 아니면 출력
            if (rom_data != 12'h000) begin
                {r_out, g_out, b_out} = rom_data;
                is_kart_pixel = 1'b1;
            end else begin
                // 투명색이면 배경을 보여줘야 함
                {r_out, g_out, b_out} = 0;
                is_kart_pixel = 1'b0;
            end
        end else begin
            {r_out, g_out, b_out} = 0;
            is_kart_pixel = 1'b0;
        end
    end

endmodule