`timescale 1ns / 1ps

module KartROM(
    input logic clk,
    input logic [12:0] addr,
    output logic [11:0] data
);

    logic [11:0] mem[0:8191];

    initial begin
        // $readmemh("kart_sprites.mem", mem);
        $readmemh("boogati.mem", mem);
    end

    always_ff @(posedge clk) begin
        data <= mem[addr];
    end
endmodule
