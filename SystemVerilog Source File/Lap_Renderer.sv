module Lap_Renderer (
    input  logic       clk,
    input  logic       DE,
    input  logic [9:0] x_pixel,
    input  logic [9:0] y_pixel,
    input  logic [1:0] lap_count, // 0: 1/2, 1: 2/2
    
    output logic [3:0] r_out, g_out, b_out,
    output logic       is_lap_pixel
);

    // 위치: 좌측 상단 (X: 10, Y: 10)
    localparam X_START = 10;
    localparam Y_START = 10;
    localparam WIDTH   = 64;
    localparam HEIGHT  = 32; // 한 컷의 높이

    logic in_lap_area;
    assign in_lap_area = (x_pixel >= X_START) && (x_pixel < X_START + WIDTH) &&
                         (y_pixel >= Y_START) && (y_pixel < Y_START + HEIGHT);

    // 64x64 이미지를 담을 ROM (64*64 = 4096)
    (* rom_style = "block" *)
    logic [11:0] lap_mem [0:4095];
    initial $readmemh("lap.mem", lap_mem);

    // 주소 계산
    // lap_count가 0이면 0~31줄 읽기
    // lap_count가 1(이상)이면 32~63줄 읽기
    logic [11:0] addr;
    logic [5:0]  local_y; // 0~31
    logic [1:0]  current_lap_idx;

    assign local_y = y_pixel - Y_START;
    
    // lap_count가 2(완주)여도 그냥 "2/2"를 보여주도록 clamp
    assign current_lap_idx = (lap_count >= 1) ? 1 : 0;
    
    // 주소 = ( (현재 랩 인덱스 * 32) + 현재 줄 ) * 64 + x오프셋
    assign addr = ((current_lap_idx * 32) + local_y) * 64 + (x_pixel - X_START);

    // 데이터 읽기
    logic [11:0] rom_data;
    always_ff @(posedge clk) begin
        if (in_lap_area) rom_data <= lap_mem[addr];
        else rom_data <= 0;
    end

    // 출력 (Latency 보정)
    logic in_area_d;
    always_ff @(posedge clk) in_area_d <= in_lap_area;

    always_comb begin
        if (DE && in_area_d && rom_data != 12'h000) begin
            {r_out, g_out, b_out} = rom_data;
            is_lap_pixel = 1'b1;
        end else begin
            {r_out, g_out, b_out} = 0;
            is_lap_pixel = 1'b0;
        end
    end

endmodule