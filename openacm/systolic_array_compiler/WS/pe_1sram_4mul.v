`timescale 1ns/1ps
module pe_1sram_4mul #(
    parameter SRAM_ROW = 16,
    parameter SRAM_BANK = 1,
    parameter MUL_NUM = 4,
    parameter MUL_A_WIDTH = 8,
    parameter MUL_W_WIDTH = 8,
    parameter MUL_TYPE = 1,
    parameter MUL_SIGNED = 1,
    parameter ADD_TYPE = 1,
    parameter ADD_WIDTH = 32
    )
(
    input               clk,
    input               rst_n,

    input               sram_ce,
    input               sram_we,
    input       [((SRAM_ROW > 1) ? $clog2(SRAM_ROW) : 1)-1:0] sram_addr,
    // Select one SRAM bank inside this PE.
    input       [((SRAM_BANK > 1) ? $clog2(SRAM_BANK) : 1)-1:0] sram_bank_sel,
    input       [MUL_W_WIDTH-1:0]   sram_wdata,

    input       [MUL_NUM*MUL_A_WIDTH-1:0]  data_in,
    input       [MUL_NUM*ADD_WIDTH-1:0] psum_in,

    output      [MUL_NUM*MUL_A_WIDTH-1:0]  data_out,
    output      [MUL_NUM*ADD_WIDTH-1:0] psum_out
);

localparam PRODUCT_WIDTH = MUL_A_WIDTH + MUL_W_WIDTH;

initial begin
    if (ADD_WIDTH < PRODUCT_WIDTH)
        $fatal(1, "ADD_WIDTH must be >= PRODUCT_WIDTH");

    if (MUL_A_WIDTH != 8 || MUL_W_WIDTH != 8)
        $fatal(1, "Current multiplier and SRAM require 8-bit operands");

    if (MUL_SIGNED != 1)
        $fatal(1, "Current implementation requires sign-magnitude operands");

    if (MUL_NUM != 1 && MUL_NUM != 2 &&
        MUL_NUM != 4 && MUL_NUM != 8 && MUL_NUM != 16)
        $fatal(1, "Unsupported MUL_NUM");
end

wire [MUL_W_WIDTH-1:0] weight;

reg  [MUL_W_WIDTH-1:0]  weight_reg;
reg  [MUL_NUM*MUL_A_WIDTH-1:0] data_reg;

reg  [MUL_NUM*ADD_WIDTH-1:0] psum_reg;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        psum_reg <= {MUL_NUM*ADD_WIDTH{1'b0}};
    else
        psum_reg <= psum_in;
end

genvar lane;

generate
    for (lane = 0; lane < MUL_NUM; lane = lane + 1) begin : GEN_MUL
        wire [PRODUCT_WIDTH-1:0] product;
        wire [ADD_WIDTH-1:0] magnitude_ext;
        reg  [ADD_WIDTH-1:0] product_reg;


    case(MUL_TYPE)
        1: begin: GEN_EXACT
            Exact_8bit u_mul (
                .N1(data_reg[lane*MUL_A_WIDTH +: MUL_A_WIDTH]),
                .N2(weight_reg),
                .P_APPROX(product)
            );
        end
        default: begin : GEN_UNSUPPORTED_MUL
            initial begin
            $fatal(1, "Unsupported MUL_TYPE: %0d", MUL_TYPE);
        end
end
    endcase
    assign magnitude_ext = {
        {(ADD_WIDTH-PRODUCT_WIDTH+1){1'b0}},
        product[PRODUCT_WIDTH-2:0]
    };

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            product_reg <= {ADD_WIDTH{1'b0}};
        else
            product_reg <= product[PRODUCT_WIDTH-1]
                         ? -magnitude_ext
                         : magnitude_ext;
        end

    case(ADD_TYPE)
        1: begin: GEN_BRENTKUNG
        BrentKungAdder #(
            .WIDTH(ADD_WIDTH)
        ) u_add (
            .A(psum_reg[lane*ADD_WIDTH +: ADD_WIDTH]),
            .B(product_reg),
            .Cin(1'b0),
            .Sum(psum_out[lane*ADD_WIDTH +: ADD_WIDTH]),
            .Cout()
        );
        end
        default: begin : GEN_UNSUPPORTED_ADD
            initial begin
            $fatal(1, "Unsupported ADD_TYPE: %0d", ADD_TYPE);
        end
end
    endcase

    end
endgenerate


sram_banked #(
    .SRAM_ROW  (SRAM_ROW),
    .SRAM_COL  (MUL_W_WIDTH),
    .SRAM_BANK (SRAM_BANK)
) u_sram (
    .clk           (clk),
    .rst_n         (rst_n),
    .sram_ce       (sram_ce),
    .sram_we       (sram_we),
    .sram_bank_sel (sram_bank_sel),
    .sram_addr     (sram_addr),
    .sram_wdata    (sram_wdata),
    .sram_q        (weight)
);

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        data_reg   <= {MUL_NUM*MUL_A_WIDTH{1'b0}};
        weight_reg <= {MUL_W_WIDTH{1'b0}};
    end
    else begin
        data_reg   <= data_in;
        weight_reg <= weight;
    end
end

assign data_out = data_reg;


endmodule
