`timescale 1ns / 1ps

module HandleROM (
    input  logic       clk,
    input  logic [7:0] addr, // 0 ~ 255 (16x16)
    output logic       data  // 1: 픽셀 있음, 0: 투명
);
    (* rom_style = "distributed" *)
    logic [0:0] rom [0:255];

    initial begin
        $readmemb("handle.mem", rom);
    end

    always_ff @(posedge clk) begin
        data <= rom[addr];
    end
endmodule