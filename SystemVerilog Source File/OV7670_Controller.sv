`timescale 1ns / 1ps

module OV7670_Integrator (
    input logic clk100,
    input logic reset,

    // OV7670 인터페이스
    output logic       ov7670_xclk,   // 25MHz 클럭 출력
    output logic       ov7670_sioc,   // SCCB Clock
    inout  wire        ov7670_siod,   // SCCB Data
    input  logic       ov7670_pclk,   // Pixel Clock
    input  logic       ov7670_vsync,  // Vertical Sync
    input  logic       ov7670_href,   // Horizontal Ref
    input  logic [7:0] ov7670_d,      // Pixel Data

    // VGA 렌더링용 읽기 포트
    input  logic [14:0] rd_addr,  // 읽기 주소
    output logic [11:0] rd_data,  // 읽기 데이터

    // [출력] 비전 인식 결과 (Top 모듈로 전달)
    output logic [7:0] ctrl_kart,  // 생성된 방향키 신호
    output logic [7:0] detected_x,  // 인식된 중심 X (좌우 반전 인식)
    output logic [6:0] detected_y,  // 인식된 중심 Y
    output logic obj_valid_out  // 인식 성공 여부
);
    // 1. 25MHz XCLK 생성
    logic [1:0] clk_cnt;
    always_ff @(posedge clk100) clk_cnt <= clk_cnt + 1;
    assign ov7670_xclk = clk_cnt[1];

    // 2. I2C (SCCB) 설정
    logic config_done;
    OV7670_Config U_Config (
        .clk  (ov7670_xclk),
        .reset(reset),
        .SCL  (ov7670_sioc),
        .SDA  (ov7670_siod)
    );

    // 3. 캡처 (다운샘플링)
    logic [14:0] wr_addr;
    logic [11:0] wr_data;
    logic        wr_en;
    logic [ 7:0] cap_x;
    logic [ 6:0] cap_y;

    OV7670_Capture U_Capture (
        .pclk(ov7670_pclk),
        .vsync(ov7670_vsync),
        .href(ov7670_href),
        .d(ov7670_d),
        .addr(wr_addr),
        .dout(wr_data),
        .we(wr_en),
        .x_ds(cap_x),
        .y_ds(cap_y)
    );

    // 4. 비전 인식 (외부 파일 모듈 인스턴스)
    // 원본 X좌표를 받아서 좌우 반전 처리
    logic [7:0] center_x_raw;  // Color_Tracker의 원본 출력
    logic obj_valid;
    assign obj_valid_out = obj_valid;

    Color_Tracker U_Tracker (
        .clk(ov7670_pclk),
        .reset(reset),
        .v_sync(ov7670_vsync),
        .we(wr_en),
        .x_in(cap_x),
        .y_in(cap_y),
        .pixel_data(wr_data),
        .center_x(center_x_raw),
        .center_y(detected_y),
        .obj_valid(obj_valid)
    );

    // X좌표 좌우 반전: 카메라 이미지와 마커/카트 방향 동기화
    assign detected_x = 8'd159 - center_x_raw;

    Grid_Mapper U_Mapper (
        .x_pos    (detected_x),  // 반전된 좌표 사용
        .y_pos    (detected_y),
        .valid    (obj_valid),
        .ctrl_kart(ctrl_kart)
    );

    // 5. 프레임 버퍼
    Frame_Buffer_RAM U_RAM (
        .write_clk(ov7670_pclk),
        .we(wr_en),
        .waddr(wr_addr),
        .wdata(wr_data),
        .read_clk(clk100),
        .raddr(rd_addr),
        .rdata(rd_data)
    );

endmodule

// ============================================================================
// 하위 모듈 정의 (OV7670_Capture, OV7670_Config, SCCB, Frame_Buffer_RAM)
// ============================================================================

module OV7670_Capture (
    input  logic        pclk,
    input  logic        vsync,
    input  logic        href,
    input  logic [ 7:0] d,
    output logic [14:0] addr,
    output logic [11:0] dout,
    output logic        we,
    output logic [ 7:0] x_ds,
    output logic [ 6:0] y_ds
);
    logic [15:0] latch;
    logic [ 1:0] state;
    logic [9:0] x_cnt, y_cnt;
    logic [14:0] w_addr_reg;

    // 좌표 안전 장치 (Overflow 방지)
    assign x_ds = (x_cnt[8:1] > 159) ? 8'd159 : x_cnt[8:1];
    assign y_ds = (y_cnt[7:1] > 119) ? 7'd119 : y_cnt[7:1];

    always_ff @(posedge pclk) begin
        if (vsync) begin
            x_cnt <= 0;
            y_cnt <= 0;
            w_addr_reg <= 0;
            state <= 0;
            we <= 0;
        end else if (href) begin
            if (state == 0) begin
                latch[15:8] <= d;
                state <= 1;
                we <= 0;
            end else begin
                latch[7:0] <= d;
                state <= 0;

                // Downsampling: 320x240 -> 160x120 (2픽셀마다 1개)
                if (x_cnt[0] == 0 && y_cnt[0] == 0 && w_addr_reg < 19200) begin
                    dout <= {latch[15:12], latch[10:7], latch[4:1]};
                    addr <= w_addr_reg;
                    we <= 1;
                    w_addr_reg <= w_addr_reg + 1;
                end else begin
                    we <= 0;
                end
                x_cnt <= x_cnt + 1;
            end
        end else begin
            we <= 0;
            if (x_cnt > 0) begin
                x_cnt <= 0;
                y_cnt <= y_cnt + 1;
            end
        end
    end
endmodule

module Frame_Buffer_RAM (
    input logic        write_clk,
    input logic        we,
    input logic [14:0] waddr,
    input logic [11:0] wdata,

    input  logic        read_clk,
    input  logic [14:0] raddr,
    output logic [11:0] rdata
);
    (* ram_style = "block" *) logic [11:0] mem[0:19199];

    always_ff @(posedge write_clk) begin
        if (we) mem[waddr] <= wdata;
    end

    always_ff @(posedge read_clk) begin
        rdata <= mem[raddr];
    end
endmodule

module OV7670_Config (
    input  logic clk,
    input  logic reset,
    output logic SCL,
    output logic SDA
);
    logic        sccbEn;
    logic [15:0] sccbSetData;
    logic [ 7:0] rPtr;
    logic        is_done;

    assign sccbEn = !is_done;

    SCCB_Controller u_ctrl (
        .clk(clk),
        .reset(reset),
        .sccbEn(sccbEn),
        .sccbSetData(sccbSetData),
        .rPtr(rPtr),
        .done(is_done),
        .SCL(SCL),
        .SDA(SDA)
    );

    SCCB_ROM u_rom (
        .rPtr(rPtr),
        .sccbSetData(sccbSetData)
    );
endmodule

module SCCB_Controller (
    input  logic        clk,
    input  logic        reset,
    input  logic        sccbEn,
    input  logic [15:0] sccbSetData,
    output logic [ 7:0] rPtr,
    output logic        done,
    output logic        SCL,
    output logic        SDA
);
    localparam CLK_DIV = 250;
    localparam ID_ADDR = 8'h42;

    typedef enum logic [3:0] {
        IDLE,
        CHECK_CMD,
        START,
        WAIT_FALLING,
        TX_BYTE,
        ACK,
        STOP1,
        STOP2,
        WAIT_TERM,
        LONG_WAIT
    } state_t;

    state_t state;
    logic [15:0] clk_cnt;
    logic [31:0] delay_cnt;
    logic scl_gen;
    logic sda_out_bit;
    logic [23:0] tx_buffer;
    logic [4:0] bit_idx;
    logic [1:0] byte_step;
    logic [7:0] rom_addr;

    assign rPtr = rom_addr;
    assign done = (rom_addr == 8'hFF);
    assign SCL  = scl_gen;
    assign SDA  = (sda_out_bit == 1'b0) ? 1'b0 : 1'bz;

    always_ff @(posedge clk or posedge reset) begin
        if (reset) begin
            clk_cnt <= 0;
            scl_gen <= 1;
        end else begin
            if (state == IDLE || state == CHECK_CMD || state == START || state == STOP2 || state == WAIT_TERM || state == LONG_WAIT) begin
                scl_gen <= 1;
                clk_cnt <= 0;
            end else begin
                if (clk_cnt == CLK_DIV - 1) begin
                    clk_cnt <= 0;
                    scl_gen <= !scl_gen;
                end else begin
                    clk_cnt <= clk_cnt + 1;
                end
            end
        end
    end

    wire scl_low_center = (clk_cnt == CLK_DIV / 2) && (scl_gen == 0);
    wire scl_high_center = (clk_cnt == CLK_DIV / 2) && (scl_gen == 1);
    wire scl_falling_edge = (clk_cnt == CLK_DIV - 1) && (scl_gen == 1);

    always_ff @(posedge clk or posedge reset) begin
        if (reset) begin
            state <= IDLE;
            rom_addr <= 0;
            sda_out_bit <= 1;
            tx_buffer <= 0;
            bit_idx <= 0;
            byte_step <= 0;
            delay_cnt <= 0;
        end else begin
            case (state)
                IDLE: begin
                    sda_out_bit <= 1;
                    if (sccbEn && rom_addr != 8'hFF) begin
                        if (delay_cnt < 250000) delay_cnt <= delay_cnt + 1;
                        else begin
                            delay_cnt <= 0;
                            state <= CHECK_CMD;
                        end
                    end
                end
                CHECK_CMD: begin
                    if (sccbSetData == 16'hFFFF) begin
                        rom_addr <= 8'hFF;
                        state <= IDLE;
                    end else if (sccbSetData == 16'hFFF0) begin
                        state <= LONG_WAIT;
                        delay_cnt <= 0;
                    end else begin
                        tx_buffer <= {
                            ID_ADDR, sccbSetData[15:8], sccbSetData[7:0]
                        };
                        byte_step <= 0;
                        state <= START;
                    end
                end
                START: begin
                    sda_out_bit <= 0;
                    if (delay_cnt < CLK_DIV) delay_cnt <= delay_cnt + 1;
                    else begin
                        delay_cnt <= 0;
                        state <= WAIT_FALLING;
                        bit_idx <= 7;
                    end
                end
                WAIT_FALLING: if (scl_falling_edge) state <= TX_BYTE;
                TX_BYTE: begin
                    if (scl_low_center) begin
                        case (byte_step)
                            0: sda_out_bit <= tx_buffer[16+bit_idx];
                            1: sda_out_bit <= tx_buffer[8+bit_idx];
                            2: sda_out_bit <= tx_buffer[0+bit_idx];
                        endcase
                    end
                    if (scl_falling_edge) begin
                        if (bit_idx == 0) state <= ACK;
                        else bit_idx <= bit_idx - 1;
                    end
                end
                ACK: begin
                    if (scl_low_center) sda_out_bit <= 1;
                    if (scl_falling_edge) begin
                        if (byte_step == 2) state <= STOP1;
                        else begin
                            state <= TX_BYTE;
                            byte_step <= byte_step + 1;
                            bit_idx <= 7;
                        end
                    end
                end
                STOP1: begin
                    if (scl_low_center) sda_out_bit <= 0;
                    if (scl_high_center) state <= STOP2;
                end
                STOP2: begin
                    sda_out_bit <= 1;
                    if (delay_cnt < CLK_DIV) delay_cnt <= delay_cnt + 1;
                    else begin
                        delay_cnt <= 0;
                        rom_addr <= rom_addr + 1;
                        state <= WAIT_TERM;
                    end
                end
                WAIT_TERM: begin
                    if (delay_cnt < 25000) delay_cnt <= delay_cnt + 1;
                    else begin
                        delay_cnt <= 0;
                        state <= CHECK_CMD;
                    end
                end
                LONG_WAIT: begin
                    if (delay_cnt < 7500000) delay_cnt <= delay_cnt + 1;
                    else begin
                        delay_cnt <= 0;
                        rom_addr <= rom_addr + 1;
                        state <= CHECK_CMD;
                    end
                end
            endcase
        end
    end
endmodule

module SCCB_ROM (
    input  logic [ 7:0] rPtr,
    output logic [15:0] sccbSetData
);
    always_comb begin
        case (rPtr)
            8'd00:   sccbSetData = 16'h1280;  // Reset
            8'd01:   sccbSetData = 16'hFFF0;  // Delay
            8'd02:   sccbSetData = 16'h1214;  // COM7: RGB + QVGA
            8'd03:   sccbSetData = 16'h1180;  // CLKRC
            8'd04:   sccbSetData = 16'h0C04;  // COM3
            8'd05:   sccbSetData = 16'h3E19;  // COM14
            8'd06:   sccbSetData = 16'h0400;  // COM1
            8'd07:   sccbSetData = 16'h40D0;  // COM15: RGB565
            8'd08:   sccbSetData = 16'h3a04;  // TSLB
            8'd09:   sccbSetData = 16'h1418;  // COM9
            8'd10:   sccbSetData = 16'h4FB3;
            8'd11:   sccbSetData = 16'h50B3;
            8'd12:   sccbSetData = 16'h5100;
            8'd13:   sccbSetData = 16'h523D;
            8'd14:   sccbSetData = 16'h53A7;
            8'd15:   sccbSetData = 16'h54E4;
            8'd16:   sccbSetData = 16'h589E;
            8'd17:   sccbSetData = 16'h3DC0;
            8'd18:   sccbSetData = 16'h1715;
            8'd19:   sccbSetData = 16'h1803;
            8'd20:   sccbSetData = 16'h3200;
            8'd21:   sccbSetData = 16'h1903;
            8'd22:   sccbSetData = 16'h1A7B;
            8'd23:   sccbSetData = 16'h0300;
            8'd24:   sccbSetData = 16'h0F41;
            8'd25:   sccbSetData = 16'h1E00;
            8'd26:   sccbSetData = 16'h6F9F;  // AWB Simple
            8'd27:   sccbSetData = 16'h5500;  // Brightness
            8'd28:   sccbSetData = 16'h5640;  // Contrast
            8'd29:   sccbSetData = 16'h5780;
            8'd30:   sccbSetData = 16'h6A40;
            8'd31:   sccbSetData = 16'h0140;  // Blue
            8'd32:   sccbSetData = 16'h0260;  // Red
            8'd33:   sccbSetData = 16'hB084;
            8'd34:   sccbSetData = 16'hB10c;
            8'd35:   sccbSetData = 16'hB20e;
            8'd36:   sccbSetData = 16'hB380;
            8'd37:   sccbSetData = 16'h703a;
            8'd38:   sccbSetData = 16'h7135;
            8'd39:   sccbSetData = 16'h7211;
            8'd40:   sccbSetData = 16'h73f1;
            8'd41:   sccbSetData = 16'ha202;
            8'd42:   sccbSetData = 16'h13e0;
            8'd43:   sccbSetData = 16'h13e7;  // COM8
            default: sccbSetData = 16'hFFFF;
        endcase
    end
endmodule
