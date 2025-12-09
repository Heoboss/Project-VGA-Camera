module TileSetROM (
    input  logic        clk,
    input  logic [13:0] addr, 
    output logic [11:0] data
);
    logic [11:0] mem [0:16383];

    initial begin
        $readmemh("tileset.mem", mem);
    end

    always_ff @(posedge clk) begin
        data <= mem[addr];
    end
endmodule