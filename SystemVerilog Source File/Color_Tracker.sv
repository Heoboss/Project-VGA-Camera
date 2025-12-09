`timescale 1ns / 1ps

module Color_Tracker(
    input  logic        clk,
    input  logic        reset,
    input  logic        v_sync,
    input  logic        we,
    input  logic [ 7:0] x_in,
    input  logic [ 6:0] y_in,
    input  logic [11:0] pixel_data,
    output logic [ 7:0] center_x,
    output logic [ 6:0] center_y,
    output logic        obj_valid 
);

    // 1. RGB444 추출
    logic [3:0] r, g, b;
    assign r = pixel_data[11:8];
    assign g = pixel_data[7:4];
    assign b = pixel_data[3:0];

    logic is_red;

    // =================================================================
    // Golden Sensitivity Settings
    // - 피부색 차단: (r > g + 4)
    // - 노이즈 차단: (g < 6)
    // =================================================================
    always_comb begin
        // 기존 조건: (r > 8) && (g < 6) && (b < 6) && (r > g + 3) && (r > b + 3)
        // 수정 조건: R과 G 차이를 4로 벌리고, 밝기 5 이상이면 인정
        if ( (r > g + 4) && (r > b + 3) && (g < 6) && (r > 5) ) 
            is_red = 1;
        else 
            is_red = 0;
    end

    // 2. 내부 변수 (무게 중심 계산용)
    logic [19:0] sum_x, sum_y;
    logic [15:0] red_pixel_count;
    logic        frame_done_flag; // VSYNC 중복 실행 방지

    // 3. 메인 로직
    always_ff @(posedge clk) begin
        if (reset) begin
            center_x        <= 80;
            center_y        <= 60;
            obj_valid       <= 1'b0;
            sum_x           <= 0;
            sum_y           <= 0;
            red_pixel_count <= 0;
            frame_done_flag <= 0;
        end else begin
            
            // VSYNC: 프레임 종료 처리
            if (v_sync) begin
                if (frame_done_flag == 0) begin
                    // 픽셀이 2개 이상일 때만 유효 (노이즈 필터)
                    if (red_pixel_count > 2) begin
                        center_x  <= sum_x / red_pixel_count;
                        center_y  <= sum_y / red_pixel_count;
                        obj_valid <= 1;
                    end else begin
                        obj_valid <= 0;
                        // 감지 안 될 때는 이전 좌표 유지 (튀는 것 방지)
                    end
                    
                    // 초기화
                    sum_x           <= 0;
                    sum_y           <= 0;
                    red_pixel_count <= 0;
                    frame_done_flag <= 1; // Lock
                end
            end else begin
                // Active Area: 데이터 수집
                frame_done_flag <= 0; // Unlock

                if (we && is_red) begin
                    sum_x <= sum_x + x_in;
                    sum_y <= sum_y + y_in;
                    red_pixel_count <= red_pixel_count + 1;
                end
            end
        end
    end
endmodule