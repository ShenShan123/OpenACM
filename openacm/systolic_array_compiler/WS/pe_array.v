`timescale 1ns/1ps

module pe_array #(
    parameter PE_ROW = 4,
    parameter PE_COL = 4,
    parameter SRAM_ROW = 16,
    parameter SRAM_BANK = 1,
    parameter MUL_NUM = 4,// Configurable
    parameter MUL_A_WIDTH = 8,// Current multiplier and SRAM use 8-bit operands
    parameter MUL_W_WIDTH = 8,
    parameter MUL_TYPE = 1,
    parameter MUL_SIGNED = 1,
    parameter ADD_TYPE = 1,
    parameter ADD_WIDTH = 32// Configurable
)(
    input                       clk,
    input                       rst_n,

    input       [((SRAM_ROW > 1) ? $clog2(SRAM_ROW) : 1)-1:0] sram_addr,
    // Bank index shared by all PEs at array level.
    input [((SRAM_BANK > 1) ? $clog2(SRAM_BANK) : 1)-1:0] sram_bank_sel,
    input       [PE_ROW-1:0]         sram_ce,
    input       [PE_ROW-1:0]         sram_we,
    input       [PE_COL*MUL_W_WIDTH-1:0]       weight_in,

    input       [PE_ROW*MUL_NUM*MUL_A_WIDTH-1:0]      data_in,
    input       [PE_COL*MUL_NUM*ADD_WIDTH-1:0]     psum_in,
    
    output      [PE_COL*MUL_NUM*ADD_WIDTH-1:0]     psum_out
);

localparam NUM_PE = PE_ROW * PE_COL;
localparam PE_DATA_WIDTH = MUL_NUM * MUL_A_WIDTH;
localparam PE_PSUM_WIDTH = MUL_NUM * ADD_WIDTH;

wire [NUM_PE*PE_DATA_WIDTH-1:0] data_wire;
wire [NUM_PE*PE_PSUM_WIDTH-1:0] psum_wire;

genvar row;
genvar col;

generate

    for (row = 0; row < PE_ROW; row = row + 1) begin : GEN_ROW

        for (col = 0; col < PE_COL; col = col + 1) begin : GEN_COL

            wire [PE_DATA_WIDTH-1:0] pe_data_in;
            wire [PE_PSUM_WIDTH-1:0] pe_psum_in;

            if (col == 0) begin : FIRST_COL
                assign pe_data_in =
                    data_in[row*PE_DATA_WIDTH +: PE_DATA_WIDTH];
            end else begin : PREV_COL
                assign pe_data_in =
                    data_wire[(row*PE_COL + col - 1)*PE_DATA_WIDTH
                            +: PE_DATA_WIDTH];
            end

            if (row == 0) begin : FIRST_ROW
                assign pe_psum_in =
                    psum_in[col*PE_PSUM_WIDTH +: PE_PSUM_WIDTH];
            end else begin : PREV_ROW
                assign pe_psum_in =
                    psum_wire[((row-1)*PE_COL + col)*PE_PSUM_WIDTH
                            +: PE_PSUM_WIDTH];
            end

            pe_1sram_4mul #(
                .SRAM_ROW(SRAM_ROW),
                .SRAM_BANK(SRAM_BANK),
                .MUL_NUM(MUL_NUM),
                .MUL_A_WIDTH(MUL_A_WIDTH),
                .MUL_W_WIDTH(MUL_W_WIDTH),
                .MUL_TYPE(MUL_TYPE),
                .MUL_SIGNED(MUL_SIGNED),
                .ADD_TYPE(ADD_TYPE),
                .ADD_WIDTH(ADD_WIDTH)
            ) u_pe (
                .clk        (clk),
                .rst_n      (rst_n),

                .sram_ce    (sram_ce[row]),
                .sram_we    (sram_we[row]),
                .sram_addr  (sram_addr),
                .sram_bank_sel (sram_bank_sel),
                .sram_wdata (weight_in[col*MUL_W_WIDTH +: MUL_W_WIDTH]),

                .data_in (pe_data_in),
                .psum_in (pe_psum_in),
                
                .data_out (data_wire[(row*PE_COL + col)*PE_DATA_WIDTH +: PE_DATA_WIDTH]),
                .psum_out (psum_wire[(row*PE_COL + col)*PE_PSUM_WIDTH +: PE_PSUM_WIDTH])
            );
        end
    end
endgenerate

generate
    // Collect results from the bottom row.
    for (col = 0; col < PE_COL; col = col + 1) begin : GEN_PSUM_OUT
        assign psum_out[col*PE_PSUM_WIDTH +: PE_PSUM_WIDTH] =
            psum_wire[((PE_ROW-1)*PE_COL + col)*PE_PSUM_WIDTH +: PE_PSUM_WIDTH];
    end
endgenerate


endmodule
