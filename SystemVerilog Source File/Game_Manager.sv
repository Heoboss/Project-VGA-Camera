module Game_Manager (
    input logic clk,
    input logic reset,
    input logic btn_solo,
    input logic btn_multi,
    input logic remote_start,
    input logic game_over,
    input logic countdown_active,
    output logic [1:0] game_mode,
    output logic [5:0] timer_min,
    output logic [5:0] timer_sec,
    output logic [3:0] timer_ms_tens
);

    typedef enum logic [1:0] {
        STATE_TITLE      = 2'd0,
        STATE_SOLO       = 2'd1,
        STATE_MULTI      = 2'd2,
        STATE_MULTI_WAIT = 2'd3
    } state_t;

    state_t current_state;
    assign game_mode = current_state;

    logic timer_running;

    // =================================================================
    // FSM - 상태 전환
    // =================================================================
    always_ff @(posedge clk) begin
        if (reset) begin
            current_state <= STATE_TITLE;
        end else begin
            case (current_state)
                STATE_TITLE: begin
                    if (btn_solo) current_state <= STATE_SOLO;
                    else if (btn_multi) current_state <= STATE_MULTI_WAIT;
                end

                STATE_MULTI_WAIT: begin
                    if (remote_start) current_state <= STATE_MULTI;
                end

                STATE_SOLO, STATE_MULTI: begin
                    // 게임 진행 중 (완주 시 자동 종료 없음)
                end

                default: current_state <= STATE_TITLE;
            endcase
        end
    end

    // =================================================================
    // 타이머 실행 제어 (수정됨)
    // =================================================================
    always_ff @(posedge clk) begin
        if (reset) begin
            timer_running <= 0;
        end else begin
            case (current_state)
                STATE_TITLE, STATE_MULTI_WAIT: begin
                    timer_running <= 0;  // 대기 상태에서는 정지
                end

                STATE_SOLO, STATE_MULTI: begin
                    // 카운트다운 중이거나 완주했으면 타이머 정지
                    timer_running <= (!countdown_active && !game_over);
                end

                default: timer_running <= 0;
            endcase
        end
    end

    // =================================================================
    // 타이머 로직 (수정됨)
    // =================================================================
    integer clk_cnt;

    always_ff @(posedge clk) begin
        if (reset) begin
            clk_cnt <= 0;
            timer_min <= 0;
            timer_sec <= 0;
            timer_ms_tens <= 0;
        end else if (current_state == STATE_TITLE || current_state == STATE_MULTI_WAIT) begin
            // Title이나 Wait 상태로 돌아가면 타이머 리셋
            clk_cnt <= 0;
            timer_min <= 0;
            timer_sec <= 0;
            timer_ms_tens <= 0;
        end else if (timer_running) begin
            // 타이머가 실행 중일 때만 카운트 (카운트다운 끝나고, 완주 전)
            if (clk_cnt >= 9_999_999) begin  // 0.1초마다 (100MHz 기준)
                clk_cnt <= 0;

                if (timer_ms_tens >= 9) begin
                    timer_ms_tens <= 0;

                    if (timer_sec >= 59) begin
                        timer_sec <= 0;

                        if (timer_min < 99) begin
                            timer_min <= timer_min + 1;
                        end
                        // 99분 59초 이후는 증가 안함
                    end else begin
                        timer_sec <= timer_sec + 1;
                    end
                end else begin
                    timer_ms_tens <= timer_ms_tens + 1;
                end
            end else begin
                clk_cnt <= clk_cnt + 1;
            end
        end
        // timer_running == 0이면 현재 값 유지 (카운트다운 중 or 완주 후)
    end

endmodule
