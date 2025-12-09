// ---------------------------------------------------------------
// Goal_Renderer LUT version
// ---------------------------------------------------------------
module Goal_Renderer (
    input logic       clk,
    input logic       DE,
    input logic [9:0] x_pixel,
    input logic [9:0] y_pixel,
    input logic       game_over, 

    output logic [3:0] r_out,
    output logic [3:0] g_out,
    output logic [3:0] b_out,
    output logic       is_goal_pixel
);
    // 화면 중앙 배치 (200x100)
    localparam X_START = 220;
    localparam Y_START = 60;

    logic in_goal_area;
    assign in_goal_area = (x_pixel >= X_START) && (x_pixel < X_START + 200) &&
                          (y_pixel >= Y_START) && (y_pixel < Y_START + 100);

    logic [11:0] goal_mem[0:19999];  
    
    initial $readmemh("goal.mem", goal_mem);

    // 주소 계산
    logic [14:0] addr;
    assign addr = (y_pixel - Y_START) * 200 + (x_pixel - X_START);

    logic [11:0] rom_data;
    assign rom_data = (in_goal_area) ? goal_mem[addr] : 12'h000;

    always_comb begin
        if (game_over && in_goal_area && DE && rom_data != 12'h000) begin
            is_goal_pixel = 1'b1;
            {r_out, g_out, b_out} = rom_data;
        end else begin
            is_goal_pixel = 1'b0;
            {r_out, g_out, b_out} = 0;
        end
    end

endmodule
