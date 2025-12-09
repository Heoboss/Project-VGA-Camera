// ---------------------------------------------------------------
// Title_Renderer LUT version
// ---------------------------------------------------------------
module Title_Renderer (
    input logic       clk,
    input logic [9:0] x_pixel,
    input logic [9:0] y_pixel,
    
    output logic [3:0] r_out,
    output logic [3:0] g_out,
    output logic [3:0] b_out,
    output logic      is_logo_pixel
);

    // ================= 설정 =================
    localparam LOGO_W = 320;
    localparam LOGO_H = 100;
    localparam START_X = 160;
    localparam START_Y = 120;
    // ========================================

    logic in_area;
    logic [14:0] rom_addr;
    logic [9:0] dx, dy;

    // 1. 영역 판별 및 주소 계산
    always_comb begin
        if (x_pixel >= START_X && x_pixel < START_X + LOGO_W &&
            y_pixel >= START_Y && y_pixel < START_Y + LOGO_H) begin
            
            in_area = 1;
            dx = x_pixel - START_X;
            dy = y_pixel - START_Y;
            
            rom_addr = (dy * LOGO_W) + dx;
        end else begin
            in_area = 0;
            dx = 0;
            dy = 0;
            rom_addr = 0;
        end
    end

    // 2. ROM 인스턴스 (LUT 기반, 비동기)
    logic [11:0] rom_data;
    
    // clk 포트는 연결은 하되 내부에서 쓰지 않음 (Warning 무시 가능)
    Logo_ROM U_LogoROM (
        .clk (clk), 
        .addr(rom_addr),
        .data(rom_data)
    );

    // 3. 출력 처리 (레이턴시 보정 로직 제거됨)
    always_comb begin
        // 영역 안이고, 색상이 검정(0x000)이 아닐 때만 출력
        if (in_area && rom_data != 12'h000) begin
            is_logo_pixel = 1'b1;
            {r_out, g_out, b_out} = rom_data;
        end else begin
            is_logo_pixel = 1'b0;
            {r_out, g_out, b_out} = 0;
        end
    end

endmodule

// ---------------------------------------------------------------
// Title_Renderer BRAM version
// ---------------------------------------------------------------
// module Title_Renderer (
//     input logic       clk,
//     input logic [9:0] x_pixel,
//     input logic [9:0] y_pixel,
    
//     output logic [3:0] r_out,
//     output logic [3:0] g_out,
//     output logic [3:0] b_out,
//     output logic       is_logo_pixel
// );

//     // ================= 설정 =================
//     localparam LOGO_W = 320;
//     localparam LOGO_H = 100;
    
//     // 화면 중앙 배치 좌표 (640x480 기준)
//     // X중앙: (640 - 320) / 2 = 160
//     // Y위치: 상단에서 120픽셀 띄움 (타이틀이니까 조금 위로)
//     localparam START_X = 160;
//     localparam START_Y = 120;
//     // ========================================

//     logic in_area;
//     logic [14:0] rom_addr;
//     logic [9:0] dx, dy;

//     // 1. 영역 판별 및 주소 계산
//     always_comb begin
//         if (x_pixel >= START_X && x_pixel < START_X + LOGO_W &&
//             y_pixel >= START_Y && y_pixel < START_Y + LOGO_H) begin
            
//             in_area = 1;
//             dx = x_pixel - START_X;
//             dy = y_pixel - START_Y;
            
//             // 주소 = (Y행 * 너비) + X열
//             rom_addr = (dy * LOGO_W) + dx;
//         end else begin
//             in_area = 0;
//             dx = 0;
//             dy = 0;
//             rom_addr = 0;
//         end
//     end

//     // 2. ROM 인스턴스
//     logic [11:0] rom_data;
//     Logo_ROM U_LogoROM (
//         .clk (clk),
//         .addr(rom_addr),
//         .data(rom_data)
//     );

//     // 3. 레이턴시 보정 및 투명색 처리
//     // ROM 읽기에 1클럭이 소요되므로, in_area 신호도 1클럭 늦춰서 동기화
//     logic in_area_d;
//     always_ff @(posedge clk) begin
//         in_area_d <= in_area;
//     end

//     always_comb begin
//         // 영역 안이고, 색상이 검정(0x000)이 아닐 때만 출력
//         if (in_area_d && rom_data != 12'h000) begin
//             is_logo_pixel = 1'b1;
//             {r_out, g_out, b_out} = rom_data;
//         end else begin
//             is_logo_pixel = 1'b0;
//             {r_out, g_out, b_out} = 0;
//         end
//     end

// endmodule