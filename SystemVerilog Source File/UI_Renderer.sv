module UI_Renderer (
    input logic clk,
    input logic [9:0] x_pixel,
    input logic [9:0] y_pixel,
    input logic [1:0] game_mode, // 0:Title, 1,2:Game
    input logic [5:0] min,
    input logic [5:0] sec,
    
    output logic [3:0] ui_r,
    output logic [3:0] ui_g,
    output logic [3:0] ui_b,
    output logic is_ui_pixel
);

    // ======================================================
    // 타이머 디스플레이 (우측 상단)
    // 위치: x=550~630, y=10~30
    // 형식: MM : SS
    // ======================================================
    logic is_timer;
    
    // 각 숫자의 자릿수 추출
    logic [3:0] min_10, min_1, sec_10, sec_1;
    assign min_10 = min / 10;
    assign min_1  = min % 10;
    assign sec_10 = sec / 10;
    assign sec_1  = sec % 10;

    // 숫자 그리기 함수 (Pixel x, y가 주어지면 해당 위치가 켜져야 하는지 리턴)
    function automatic logic draw_digit(
        input [9:0] px, input [9:0] py, // 현재 픽셀 절대 좌표
        input [9:0] sx, input [9:0] sy, // 숫자가 그려질 시작 좌표
        input [3:0] num                 // 그릴 숫자 (0~9)
    );
        logic [2:0] dx, dy; // 5x7 폰트 내 상대 좌표
        logic [4:0] pattern; // 한 행의 비트 패턴
        
        // 10x14 크기 영역 체크 (2배 확대)
        if (px >= sx && px < sx + 10 && py >= sy && py < sy + 14) begin
            dx = (px - sx) >> 1; 
            dy = (py - sy) >> 1;
            
            // 5x7 도트 매트릭스 패턴 (0:Off, 1:On)
            case (num)
                0: case(dy) 0:pattern=5'h1F; 1:pattern=5'h11; 2:pattern=5'h11; 3:pattern=5'h11; 4:pattern=5'h11; 5:pattern=5'h11; 6:pattern=5'h1F; default:pattern=0; endcase
                1: case(dy) 0:pattern=5'h04; 1:pattern=5'h0C; 2:pattern=5'h04; 3:pattern=5'h04; 4:pattern=5'h04; 5:pattern=5'h04; 6:pattern=5'h0E; default:pattern=0; endcase
                2: case(dy) 0:pattern=5'h1F; 1:pattern=5'h01; 2:pattern=5'h01; 3:pattern=5'h1F; 4:pattern=5'h10; 5:pattern=5'h10; 6:pattern=5'h1F; default:pattern=0; endcase
                3: case(dy) 0:pattern=5'h1F; 1:pattern=5'h01; 2:pattern=5'h01; 3:pattern=5'h1F; 4:pattern=5'h01; 5:pattern=5'h01; 6:pattern=5'h1F; default:pattern=0; endcase
                4: case(dy) 0:pattern=5'h11; 1:pattern=5'h11; 2:pattern=5'h11; 3:pattern=5'h1F; 4:pattern=5'h01; 5:pattern=5'h01; 6:pattern=5'h01; default:pattern=0; endcase
                5: case(dy) 0:pattern=5'h1F; 1:pattern=5'h10; 2:pattern=5'h10; 3:pattern=5'h1F; 4:pattern=5'h01; 5:pattern=5'h01; 6:pattern=5'h1F; default:pattern=0; endcase
                6: case(dy) 0:pattern=5'h1F; 1:pattern=5'h10; 2:pattern=5'h10; 3:pattern=5'h1F; 4:pattern=5'h11; 5:pattern=5'h11; 6:pattern=5'h1F; default:pattern=0; endcase
                7: case(dy) 0:pattern=5'h1F; 1:pattern=5'h01; 2:pattern=5'h02; 3:pattern=5'h04; 4:pattern=5'h08; 5:pattern=5'h08; 6:pattern=5'h08; default:pattern=0; endcase
                8: case(dy) 0:pattern=5'h1F; 1:pattern=5'h11; 2:pattern=5'h11; 3:pattern=5'h1F; 4:pattern=5'h11; 5:pattern=5'h11; 6:pattern=5'h1F; default:pattern=0; endcase
                9: case(dy) 0:pattern=5'h1F; 1:pattern=5'h11; 2:pattern=5'h11; 3:pattern=5'h1F; 4:pattern=5'h01; 5:pattern=5'h01; 6:pattern=5'h1F; default:pattern=0; endcase
                default: pattern = 0;
            endcase
            return pattern[4-dx];
        end else begin
            return 0;
        end
    endfunction

    // 콜론(:) 그리기
    logic draw_colon;
    assign draw_colon = (x_pixel >= 585 && x_pixel < 587 && 
                        ((y_pixel >= 18 && y_pixel < 20) || (y_pixel >= 24 && y_pixel < 26)));

    // 타이머 픽셀 판별
    always_comb begin
        // 게임 모드가 Title(0)이 아닐 때만 표시
        if (game_mode != 0) begin
            is_timer = draw_digit(x_pixel, y_pixel, 550, 15, min_10) | // 분 10의자리
                       draw_digit(x_pixel, y_pixel, 565, 15, min_1)  | // 분 1의자리
                       draw_colon                                    | // :
                       draw_digit(x_pixel, y_pixel, 590, 15, sec_10) | // 초 10의자리
                       draw_digit(x_pixel, y_pixel, 605, 15, sec_1);   // 초 1의자리
        end else begin
            is_timer = 0;
        end
    end

    // ======================================================
    // 최종 출력 (타이머만 담당)
    // ======================================================
    always_comb begin
        if (is_timer) begin
            is_ui_pixel = 1;
            {ui_r, ui_g, ui_b} = 12'hFFF; // 흰색
        end else begin
            is_ui_pixel = 0;
            {ui_r, ui_g, ui_b} = 0;
        end
    end

endmodule