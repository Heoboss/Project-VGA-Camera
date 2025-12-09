module CountDownROM (
    input logic clk,
    input logic [13:0] addr,
    output logic [11:0] data
);
    (* rom_style = "block" *) reg [11:0] mem [0:12287];

    initial begin
        $readmemh("countdown_numbers.mem", mem);
    end

    always_ff @(posedge clk) begin
        data <= mem[addr];
    end
endmodule

module CountDown_Renderer (
    input logic clk,
    input logic [9:0] x_pixel,
    input logic [9:0] y_pixel,
    input logic [1:0] current_num,
    output logic [3:0] r_out,
    output logic [3:0] g_out,
    output logic [3:0] b_out,
    output logic is_active
);
    localparam IMG_W = 64;
    localparam IMG_H = 64;
    localparam CENTER_X = 320;
    localparam CENTER_Y = 240;

    // =================================================================
    // 조합 로직: 영역 판별 및 ROM 주소 계산
    // =================================================================
    logic in_rect;
    logic [5:0] rel_x, rel_y;
    logic [13:0] rom_addr;

    always_comb begin
        // 영역 판별
        if (x_pixel >= (CENTER_X - IMG_W/2) && x_pixel < (CENTER_X + IMG_W/2) &&
            y_pixel >= (CENTER_Y - IMG_H/2) && y_pixel < (CENTER_Y + IMG_H/2)) begin
            in_rect = 1'b1;
            rel_x = x_pixel - (CENTER_X - IMG_W/2);
            rel_y = y_pixel - (CENTER_Y - IMG_H/2);
        end else begin
            in_rect = 1'b0;
            rel_x = 0;
            rel_y = 0;
        end

        // ROM 주소 계산
        case (current_num)
            2'd3:    rom_addr = (rel_y * IMG_W) + rel_x;
            2'd2:    rom_addr = ((rel_y + 64) * IMG_W) + rel_x;
            2'd1:    rom_addr = ((rel_y + 128) * IMG_W) + rel_x;
            default: rom_addr = 0;
        endcase
    end

    // =================================================================
    // ROM 읽기
    // =================================================================
    logic [11:0] rom_data;
    
    CountDownROM U_CD_ROM (
        .clk(clk),
        .addr(rom_addr),
        .data(rom_data)
    );

    // =================================================================
    // 1클럭 지연: in_rect 동기화
    // =================================================================
    logic in_rect_d;
    logic [1:0] current_num_d;

    always_ff @(posedge clk) begin
        in_rect_d <= in_rect;
        current_num_d <= current_num;
    end

    // =================================================================
    // 최종 출력 (조합 로직)
    // =================================================================
    always_comb begin
        is_active = 0;
        r_out     = 0;
        g_out     = 0;
        b_out     = 0;
        if (in_rect_d && current_num_d != 0) begin
            if (rom_data == 12'h000) is_active = 0;
            else begin
                is_active = 1;
                r_out     = rom_data[11:8];
                g_out     = rom_data[7:4];
                b_out     = rom_data[3:0];
            end
        end else begin
            is_active = 1'b0;
            {r_out, g_out, b_out} = 0;
        end
    end

endmodule
