`timescale 1ns/1ps

// OS keeps partial sums in local registers; no external psum preload is added.
module pe_1sram_4mul #(
    parameter SRAM_ROW = 16,
    parameter MUL_NUM = 4,
    parameter MUL_A_WIDTH = 8,
    parameter MUL_W_WIDTH = 8,
    parameter MUL_TYPE = 1,
    parameter MUL_SIGNED = 1,
    parameter ADD_TYPE = 1,
    parameter ADD_WIDTH = 32,
    parameter SRAM_BANK = 1
)(
    input clk,
    input rst_n,

    input sram_ce,
    input sram_we,
    input [((SRAM_BANK > 1) ? $clog2(SRAM_BANK) : 1)-1:0] sram_bank_sel,
    input [((SRAM_ROW > 1) ? $clog2(SRAM_ROW) : 1)-1:0] sram_addr,
    input [MUL_W_WIDTH-1:0] sram_wdata,

    input [MUL_NUM*MUL_A_WIDTH-1:0] data_in,
    input [MUL_W_WIDTH-1:0] shared_weight,
    input valid_in,
    input acc_clear,

    output [MUL_W_WIDTH-1:0] sram_q,
    output valid_out,
    output [MUL_NUM*MUL_A_WIDTH-1:0] data_out,
    output [MUL_NUM*ADD_WIDTH-1:0] psum_out
);

localparam PRODUCT_WIDTH = MUL_A_WIDTH + MUL_W_WIDTH;
localparam DATA_WIDTH = MUL_NUM * MUL_A_WIDTH;
localparam PSUM_WIDTH = MUL_NUM * ADD_WIDTH;

// Current arithmetic uses 8-bit sign-magnitude operands and wrapped sums.
// Each bank uses one rfsp16x8 SRAM; sram_banked selects the local read output.

wire [MUL_W_WIDTH-1:0] weight;
reg [MUL_W_WIDTH-1:0] weight_reg;
reg [DATA_WIDTH-1:0] data_reg;
reg [PSUM_WIDTH-1:0] psum_reg;
wire [PSUM_WIDTH-1:0] psum_next;
reg data_valid;
reg product_valid;

assign sram_q = weight;
assign valid_out = data_valid;
assign data_out = data_reg;
assign psum_out = psum_reg;

// Local SRAM storage is exposed to the array for column weight selection.
// Arithmetic uses shared_weight, exactly as in the original OS PE.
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

// Stage 1: capture activations and the column-shared weight.
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        data_reg <= {DATA_WIDTH{1'b0}};
        weight_reg <= {MUL_W_WIDTH{1'b0}};
    end else begin
        data_reg <= data_in;
        weight_reg <= shared_weight;
    end
end

always @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        data_valid <= 1'b0;
    else if (acc_clear)
        data_valid <= 1'b0;
    else
        data_valid <= valid_in;
end

// Advance validity with the product register; preserve clear priority.
// The accumulator consumes the PREVIOUS product_valid/product_reg values.
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        product_valid <= 1'b0;
        psum_reg <= {PSUM_WIDTH{1'b0}};
    end else begin
        product_valid <= acc_clear ? 1'b0 : data_valid;
        if (acc_clear)
            psum_reg <= {PSUM_WIDTH{1'b0}};
        else if (product_valid)
            psum_reg <= psum_next;
    end
end

genvar lane;
generate
    for (lane = 0; lane < MUL_NUM; lane = lane + 1) begin : GEN_MUL
        wire [PRODUCT_WIDTH-1:0] product;
        wire [ADD_WIDTH-1:0] magnitude_ext;
        reg [ADD_WIDTH-1:0] product_reg;

        case (MUL_TYPE)
            1: begin : GEN_EXACT
                Exact_8bit u_mul (
                    .N1(data_reg[lane*MUL_A_WIDTH +: MUL_A_WIDTH]),
                    .N2(weight_reg),
                    .P_APPROX(product)
                );
            end
            default: begin : GEN_UNSUPPORTED_MUL
                initial $fatal(1, "Unsupported MUL_TYPE: %0d", MUL_TYPE);
            end
        endcase

        assign magnitude_ext = {
            {(ADD_WIDTH-PRODUCT_WIDTH+1){1'b0}},
            product[PRODUCT_WIDTH-2:0]
        };

        // Stage 2: convert the sign-magnitude product to ADD_WIDTH-bit two's complement.
        always @(posedge clk or negedge rst_n) begin
            if (!rst_n)
                product_reg <= {ADD_WIDTH{1'b0}};
            else
                product_reg <= product[PRODUCT_WIDTH-1]
                             ? -magnitude_ext : magnitude_ext;
        end

        case (ADD_TYPE)
            1: begin : GEN_BRENTKUNG
                BrentKungAdder #(
                    .WIDTH(ADD_WIDTH)
                ) u_add (
                    .A(psum_reg[lane*ADD_WIDTH +: ADD_WIDTH]),
                    .B(product_reg),
                    .Cin(1'b0),
                    .Sum(psum_next[lane*ADD_WIDTH +: ADD_WIDTH]),
                    .Cout()
                );
            end
            default: begin : GEN_UNSUPPORTED_ADD
                initial $fatal(1, "Unsupported ADD_TYPE: %0d", ADD_TYPE);
            end
        endcase
    end
endgenerate

endmodule
