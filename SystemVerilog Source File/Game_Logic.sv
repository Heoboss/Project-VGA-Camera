`timescale 1ns / 1ps

module Game_Logic (
    input logic clk,
    input logic reset,
    input logic v_sync,
    input logic [7:0] sw_input,
    input logic [1:0] game_mode,  // 0=Title, 1=Solo, 2=Multi, 3=Wait

    // 기본 게임 정보 출력
    output logic [10:0] world_x,
    output logic [10:0] world_y,
    output logic [ 2:0] kart_dir_idx,
    output logic        game_over,
    output logic [ 1:0] lap_count,
    output logic        passed_halfway_out,

    // 통신 포트
    input  logic [3:0] rx_attack_type,
    output logic [3:0] tx_status_out,
    output logic [1:0] hit_filter_idx,

    // 아이템 3개 정보 출력 (Flat Vector)
    output logic [ 2:0] item_active_out,
    output logic [32:0] item_x_out,
    output logic [32:0] item_y_out
);
    localparam SPEED = 3;

    // ==========================================
    // [아이템 3개 좌표 설정]
    // ==========================================
    logic [10:0] item_x[0:2];
    logic [10:0] item_y[0:2];
    logic [2:0] item_active;
    logic [9:0] item_respawn_timer[0:2];

    // 1번 (Item 0): 하단 직선 (75% 지점)
    assign item_x[0] = 11'd300;
    assign item_y[0] = 11'd1000;

    // 2번 (Item 1): 우측 구간 (1850, 1000)
    assign item_x[1] = 11'd1850;
    assign item_y[1] = 11'd1000;

    // 3번 (Item 2): 상단 직선 (1000, 350)
    assign item_x[2] = 11'd1000;
    assign item_y[2] = 11'd350;

    // 출력 포트 연결
    assign item_x_out = {item_x[2], item_x[1], item_x[0]};
    assign item_y_out = {item_y[2], item_y[1], item_y[0]};
    assign item_active_out = item_active;

    // ==========================================
    // 2. 내부 변수
    // ==========================================
    logic [10:0] next_x, next_y;
    logic [11:0] check_addr;
    logic [ 3:0] check_tile_id;

    logic [ 9:0] stun_timer;
    logic [ 9:0] cooldown_timer;
    logic [ 9:0] start_safety_timer;
    logic [ 5:0] tx_timer;

    logic        passed_halfway;
    logic [ 3:0] current_hit_type;
    logic [ 3:0] rx_attack_type_d;

    logic [ 1:0] item_idx;
    logic [ 3:0] item_hold;

    logic [ 3:0] speed_cur;
    logic [ 7:0] sw_eff;

    typedef enum logic [1:0] {
        IDLE,
        CALC,
        CHECK,
        UPDATE
    } state_t;
    state_t       state;

    logic   [2:0] target_dir;
    logic         is_moving;
    logic v_sync_d, frame_tick;

    // 게임 시작 여부 체크
    logic game_started;
    assign game_started = (game_mode == 2'd1 || game_mode == 2'd2); // Solo 또는 Multi 게임 중

    // 유효 입력 (게임 시작 전에는 입력 무시)
    logic [7:0] effective_input;
    always_comb begin
        if (game_started) begin
            effective_input = sw_input;  // 정상 입력
        end else begin
            effective_input = 8'h00;  // 입력 무시 (중립 상태)
        end
    end

    assign passed_halfway_out = passed_halfway;

    MapROM U_PhysicsMap (
        .clk(clk),
        .addr(check_addr),
        .tile_id(check_tile_id)
    );

    always_ff @(posedge clk) begin
        v_sync_d <= v_sync;
        if (reset) rx_attack_type_d <= 4'd0;
        else rx_attack_type_d <= rx_attack_type;
    end

    assign frame_tick = v_sync && !v_sync_d;
    assign hit_filter_idx = (stun_timer > 0) ? current_hit_type[1:0] : 2'd0;

    // 아이템 효과별 이동 파라미터 변조 (effective_input 사용)
    always_comb begin
        speed_cur = SPEED;
        sw_eff = effective_input;  // sw_input → effective_input

        if (stun_timer > 0) begin
            case (current_hit_type)
                4'd1: begin  // 번개: 멈춤
                    speed_cur = 4'd0;
                    sw_eff    = 8'b0;
                end
                4'd2: begin  // 얼음: 속도 감소
                    speed_cur = 4'd1;
                    sw_eff    = effective_input; 
                end
                4'd3: begin  // 악마: 키 반전
                    speed_cur = SPEED;
                    sw_eff[0] = effective_input[4];
                    sw_eff[4] = effective_input[0];  // 상하 반전
                    sw_eff[2] = effective_input[6];
                    sw_eff[6] = effective_input[2];  // 좌우 반전
                    sw_eff[1] = effective_input[5];
                    sw_eff[5] = effective_input[1];  // 대각선 반전
                    sw_eff[3] = effective_input[7];
                    sw_eff[7] = effective_input[3];
                end
                default: begin
                    speed_cur = SPEED;
                    sw_eff    = effective_input;
                end
            endcase
        end
    end

    integer i;

    // ==========================================
    // 3. 메인 로직
    // ==========================================
    always_ff @(posedge clk or posedge reset) begin
        if (reset) begin
            world_x <= 928;
            world_y <= 1728;
            kart_dir_idx <= 3'd0;
            lap_count <= 0;
            game_over <= 0;
            passed_halfway <= 0;
            state <= IDLE;

            cooldown_timer <= 0;
            stun_timer <= 0;
            start_safety_timer <= 180;
            tx_timer <= 0;

            tx_status_out <= 0;
            item_hold <= 0;
            current_hit_type <= 0;
            item_idx <= 0;

            item_active <= 3'b111;
            item_respawn_timer[0] <= 0;
            item_respawn_timer[1] <= 0;
            item_respawn_timer[2] <= 0;

        end else begin

            if (frame_tick) begin
                if (cooldown_timer > 0) cooldown_timer <= cooldown_timer - 1;

                if (stun_timer > 0) stun_timer <= stun_timer - 1;
                else current_hit_type <= 0;

                if (start_safety_timer > 0)
                    start_safety_timer <= start_safety_timer - 1;

                if (tx_timer > 0) tx_timer <= tx_timer - 1;
                else item_hold <= 0;

                // 아이템 리스폰
                for (i = 0; i < 3; i = i + 1) begin
                    if (!item_active[i]) begin
                        if (item_respawn_timer[i] > 0)
                            item_respawn_timer[i] <= item_respawn_timer[i] - 1;
                        else item_active[i] <= 1;
                    end
                end
            end

            // 피격 처리 (게임 시작 후에만)
            if (game_started && 
                (rx_attack_type >= 1 && rx_attack_type <= 3) && 
                (rx_attack_type_d == 0) && start_safety_timer == 0) begin
                stun_timer <= 120;
                current_hit_type <= rx_attack_type;
            end

            // 아이템 획득 체크 (게임 시작 후에만)
            if (game_started) begin
                for (i = 0; i < 3; i = i + 1) begin
                    if (item_active[i] && 
                        (world_x >= item_x[i] - 20 && world_x < item_x[i] + 20) && 
                        (world_y >= item_y[i] - 20 && world_y < item_y[i] + 20)) begin

                        item_active[i] <= 0;
                        item_respawn_timer[i] <= 600;

                        tx_timer <= 30;

                        case (item_idx)
                            2'd0: begin
                                item_hold <= 4'd1;
                                item_idx  <= 2'd1;
                            end
                            2'd1: begin
                                item_hold <= 4'd2;
                                item_idx  <= 2'd2;
                            end
                            2'd2: begin
                                item_hold <= 4'd3;
                                item_idx  <= 2'd0;
                            end
                            default: begin
                                item_hold <= 4'd1;
                                item_idx  <= 2'd1;
                            end
                        endcase
                    end
                end
            end

            if (game_over) tx_status_out <= 4'hF;
            else tx_status_out <= (tx_timer > 0) ? item_hold : 4'd0;

            // [D] 이동 로직 (sw_eff 사용 - 게임 시작 전에는 자동으로 0)
            case (state)
                IDLE:  if (frame_tick) state <= CALC;
                CALC: begin
                    if (!game_over) begin
                        next_x    <= world_x;
                        next_y    <= world_y;
                        is_moving <= 1'b0;

                        if (sw_eff[0]) begin
                            target_dir <= 0;
                            is_moving  <= 1;
                            if (world_y > speed_cur)
                                next_y <= world_y - speed_cur;
                        end else if (sw_eff[1]) begin
                            target_dir <= 1;
                            is_moving  <= 1;
                            if (world_y > speed_cur)
                                next_y <= world_y - speed_cur;
                            if (world_x < 2040) next_x <= world_x + speed_cur;
                        end else if (sw_eff[2]) begin
                            target_dir <= 2;
                            is_moving  <= 1;
                            if (world_x < 2040) next_x <= world_x + speed_cur;
                        end else if (sw_eff[3]) begin
                            target_dir <= 3;
                            is_moving  <= 1;
                            if (world_y < 2040) next_y <= world_y + speed_cur;
                            if (world_x < 2040) next_x <= world_x + speed_cur;
                        end else if (sw_eff[4]) begin
                            target_dir <= 4;
                            is_moving  <= 1;
                            if (world_y < 2040) next_y <= world_y + speed_cur;
                        end else if (sw_eff[5]) begin
                            target_dir <= 5;
                            is_moving  <= 1;
                            if (world_y < 2040) next_y <= world_y + speed_cur;
                            if (world_x > speed_cur)
                                next_x <= world_x - speed_cur;
                        end else if (sw_eff[6]) begin
                            target_dir <= 6;
                            is_moving  <= 1;
                            if (world_x > speed_cur)
                                next_x <= world_x - speed_cur;
                        end else if (sw_eff[7]) begin
                            target_dir <= 7;
                            is_moving  <= 1;
                            if (world_y > speed_cur)
                                next_y <= world_y - speed_cur;
                            if (world_x > speed_cur)
                                next_x <= world_x - speed_cur;
                        end
                    end
                    state <= CHECK;
                end
                CHECK: state <= UPDATE;
                UPDATE: begin
                    if (is_moving && !game_over) begin
                        kart_dir_idx <= target_dir;
                        if (check_tile_id != 4'd0) begin
                            world_x <= next_x;
                            world_y <= next_y;
                            if (world_y < 800) passed_halfway <= 1'b1;
                            if (check_tile_id == 4'd2 && cooldown_timer == 0) begin
                                if (passed_halfway == 1'b1) begin
                                    if (lap_count == 0) begin
                                        lap_count <= lap_count + 1;
                                        cooldown_timer <= 600;
                                        passed_halfway <= 1'b0;
                                    end else game_over <= 1;
                                end
                            end
                        end
                    end
                    state <= IDLE;
                end
            endcase
        end
    end
    assign check_addr = {next_y[10:5], next_x[10:5]};
endmodule
