`timescale 1ns / 1ps

module VGA_RGB_Controller (
    input logic clk,
    input logic reset,
    input logic [8:0] sw,  // sw[8]: 모드 선택 (1: 스위치, 0: 카메라)
    input logic [1:0] player_id_sw,  // 0=P1(파랑), 1=P2(빨강), 2=P3(초록), 3=P4(노랑)
    output logic v_sync,
    output logic h_sync,
    output logic [3:0] r_port,
    output logic [3:0] g_port,
    output logic [3:0] b_port,

    // OV7670 Camera Interface
    output logic       ov_xclk,
    output logic       ov_sioc,
    inout  wire        ov_siod,
    input  logic       ov_pclk,
    input  logic       ov_vsync,
    input  logic       ov_href,
    input  logic [7:0] ov_d,

    // UART Interface
    input  RsRx,
    output RsTx,

    // Buttons
    input logic btn_solo,
    input logic btn_multi
);

    // --- VGA Signals ---
    logic        DE;
    logic [ 9:0] x_pixel;
    logic [ 9:0] y_pixel;

    // --- Control Signals ---
    logic [ 7:0] ctrl_kart;  // 카메라 제어 신호
    logic [ 7:0] raw_ctrl_signal;  // 기존 로직에 의한 신호
    logic [ 7:0] ctrl_signal;  // 최종 제어 신호 (수정됨)

    // --- Game Logic Signals ---
    logic [10:0] world_kart_x;
    logic [10:0] world_kart_y;
    logic [ 2:0] kart_visual_dir;
    logic        game_over;
    logic        passed_halfway;

    reg          self_finish;
    logic [ 1:0] lap_count;

    // [아이템 3개] Game_Logic 출력용 (Flat Vector)
    logic [32:0] item_x_out;
    logic [32:0] item_y_out;
    logic [ 2:0] item_active_out;
    logic [ 3:0] tx_status_out;
    logic [ 1:0] hit_filter_idx;
    logic [ 3:0] rx_attack_type_in;

    // RX Logic 변수 (reg 선언)
    reg          remote_start_sig;
    reg   [ 7:0] rx_byte;
    logic        rx_done;
    reg   [ 2:0] rx_state_cnt;
    reg [10:0] temp_rx_x, temp_rx_y;
    reg [2:0] target_enemy_idx;
    reg is_start_pkt;
    reg [2:0] p2_dir, p3_dir, p4_dir;
    reg [3:0] rx_attack_data;

    // 상대방 정보
    reg [10:0] p2_x, p2_y, p3_x, p3_y, p4_x, p4_y;
    reg [1:0] p2_lap, p3_lap, p4_lap;
    reg p2_half, p3_half, p4_half;
    // 상대방 플레이어 ID (색상 정보)
    reg [1:0] p2_id, p3_id, p4_id;
    // 랭킹 변수 (서버 수신)
    reg [3:0] my_rank;

    // =================================================================
    // [NEW] 3-2-1 Countdown Logic
    // =================================================================
    logic [ 1:0] cd_num;  // 현재 표시할 숫자 (3, 2, 1, 0:종료)
    logic        is_countdown_mode;  // 카운트다운 진행 중 여부
    logic [26:0] cd_timer;  // 1초 타이머 (100MHz 기준 약 1억)

    // Game Mode 변경 감지 (Waiting/Title -> Playing)
    logic [ 1:0] game_mode_d;
    logic        game_start_trigger;
    logic [ 1:0] game_mode;
    logic        countdown_finished;

    logic [1:0] player_id;
    logic [1:0] plyaer_id_reg;

    assign player_id = player_id_sw;

    // ★ Player ID를 파이프라인으로 전달
    logic [1:0] player_id_reg;
    always_ff @(posedge clk) begin
        player_id_reg <= player_id;
    end

    always_ff @(posedge clk) begin
        game_mode_d <= game_mode;
    end

    assign game_start_trigger = ((game_mode_d == 0 || game_mode_d == 3) && 
                                (game_mode == 1 || game_mode == 2));

    always_ff @(posedge clk or posedge reset) begin
        if (reset) begin
            cd_num <= 0;
            cd_timer <= 0;
            is_countdown_mode <= 0;
            countdown_finished <= 0;
        end else begin
            if (game_start_trigger) begin
                is_countdown_mode <= 1;
                cd_num <= 3;
                cd_timer <= 0;
                countdown_finished <= 0;  // ★ 리셋
            end else if (is_countdown_mode) begin
                if (cd_timer == 100_000_000) begin
                    cd_timer <= 0;
                    if (cd_num == 1) begin
                        cd_num <= 0;
                        is_countdown_mode <= 0;
                        countdown_finished <= 1;  // ★ 완료 신호
                    end else begin
                        cd_num <= cd_num - 1;
                    end
                end else begin
                    cd_timer <= cd_timer + 1;
                end
            end
        end
    end

    // 제어 신호 로직 (수정됨)
    assign raw_ctrl_signal = (sw[8]) ? sw[7:0] : ctrl_kart;

    // ★ 카운트다운 중이거나 게임 오버면 움직이지 않도록
    assign ctrl_signal = (is_countdown_mode || game_over) ? 8'b0 : raw_ctrl_signal;


    // --- VGA Syncher ---
    VGA_Decoder U_VGA_Syncher (
        .clk(clk),
        .reset(reset),
        .v_sync(v_sync),
        .h_sync(h_sync),
        .DE(DE),
        .x_pixel(x_pixel),
        .y_pixel(y_pixel)
    );

    // =================================================================
    // 파이프라인 레지스터 - 타이밍 개선
    // =================================================================
    logic [9:0] x_pixel_d1, y_pixel_d1;
    logic [9:0] x_pixel_d2, y_pixel_d2;
    logic DE_d1, DE_d2;
    logic self_finish_d1, self_finish_d2;

    always_ff @(posedge clk) begin
        // Stage 1
        x_pixel_d1 <= x_pixel;
        y_pixel_d1 <= y_pixel;
        DE_d1 <= DE;
        self_finish_d1 <= self_finish;

        // Stage 2
        x_pixel_d2 <= x_pixel_d1;
        y_pixel_d2 <= y_pixel_d1;
        DE_d2 <= DE_d1;
        self_finish_d2 <= self_finish_d1;
    end

    // =================================================================
    // 1. OV7670 Camera Integrator & Upscaling Logic
    // =================================================================
    logic [14:0] cam_rd_addr;
    logic [11:0] cam_pixel_data;
    logic [ 7:0] det_x;
    logic [ 6:0] det_y;
    logic        obj_detected;

    OV7670_Integrator U_CameraSystem (
        .clk100(clk),
        .reset(reset),
        .ov7670_xclk(ov_xclk),
        .ov7670_sioc(ov_sioc),
        .ov7670_siod(ov_siod),
        .ov7670_pclk(ov_pclk),
        .ov7670_vsync(ov_vsync),
        .ov7670_href(ov_href),
        .ov7670_d(ov_d),
        .rd_addr(cam_rd_addr),
        .rd_data(cam_pixel_data),
        .ctrl_kart(ctrl_kart),
        .detected_x(det_x),
        .detected_y(det_y),
        .obj_valid_out(obj_detected)
    );

    localparam CAM_X = 470;
    localparam CAM_Y = 350;

    // 2배 확대 시 중앙 배치를 위한 새로운 파라미터
    localparam CAM_2X_X = 160;  // (640 - 320) / 2
    localparam CAM_2X_Y = 180;  // (480 - 240) / 2

    // 카메라 뷰 영역 계산 - 파이프라인 단계별 분리
    logic is_camera_fullscreen, is_camera_corner;
    logic is_camera_view_stage1, is_camera_view;

    always_ff @(posedge clk) begin
        // Stage 1: 영역 판정
        // 기존: is_camera_fullscreen <= (x_pixel < 640 && y_pixel < 480);
        // 수정: 2배 크기 (320x240)
        is_camera_fullscreen <= (x_pixel >= CAM_2X_X && x_pixel < CAM_2X_X + 320) &&
                           (y_pixel >= CAM_2X_Y && y_pixel < CAM_2X_Y + 240);

        is_camera_corner <= ((x_pixel >= CAM_X && x_pixel < CAM_X + 160) &&
                         (y_pixel >= CAM_Y && y_pixel < CAM_Y + 120));

        is_camera_view_stage1 <= self_finish ? is_camera_fullscreen : is_camera_corner;

        // Stage 2: 최종 판정
        is_camera_view <= is_camera_view_stage1;
    end

    // 곱셈 최적화: 160 = 12\8 + 32 = (x << 7) + (x << 5)
    logic [14:0] y_mult_160_stage1, y_mult_160_stage2;
    logic [7:0] y_shifted;
    logic [9:0] x_cam_offset, y_cam_offset;
    logic [9:0] x_2x_offset, y_2x_offset;  // 2배 확대용 오프셋
    logic [14:0] cam_addr_normal;
    logic [14:0] cam_addr_upscale;

    always_ff @(posedge clk) begin
        // Stage 1: 오프셋 계산
        x_cam_offset <= x_pixel - CAM_X;
        y_cam_offset <= y_pixel - CAM_Y;

        // 2배 확대용 오프셋 (화면 좌표를 카메라 좌표로 매핑)
        x_2x_offset <= x_pixel - CAM_2X_X;
        y_2x_offset <= y_pixel - CAM_2X_Y;

        // 기존: y_shifted <= y_pixel[9:2];  // 4배 다운샘플링
        // 수정: 2배만 다운샘플링
        y_shifted <= (y_2x_offset >> 1);  // 2로 나누기

        // Stage 2: 곱셈 (시프트 연산으로 최적화)
        y_mult_160_stage1 <= ({y_shifted, 7'b0} + {y_shifted, 5'b0});

        // Stage 3: 주소 계산
        y_mult_160_stage2 <= y_mult_160_stage1;
        // 기존: cam_addr_upscale <= y_mult_160_stage2 + x_pixel_d1[9:2];
        // 수정: x도 2로 나누기만
        cam_addr_upscale <= y_mult_160_stage2 + (x_2x_offset >> 1);
        cam_addr_normal <= y_cam_offset * 160 + (159 - x_cam_offset);
    end

    assign cam_rd_addr = self_finish_d2 ? cam_addr_upscale : cam_addr_normal;

    // =================================================================
    // 1.5 카메라 스파클 필터 (완주 후 금/은/동 가루 효과)
    // =================================================================
    logic [9:0] rel_cam_x, rel_cam_y;
    logic [9:0] rel_cam_x_d, rel_cam_y_d;

    // 좌표 계산 파이프라인
    always_ff @(posedge clk) begin
        // 기존: rel_cam_x <= (self_finish) ? x_pixel[9:2] : (x_pixel - CAM_X);
        // 수정: 2배 확대 시에는 1비트만 시프트
        rel_cam_x <= (self_finish) ? ((x_pixel - CAM_2X_X) >> 1) : (x_pixel - CAM_X);
        rel_cam_y <= (self_finish) ? ((y_pixel - CAM_2X_Y) >> 1) : (y_pixel - CAM_Y);

        rel_cam_x_d <= rel_cam_x;
        rel_cam_y_d <= rel_cam_y;
    end

    logic [3:0] cam_spk_r, cam_spk_g, cam_spk_b;
    logic [1:0] cam_color_sel;

    sparkle_filter #(
        .H_RES(160),
        .V_RES(120),
        .NUM_SPARKLES(12)
    ) U_CameraSparkle (
        .clk(clk),
        .reset(reset),
        .vsync(v_sync),
        .x_pixel(rel_cam_x_d),
        .y_pixel(rel_cam_y_d),
        .DE(is_camera_view && self_finish && my_rank <= 3),
        .color_sel(cam_color_sel),
        .r_in(cam_pixel_data[11:8]),
        .g_in(cam_pixel_data[7:4]),
        .b_in(cam_pixel_data[3:0]),
        .r_out(cam_spk_r),
        .g_out(cam_spk_g),
        .b_out(cam_spk_b)
    );

    // =================================================================
    // 2. Handle Marker Logic (핸들 표시)
    // =================================================================
    logic [9:0] handle_cx, handle_cy;
    logic [9:0] handle_draw_x, handle_draw_y;
    logic signed [10:0] diff_x, diff_y;
    logic is_handle_area;
    logic [7:0] handle_rom_addr;
    logic handle_pixel;

    always_ff @(posedge clk) begin
        handle_cx <= {2'b0, det_x};
        handle_cy <= {3'b0, det_y};
        handle_draw_x <= handle_cx - 8;
        handle_draw_y <= handle_cy - 8;

        // 카메라 좌표계(160x120) 내에서의 상대 위치 계산
        diff_x <= $signed({1'b0, rel_cam_x_d}) - $signed({1'b0, handle_draw_x});
        diff_y <= $signed({1'b0, rel_cam_y_d}) - $signed({1'b0, handle_draw_y});

        // 핸들 영역 판별 (카메라 뷰 내부 + 물체 감지됨 + 핸들 박스 내부)
        is_handle_area <= is_camera_view && obj_detected &&
                          (diff_x >= 0 && diff_x < 16) && (diff_y >= 0 && diff_y < 16);

        handle_rom_addr <= diff_y[3:0] * 16 + diff_x[3:0];
    end

    HandleROM U_HandleROM (
        .clk (clk),
        .addr(handle_rom_addr),
        .data(handle_pixel)
    );

    // =================================================================
    // 4. Game Logic & UART
    // =================================================================
    reg tx_start;
    wire tx_busy;
    reg [7:0] tx_byte;
    reg [4:0] tx_state;

    uart_tx U_TX (
        .clk(clk),
        .reset(reset),
        .tx_start(tx_start),
        .tx_data(tx_byte),
        .tx(RsTx),
        .tx_busy(tx_busy)
    );

    reg v_sync_d;
    always_ff @(posedge clk) v_sync_d <= v_sync;
    wire frame_tick;
    assign frame_tick = v_sync && !v_sync_d;

    always_ff @(posedge clk or posedge reset) begin
        if (reset) self_finish <= 1'b0;
        else if (game_over) self_finish <= 1'b1;
    end

    // TX FSM
    always_ff @(posedge clk) begin
        if (reset) begin
            tx_state <= 0;
            tx_start <= 0;
            tx_byte  <= 0;
        end else begin
            // 기본값 설정
            tx_start <= 0;

            case (tx_state)
                0: begin
                    if (frame_tick) tx_state <= 1;
                end
                1:
                if (!tx_busy) begin
                    tx_byte  <= 8'hAA;
                    tx_start <= 1;
                    tx_state <= 2;
                end
                2: tx_state <= 3;
                3:
                if (!tx_busy) begin
                    tx_byte  <= {5'b0, world_kart_x[10:8]};
                    tx_start <= 1;
                    tx_state <= 4;
                end
                4: tx_state <= 5;
                5:
                if (!tx_busy) begin
                    tx_byte  <= world_kart_x[7:0];
                    tx_start <= 1;
                    tx_state <= 6;
                end
                6: tx_state <= 7;
                7:
                if (!tx_busy) begin
                    tx_byte  <= {5'b0, world_kart_y[10:8]};
                    tx_start <= 1;
                    tx_state <= 8;
                end
                8: tx_state <= 9;
                9:
                if (!tx_busy) begin
                    tx_byte  <= world_kart_y[7:0];
                    tx_start <= 1;
                    tx_state <= 10;
                end
                10: tx_state <= 11;
                // Lap, Halfway, Dir 전송
                11:
                if (!tx_busy) begin
                    tx_byte <= {
                        lap_count, passed_halfway, player_id_reg, kart_visual_dir
                    };
                    tx_start <= 1;
                    tx_state <= 12;
                end
                12: tx_state <= 13;
                13:
                if (!tx_busy) begin
                    tx_byte  <= {4'b0, tx_status_out};
                    tx_start <= 1;
                    tx_state <= 14;
                end
                14: tx_state <= 15;
                15: if (!tx_busy) tx_state <= 0;
                default: tx_state <= 0;
            endcase
        end
    end

    uart_rx U_RX (
        .clk(clk),
        .reset(reset),
        .rx(RsRx),
        .rx_data(rx_byte),
        .rx_done(rx_done)
    );

    // RX FSM
    always_ff @(posedge clk) begin
        if (reset) begin
            rx_state_cnt <= 0;
            p2_x <= 2000;
            p2_y <= 2000;
            p3_x <= 2000;
            p3_y <= 2000;
            p4_x <= 2000;
            p4_y <= 2000;
            p2_lap <= 0;
            p3_lap <= 0;
            p4_lap <= 0;
            remote_start_sig <= 0;
            rx_attack_data <= 0;
            my_rank <= 1;
        end else begin
            remote_start_sig <= 0;
            rx_attack_data   <= 0;
            if (rx_done) begin
                case (rx_state_cnt)
                    0: begin
                        is_start_pkt <= 0;
                        if (rx_byte == 8'hB1) begin
                            target_enemy_idx <= 1;
                            rx_state_cnt <= 1;
                        end else if (rx_byte == 8'hB2) begin
                            target_enemy_idx <= 2;
                            rx_state_cnt <= 1;
                        end else if (rx_byte == 8'hB3) begin
                            target_enemy_idx <= 3;
                            rx_state_cnt <= 1;
                        end else if (rx_byte == 8'h55) begin
                            is_start_pkt <= 1;
                            rx_state_cnt <= 1;
                            target_enemy_idx <= 0;
                        end else if (rx_byte == 8'hC0) rx_state_cnt <= 7;
                        else rx_state_cnt <= 0;
                    end
                    1: begin
                        if (!is_start_pkt) temp_rx_x[10:8] <= rx_byte[2:0];
                        rx_state_cnt <= 2;
                    end
                    2: begin
                        if (!is_start_pkt) temp_rx_x[7:0] <= rx_byte;
                        rx_state_cnt <= 3;
                    end
                    3: begin
                        if (!is_start_pkt) temp_rx_y[10:8] <= rx_byte[2:0];
                        rx_state_cnt <= 4;
                    end
                    4: begin
                        if (!is_start_pkt) temp_rx_y[7:0] <= rx_byte;
                        rx_state_cnt <= 5;
                    end
                    5: begin
                        if (is_start_pkt) remote_start_sig <= 1;
                        else begin
                            case (target_enemy_idx)
                                1: begin
                                    p2_x <= temp_rx_x;
                                    p2_y <= temp_rx_y;
                                    p2_dir <= rx_byte[2:0];
                                    p2_id  <= rx_byte[4:3];
                                    p2_lap <= rx_byte[7:6];
                                    p2_half <= rx_byte[5];
                                end
                                2: begin
                                    p3_x <= temp_rx_x;
                                    p3_y <= temp_rx_y;
                                    p3_dir <= rx_byte[2:0];
                                    p3_id  <= rx_byte[4:3];
                                    p3_lap <= rx_byte[7:6];
                                    p3_half <= rx_byte[5];
                                end
                                3: begin
                                    p4_x <= temp_rx_x;
                                    p4_y <= temp_rx_y;
                                    p4_dir <= rx_byte[2:0];
                                    p4_id  <= rx_byte[4:3];
                                    p4_lap <= rx_byte[7:6];
                                    p4_half <= rx_byte[5];
                                end
                            endcase
                        end
                        rx_state_cnt <= 6;
                    end
                    6: begin
                        if (!is_start_pkt) rx_attack_data <= rx_byte[3:0];
                        rx_state_cnt <= 0;
                    end
                    7: begin
                        if (rx_byte >= 1 && rx_byte <= 4)
                            my_rank <= rx_byte[3:0];
                        rx_state_cnt <= 0;
                    end
                    default: rx_state_cnt <= 0;
                endcase
            end
        end
    end
    assign rx_attack_type_in = rx_attack_data;

    // Game_Logic
    Game_Logic U_GameLogic (
        .clk(clk),
        .reset(reset),
        .v_sync(v_sync),
        .sw_input(ctrl_signal),
        .game_mode(game_mode),
        .world_x(world_kart_x),
        .world_y(world_kart_y),
        .kart_dir_idx(kart_visual_dir),
        .game_over(game_over),
        .lap_count(lap_count),
        .passed_halfway_out(passed_halfway),
        .rx_attack_type(rx_attack_type_in),
        .tx_status_out(tx_status_out),
        .hit_filter_idx(hit_filter_idx),
        .item_active_out(item_active_out),
        .item_x_out(item_x_out),
        .item_y_out(item_y_out)
    );

    // =================================================================
    // 5. Renderers
    // =================================================================
    logic [12:0] kart_addr;
    logic [11:0] kart_data;
    KartROM U_KartROM (
        .clk (clk),
        .addr(kart_addr),
        .data(kart_data)
    );

    logic [10:0] cam_x, cam_y;
    assign cam_x = world_kart_x - 320;
    assign cam_y = world_kart_y - 240;

    logic [3:0] k_r, k_g, k_b;
    logic is_kart;
    Kart_Renderer U_KartRender (
        .clk(clk),
        .DE(DE),
        .x_pixel(x_pixel),
        .y_pixel(y_pixel),
        .kart_x(10'd304),
        .kart_y(10'd224),
        .kart_dir(kart_visual_dir),
        .rom_addr(kart_addr),
        .rom_data(kart_data),
        .r_out(k_r),
        .g_out(k_g),
        .b_out(k_b),
        .is_kart_pixel(is_kart)
    );

    logic [12:0] p2_rom_addr, p3_rom_addr, p4_rom_addr;
    logic [11:0] p2_rom_data, p3_rom_data, p4_rom_data;
    logic [3:0] p2_r, p2_g, p2_b, p3_r, p3_g, p3_b, p4_r, p4_g, p4_b;
    logic is_p2, is_p3, is_p4;

    KartROM U_KartROM_P2 (
        .clk (clk),
        .addr(p2_rom_addr),
        .data(p2_rom_data)
    );
    Enemy_Renderer U_Enemy_P2 (
        .clk(clk),
        .DE(DE),
        .x_pixel(x_pixel),
        .y_pixel(y_pixel),
        .my_world_x(world_kart_x),
        .my_world_y(world_kart_y),
        .enemy_world_x(p2_x),
        .enemy_world_y(p2_y),
        .enemy_dir(p2_dir),
        .rom_addr(p2_rom_addr),
        .rom_data(p2_rom_data),
        .r_out(p2_r),
        .g_out(p2_g),
        .b_out(p2_b),
        .is_enemy_pixel(is_p2)
    );

    KartROM U_KartROM_P3 (
        .clk (clk),
        .addr(p3_rom_addr),
        .data(p3_rom_data)
    );
    Enemy_Renderer U_Enemy_P3 (
        .clk(clk),
        .DE(DE),
        .x_pixel(x_pixel),
        .y_pixel(y_pixel),
        .my_world_x(world_kart_x),
        .my_world_y(world_kart_y),
        .enemy_world_x(p3_x),
        .enemy_world_y(p3_y),
        .enemy_dir(p3_dir),
        .rom_addr(p3_rom_addr),
        .rom_data(p3_rom_data),
        .r_out(p3_r),
        .g_out(p3_g),
        .b_out(p3_b),
        .is_enemy_pixel(is_p3)
    );

    KartROM U_KartROM_P4 (
        .clk (clk),
        .addr(p4_rom_addr),
        .data(p4_rom_data)
    );
    Enemy_Renderer U_Enemy_P4 (
        .clk(clk),
        .DE(DE),
        .x_pixel(x_pixel),
        .y_pixel(y_pixel),
        .my_world_x(world_kart_x),
        .my_world_y(world_kart_y),
        .enemy_world_x(p4_x),
        .enemy_world_y(p4_y),
        .enemy_dir(p4_dir),
        .rom_addr(p4_rom_addr),
        .rom_data(p4_rom_data),
        .r_out(p4_r),
        .g_out(p4_g),
        .b_out(p4_b),
        .is_enemy_pixel(is_p4)
    );

    logic [3:0] i_r, i_g, i_b;
    logic is_item;
    Item_Renderer U_Item (
        .clk(clk),
        .DE(DE),
        .x_pixel(x_pixel),
        .y_pixel(y_pixel),
        .player_x(world_kart_x),
        .player_y(world_kart_y),
        .item_x_flat(item_x_out),
        .item_y_flat(item_y_out),
        .item_active(item_active_out),
        .r_out(i_r),
        .g_out(i_g),
        .b_out(i_b),
        .is_item_pixel(is_item)
    );

    logic [3:0]
        m_r,
        m_g,
        m_b,
        l_r,
        l_g,
        l_b,
        logo_r,
        logo_g,
        logo_b,
        ui_r,
        ui_g,
        ui_b,
        bg_r,
        bg_g,
        bg_b,
        g_r,
        g_g,
        g_b;

    logic is_minimap, is_lap, is_logo, is_ui, is_goal;
    logic [5:0] t_min, t_sec;

    Minimap_Renderer U_MiniMap (
        .clk(clk),
        .DE(DE),
        .x_pixel(x_pixel),
        .y_pixel(y_pixel),
        .p1_x(world_kart_x),
        .p1_y(world_kart_y),
        .p2_x(p2_x),
        .p2_y(p2_y),
        .p3_x(p3_x),
        .p3_y(p3_y),
        .p4_x(p4_x),
        .p4_y(p4_y),
        .item_x_flat(item_x_out),
        .item_y_flat(item_y_out),
        .item_active(item_active_out),
        .r_out(m_r),
        .g_out(m_g),
        .b_out(m_b),
        .is_minimap_pixel(is_minimap)
    );

    Lap_Renderer U_Lap (
        .clk(clk),
        .DE(DE),
        .x_pixel(x_pixel),
        .y_pixel(y_pixel),
        .lap_count(lap_count),
        .r_out(l_r),
        .g_out(l_g),
        .b_out(l_b),
        .is_lap_pixel(is_lap)
    );

    Goal_Renderer U_Goal (
        .clk(clk),
        .DE(DE),
        .x_pixel(x_pixel),
        .y_pixel(y_pixel),
        .game_over(game_over),
        .r_out(g_r),
        .g_out(g_g),
        .b_out(g_b),
        .is_goal_pixel(is_goal)
    );

    Title_Renderer U_Title (
        .clk(clk),
        .x_pixel(x_pixel),
        .y_pixel(y_pixel),
        .r_out(logo_r),
        .g_out(logo_g),
        .b_out(logo_b),
        .is_logo_pixel(is_logo)
    );

    Game_Manager U_GM (
        .clk(clk),
        .reset(reset),
        .btn_solo(btn_solo),
        .btn_multi(btn_multi),
        .remote_start(remote_start_sig),
        .game_over(game_over),
        .countdown_active(is_countdown_mode), 
        .game_mode(game_mode),
        .timer_min(t_min),
        .timer_sec(t_sec)
    );

    UI_Renderer U_UI_R (
        .clk(clk),
        .x_pixel(x_pixel),
        .y_pixel(y_pixel),
        .game_mode(game_mode),
        .min(t_min),
        .sec(t_sec),
        .ui_r(ui_r),
        .ui_g(ui_g),
        .ui_b(ui_b),
        .is_ui_pixel(is_ui)
    );

    logic [11:0] map_addr;
    logic [ 3:0] map_tile_id;
    logic [13:0] tile_rom_addr;
    logic [11:0] tile_rom_data;

    MapROM U_MapROM (
        .clk(clk),
        .addr(map_addr),
        .tile_id(map_tile_id)
    );

    TileSetROM U_TileSetROM (
        .clk (clk),
        .addr(tile_rom_addr),
        .data(tile_rom_data)
    );

    Background_Renderer U_BG (
        .clk(clk),
        .DE(DE),
        .x_pixel(x_pixel),
        .y_pixel(y_pixel),
        .map_addr(map_addr),
        .map_tile_id(map_tile_id),
        .tile_rom_addr(tile_rom_addr),
        .tile_rom_data(tile_rom_data),
        .r_out(bg_r),
        .g_out(bg_g),
        .b_out(bg_b),
        .cam_x(cam_x),
        .cam_y(cam_y)
    );

    logic [3:0] rank_r, rank_g, rank_b;
    logic is_rank;
    Rank_Renderer U_Rank_Display (
        .clk(clk),
        .reset(reset),
        .v_sync(v_sync),
        .DE(DE),
        .x_pixel(x_pixel),
        .y_pixel(y_pixel),
        .rank(my_rank),
        .r_out(rank_r),
        .g_out(rank_g),
        .b_out(rank_b),
        .is_active(is_rank)
    );

    // 카메라 스파클 색상 선택 로직
    always_comb begin
        if (self_finish && my_rank <= 3) begin
            case (my_rank)
                4'd1: cam_color_sel = 2'd0;  // Gold
                4'd2: cam_color_sel = 2'd1;  // Silver
                4'd3: cam_color_sel = 2'd2;  // Bronze
                default: cam_color_sel = 2'd0;
            endcase
        end else begin
            cam_color_sel = 2'd0;
        end
    end

    logic [3:0] cd_r, cd_g, cd_b;
    logic is_cd_pixel;

    CountDown_Renderer U_CountDown (
        .clk(clk),
        .x_pixel(x_pixel),
        .y_pixel(y_pixel),
        .current_num(cd_num),  // 3,2,1 값을 전달
        .r_out(cd_r),
        .g_out(cd_g),
        .b_out(cd_b),
        .is_active(is_cd_pixel)
    );

    // =================================================================
    // 6. Final Mixer - 추가 파이프라인 단계
    // =================================================================

    // Stage 0: Renderer 출력 레지스터
    logic [3:0] bg_r_reg, bg_g_reg, bg_b_reg;
    logic [3:0] k_r_reg, k_g_reg, k_b_reg;
    logic [3:0] p2_r_reg, p2_g_reg, p2_b_reg;
    logic [3:0] p3_r_reg, p3_g_reg, p3_b_reg;
    logic [3:0] p4_r_reg, p4_g_reg, p4_b_reg;
    logic [3:0] i_r_reg, i_g_reg, i_b_reg;
    logic [3:0] m_r_reg, m_g_reg, m_b_reg;
    logic [3:0] l_r_reg, l_g_reg, l_b_reg;
    logic [3:0] g_r_reg, g_g_reg, g_b_reg;
    logic [3:0] ui_r_reg, ui_g_reg, ui_b_reg;
    logic [3:0] rank_r_reg, rank_g_reg, rank_b_reg;
    logic [3:0] logo_r_reg, logo_g_reg, logo_b_reg;

    logic is_kart_reg, is_p2_reg, is_p3_reg, is_p4_reg;
    logic is_item_reg, is_minimap_reg, is_lap_reg, is_goal_reg;
    logic is_ui_reg, is_rank_reg, is_logo_reg;
    logic is_handle_area_reg, handle_pixel_reg;
    logic is_camera_view_reg;
    logic [1:0] game_mode_reg;
    logic [1:0] p2_id_reg, p3_id_reg, p4_id_reg;
    logic DE_stage0;
    logic [3:0] cd_r_reg, cd_g_reg, cd_b_reg;
    logic is_cd_pixel_reg;

    always_ff @(posedge clk) begin
        // Renderer 출력 레지스터
        bg_r_reg <= bg_r;
        bg_g_reg <= bg_g;
        bg_b_reg <= bg_b;
        k_r_reg <= k_r;
        k_g_reg <= k_g;
        k_b_reg <= k_b;
        p2_r_reg <= p2_r;
        p2_g_reg <= p2_g;
        p2_b_reg <= p2_b;
        p3_r_reg <= p3_r;
        p3_g_reg <= p3_g;
        p3_b_reg <= p3_b;
        p4_r_reg <= p4_r;
        p4_g_reg <= p4_g;
        p4_b_reg <= p4_b;
        p2_id_reg <= p2_id;
        p3_id_reg <= p3_id;
        p4_id_reg <= p4_id;
        i_r_reg <= i_r;
        i_g_reg <= i_g;
        i_b_reg <= i_b;
        m_r_reg <= m_r;
        m_g_reg <= m_g;
        m_b_reg <= m_b;
        l_r_reg <= l_r;
        l_g_reg <= l_g;
        l_b_reg <= l_b;
        g_r_reg <= g_r;
        g_g_reg <= g_g;
        g_b_reg <= g_b;
        ui_r_reg <= ui_r;
        ui_g_reg <= ui_g;
        ui_b_reg <= ui_b;
        rank_r_reg <= rank_r;
        rank_g_reg <= rank_g;
        rank_b_reg <= rank_b;
        logo_r_reg <= logo_r;
        logo_g_reg <= logo_g;
        logo_b_reg <= logo_b;

        // Control 신호 레지스터
        is_kart_reg <= is_kart;
        is_p2_reg <= is_p2;
        is_p3_reg <= is_p3;
        is_p4_reg <= is_p4;
        is_item_reg <= is_item;
        is_minimap_reg <= is_minimap;
        is_lap_reg <= is_lap;
        is_goal_reg <= is_goal;
        is_ui_reg <= is_ui;
        is_rank_reg <= is_rank;
        is_logo_reg <= is_logo;
        is_handle_area_reg <= is_handle_area;
        handle_pixel_reg <= handle_pixel;
        is_camera_view_reg <= is_camera_view;
        game_mode_reg <= game_mode;
        DE_stage0 <= DE;
        cd_r_reg <= cd_r;
        cd_g_reg <= cd_g;
        cd_b_reg <= cd_b;
        is_cd_pixel_reg <= is_cd_pixel;
    end

    
    // Stage 1: 레이어 선택 (조합 논리) - Player ID 색상 적용
    logic [3:0] base_world_r, base_world_g, base_world_b;
    logic [3:0] base_cam_r, base_cam_g, base_cam_b;
    
    // 본인 카트 색상 변환 함수
    function automatic logic [11:0] apply_player_color(
        input logic [3:0] r_in,
        input logic [3:0] g_in,
        input logic [3:0] b_in,
        input logic [1:0] pid
    );
        logic [3:0] r_out, g_out, b_out;
        logic [3:0] temp_r, temp_g;
        
        case (pid)
            2'd0: begin  // P1 - 파란색 (원본 유지)
                r_out = r_in;
                g_out = g_in;
                b_out = b_in;
            end
            2'd1: begin  // P2 - 빨간색 (RGB → BRG)
                r_out = b_in;  // B → R
                g_out = (r_in >> 1) + (g_in >> 1);  // (R+G)/2 → G
                b_out = r_in >> 1;  // R → B (약하게)
            end
            2'd2: begin  // P3 - 초록색 (RGB → RBG → GRB)
                r_out = g_in >> 1;  // G → R (약하게)
                g_out = b_in;       // B → G
                b_out = r_in >> 1;  // R → B (약하게)
            end
            2'd3: begin  // P4 - 노란색 (R+G 강화, B 약화)
                temp_r = (r_in > b_in) ? r_in : b_in;
                temp_g = (g_in > b_in) ? g_in : b_in;
                r_out = temp_r;
                g_out = temp_g;
                b_out = b_in >> 2;
            end
        endcase
        
        return {r_out, g_out, b_out};
    endfunction
    
    always_comb begin
        base_world_r = 0;
        base_world_g = 0;
        base_world_b = 0;
        base_cam_r   = 0;
        base_cam_g   = 0;
        base_cam_b   = 0;
    
        if (!DE_stage0) begin
            {base_world_r, base_world_g, base_world_b} = 0;
            {base_cam_r, base_cam_g, base_cam_b} = 0;
        end else begin
            // 카운트다운 (최우선)
            if (is_cd_pixel_reg && game_mode_reg != 0 && game_mode_reg != 3) begin
                {base_world_r, base_world_g, base_world_b} = {cd_r_reg, cd_g_reg, cd_b_reg};
            end 
            
            // Title 화면
            else if (game_mode_reg == 0) begin
                if (is_logo_reg)
                    {base_world_r, base_world_g, base_world_b} = {logo_r_reg, logo_g_reg, logo_b_reg};
                else if (is_ui_reg)
                    {base_world_r, base_world_g, base_world_b} = {ui_r_reg, ui_g_reg, ui_b_reg};
                else 
                    {base_world_r, base_world_g, base_world_b} = 12'h003;
            end 
            
            // Waiting 상태 - Player ID에 따른 색상 적용
            else if (game_mode_reg == 3) begin
                if (is_ui_reg)
                    {base_world_r, base_world_g, base_world_b} = {ui_r_reg, ui_g_reg, ui_b_reg};
                else if (is_minimap_reg)
                    {base_world_r, base_world_g, base_world_b} = {m_r_reg, m_g_reg, m_b_reg};
                else if (is_camera_view_reg)
                    {base_cam_r, base_cam_g, base_cam_b} = cam_pixel_data;
                else if (is_kart_reg) begin
                    // Waiting 상태에서도 Player ID 색상 적용
                    {base_world_r, base_world_g, base_world_b} = 
                        apply_player_color(k_r_reg, k_g_reg, k_b_reg, player_id_reg);
                end
                else
                    {base_world_r, base_world_g, base_world_b} = {bg_r_reg, bg_g_reg, bg_b_reg};
            end 
            
            // Game Mode (Solo/Multi)
            else begin
                // UI 레이어
                if (is_ui_reg)
                    {base_world_r, base_world_g, base_world_b} = {ui_r_reg, ui_g_reg, ui_b_reg};
                
                // 랭킹 표시
                else if (is_rank_reg && game_mode_reg == 2)
                    {base_world_r, base_world_g, base_world_b} = {rank_r_reg, rank_g_reg, rank_b_reg};
                
                // Goal 화면
                else if (is_goal_reg)
                    {base_world_r, base_world_g, base_world_b} = {g_r_reg, g_g_reg, g_b_reg};
                
                // Lap 표시
                else if (is_lap_reg)
                    {base_world_r, base_world_g, base_world_b} = {l_r_reg, l_g_reg, l_b_reg};
                
                // 미니맵
                else if (is_minimap_reg)
                    {base_world_r, base_world_g, base_world_b} = {m_r_reg, m_g_reg, m_b_reg};
    
                // 핸들 마커 (노란색)
                else if (is_handle_area_reg && handle_pixel_reg)
                    {base_cam_r, base_cam_g, base_cam_b} = 12'hFF0;
                
                // 카메라 뷰
                else if (is_camera_view_reg)
                    {base_cam_r, base_cam_g, base_cam_b} = cam_pixel_data;
                
                // 아이템
                else if (is_item_reg)
                    {base_world_r, base_world_g, base_world_b} = {i_r_reg, i_g_reg, i_b_reg};
                
                else if (is_p2_reg && game_mode_reg == 2) begin
                    {base_world_r, base_world_g, base_world_b} = 
                        apply_player_color(p2_r_reg, p2_g_reg, p2_b_reg, p2_id_reg);
                end
                
                
                else if (is_p3_reg && game_mode_reg == 2) begin
                    {base_world_r, base_world_g, base_world_b} = 
                        apply_player_color(p3_r_reg, p3_g_reg, p3_b_reg, p3_id_reg);
                end
                
             
                else if (is_p4_reg && game_mode_reg == 2) begin
                    {base_world_r, base_world_g, base_world_b} = 
                        apply_player_color(p4_r_reg, p4_g_reg, p4_b_reg, p4_id_reg);
                end
                
         
                else if (is_kart_reg) begin
                    {base_world_r, base_world_g, base_world_b} = 
                        apply_player_color(k_r_reg, k_g_reg, k_b_reg, player_id_reg);
                end
                
         
                else
                    {base_world_r, base_world_g, base_world_b} = {bg_r_reg, bg_g_reg, bg_b_reg};
            end
        end
    end
    // Stage 2: Register Layer Selection Result
    logic [3:0] base_world_r_reg, base_world_g_reg, base_world_b_reg;
    logic [3:0] base_cam_r_reg, base_cam_g_reg, base_cam_b_reg;
    logic DE_layer;
    logic [1:0] hit_filter_idx_reg;
    logic self_finish_layer;
    logic [3:0] my_rank_layer;
    logic is_camera_view_layer;
    logic [1:0] game_mode_layer;

    always_ff @(posedge clk) begin
        base_world_r_reg <= base_world_r;
        base_world_g_reg <= base_world_g;
        base_world_b_reg <= base_world_b;
        base_cam_r_reg <= base_cam_r;
        base_cam_g_reg <= base_cam_g;
        base_cam_b_reg <= base_cam_b;

        DE_layer <= DE_stage0;
        hit_filter_idx_reg <= hit_filter_idx;
        self_finish_layer <= self_finish;
        my_rank_layer <= my_rank;
        is_camera_view_layer <= is_camera_view_reg;
        game_mode_layer <= game_mode_reg;
    end

    // Stage 3: Apply Filters (Combinational with registered inputs)
    logic [3:0] world_r_f, world_g_f, world_b_f;
    logic [3:0] cam_r_f, cam_g_f, cam_b_f;

    always_comb begin
        world_r_f = base_world_r_reg;
        world_g_f = base_world_g_reg;
        world_b_f = base_world_b_reg;
        cam_r_f   = base_cam_r_reg;
        cam_g_f   = base_cam_g_reg;
        cam_b_f   = base_cam_b_reg;

        if (game_mode_layer != 0 && game_mode_layer != 3) begin
            if (!self_finish_layer) begin
                case (hit_filter_idx_reg)
                    2'd1: begin  // 번개
                        world_r_f = (base_world_r_reg + 2 > 4'hF) ? 4'hF : base_world_r_reg + 2;
                        world_g_f = (base_world_g_reg + 2 > 4'hF) ? 4'hF : base_world_g_reg + 2;
                        world_b_f = (base_world_b_reg >> 1) + 1;
                        cam_r_f = 4'hF;
                        cam_g_f = 4'hF;
                        cam_b_f = base_cam_b_reg >> 1;
                    end
                    2'd2: begin  // 얼음
                        world_r_f = base_world_r_reg >> 1;
                        world_g_f = (base_world_g_reg + 1) >> 1;
                        world_b_f = (base_world_b_reg + 3 > 4'hF) ? 4'hF : base_world_b_reg + 3;
                        cam_r_f = base_cam_r_reg >> 2;
                        cam_g_f = base_cam_g_reg >> 1;
                        cam_b_f = 4'hF;
                    end
                    2'd3: begin  // 악마
                        world_r_f = (base_world_r_reg + 2 > 4'hF) ? 4'hF : base_world_r_reg + 2;
                        world_g_f = base_world_g_reg >> 2;
                        world_b_f = (base_world_b_reg + 2 > 4'hF) ? 4'hF : base_world_b_reg + 2;
                        cam_r_f = (base_cam_r_reg + 4 > 4'hF) ? 4'hF : base_cam_r_reg + 4;
                        cam_g_f = base_cam_g_reg >> 3;
                        cam_b_f = (base_cam_b_reg + 4 > 4'hF) ? 4'hF : base_cam_b_reg + 4;
                    end
                    default: ;
                endcase
            end else begin
                if (my_rank_layer <= 3) begin
                    cam_r_f = cam_spk_r;
                    cam_g_f = cam_spk_g;
                    cam_b_f = cam_spk_b;
                end
            end
        end
    end

    // Stage 4: Final Output Register
    logic [3:0] final_r, final_g, final_b;
    always_ff @(posedge clk) begin
        if (!DE_layer) begin
            final_r <= 0;
            final_g <= 0;
            final_b <= 0;
        end 
    else if (is_camera_view_layer && (cam_r_f != 0 || cam_g_f != 0 || cam_b_f != 0)) begin
            final_r <= cam_r_f;
            final_g <= cam_g_f;
            final_b <= cam_b_f;
        end else begin
            final_r <= world_r_f;
            final_g <= world_g_f;
            final_b <= world_b_f;
        end
    end

    assign r_port = final_r;
    assign g_port = final_g;
    assign b_port = final_b;

endmodule
