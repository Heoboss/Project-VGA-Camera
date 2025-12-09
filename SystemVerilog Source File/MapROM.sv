// // MapROM.sv
// 맵 데이터 ROM
module MapROM (
    input  logic        clk,
    input  logic [11:0] addr, 
    output logic [3:0]  tile_id 
);
    
    logic [3:0] map_data [0:4095];

    initial begin
        $readmemh("map_big.mem", map_data);
    end

    always_ff @(posedge clk) begin
        tile_id <= map_data[addr];
    end
endmodule