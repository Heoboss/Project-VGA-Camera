// ---------------------------------------------------------------
// Logo_ROM BRAM version
// ---------------------------------------------------------------
// module Logo_ROM (
//     input  logic        clk,
//     input  logic [14:0] addr, // 320*100 = 32,000 이므로 15비트 필요 (2^15=32768)
//     output logic [11:0] data
// );
//     reg [11:0] rom [0:31999];

//     // 초기화: 파이썬으로 만든 .mem 파일을 로드합니다.
//     initial begin
//         $readmemh("logo.mem", rom);
//     end

//     always_ff @(posedge clk) begin
//         data <= rom[addr];
//     end
// endmodule

// ---------------------------------------------------------------
// Logo_ROM LUT version
// ---------------------------------------------------------------

module Logo_ROM (
    input  logic        clk, 
    input  logic [14:0] addr, 
    output logic [11:0] data
);
    (* rom_style = "distributed" *)
    logic [11:0] rom [0:31999];

    initial begin
        $readmemh("logo.mem", rom);
    end

    assign data = rom[addr]; 

endmodule