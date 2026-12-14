`timescale 1ns/1ps

module sram_banked #(
    parameter SRAM_ROW  = 16,
    parameter SRAM_COL  = 8,
    parameter SRAM_BANK = 1
)(
    input clk,
    input rst_n,

    input sram_ce,
    input sram_we,

    input [((SRAM_BANK > 1) ? $clog2(SRAM_BANK) : 1)-1:0]
        sram_bank_sel,

    input [((SRAM_ROW > 1) ? $clog2(SRAM_ROW) : 1)-1:0]
        sram_addr,

    input  [SRAM_COL-1:0] sram_wdata,
    output [SRAM_COL-1:0] sram_q
);

localparam BANK_SEL_WIDTH =
    (SRAM_BANK > 1) ? $clog2(SRAM_BANK) : 1;

wire [SRAM_BANK*SRAM_COL-1:0] bank_read_data;

genvar bank;

generate
    for (bank = 0; bank < SRAM_BANK; bank = bank + 1) begin : GEN_BANK

        wire bank_ce;

        assign bank_ce = sram_ce && (sram_bank_sel == bank);

        rfsp16x8 #(
            .SRAM_ROW(SRAM_ROW),
            .SRAM_COL(SRAM_COL)
        ) u_sram (
            .Q      (bank_read_data[bank*SRAM_COL +: SRAM_COL]),
            .CLK    (clk),
            .CEN    (~bank_ce),
            .GWEN   (~sram_we),
            .A      (sram_addr),
            .D      (sram_wdata),
            .STOV   (1'b0),
            .EMA    (3'b111),
            .EMAW   (2'b11),
            .EMAS   (1'b1),
            .RET    (1'b0),
            .QNAP   (1'b0)
        );

    end
endgenerate

reg [BANK_SEL_WIDTH-1:0] read_bank_q;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        read_bank_q <= {BANK_SEL_WIDTH{1'b0}};
    else if (sram_ce && !sram_we &&
             (sram_bank_sel < SRAM_BANK))
        read_bank_q <= sram_bank_sel;
end

assign sram_q = bank_read_data[read_bank_q*SRAM_COL +: SRAM_COL];

endmodule
