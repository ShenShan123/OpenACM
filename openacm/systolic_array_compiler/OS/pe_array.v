`timescale 1ns/1ps
module pe_array #(
    parameter PE_ROW = 4,
    parameter PE_COL = 4,
    parameter SRAM_ROW = 16,
    parameter MUL_NUM = 4,// Configurable
    parameter MUL_A_WIDTH = 8,// Current multiplier and SRAM use 8-bit operands
    parameter MUL_W_WIDTH = 8,
    parameter MUL_TYPE = 1,
    parameter MUL_SIGNED = 1,
    parameter ADD_TYPE = 1,
    parameter ADD_WIDTH = 32,// Configurable
    parameter SRAM_BANK = 1
    
)(
    input clk, rst_n,
    input [((SRAM_ROW > 1) ? $clog2(SRAM_ROW) : 1)-1:0] sram_addr,
    input [((SRAM_BANK > 1) ? $clog2(SRAM_BANK) : 1)-1:0] sram_bank_sel,
    input [PE_ROW-1:0] sram_ce, sram_we,
    input [PE_COL*MUL_W_WIDTH-1:0] weight_in,
    input [PE_ROW*MUL_NUM*MUL_A_WIDTH-1:0] data_in,
    input step, acc_clear,
    output busy,
    output [PE_ROW*PE_COL*MUL_NUM*ADD_WIDTH-1:0] psum_out
);
    localparam NUM_PE = PE_ROW * PE_COL;
    localparam PE_DATA_WIDTH = MUL_NUM * MUL_A_WIDTH;
    localparam PE_PSUM_WIDTH = MUL_NUM * ADD_WIDTH;

    // Select one physical PE row per column; sram_bank_sel selects a bank inside each PE.
    wire read_req = step && !acc_clear && (sram_ce != 0) &&
                    ((sram_ce & (sram_ce - 1'b1)) == 0) && (sram_we == 0) &&
                    (sram_bank_sel < SRAM_BANK);
    reg [PE_ROW-1:0] bank_sel_q;
    reg [PE_ROW*PE_DATA_WIDTH-1:0] data_q;
    reg [PE_COL+2:0] busy_pipe;
    assign busy = |busy_pipe;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            bank_sel_q <= 0; data_q <= 0; busy_pipe <= 0;
        end else if (acc_clear) begin
            bank_sel_q <= 0; data_q <= 0; busy_pipe <= 0;
        end else begin
            bank_sel_q <= read_req ? sram_ce : {PE_ROW{1'b0}};
            data_q <= data_in;
            busy_pipe <= {busy_pipe[PE_COL+1:0], read_req};
        end
    end
    wire [NUM_PE*MUL_W_WIDTH-1:0] sram_q;
    wire [PE_COL*MUL_W_WIDTH-1:0] column_weight;
    wire [NUM_PE*PE_DATA_WIDTH-1:0] data_wire;
    wire [NUM_PE-1:0] valid_wire;
    genvar col, row;
    generate
        for (col=0; col<PE_COL; col=col+1) begin : GEN_WEIGHT
            reg [MUL_W_WIDTH-1:0] selected_weight;
            integer b;
            always @* begin
                selected_weight = {MUL_W_WIDTH{1'b0}};
                for (b=0; b<PE_ROW; b=b+1)
                    if (bank_sel_q[b])
                        selected_weight = sram_q[(b*PE_COL+col)*MUL_W_WIDTH +: MUL_W_WIDTH];
            end
            // Activation advances one column per clock. Match its skew.
            
            if (col == 0) begin : NO_DELAY
                assign column_weight[col*MUL_W_WIDTH +: MUL_W_WIDTH] = selected_weight;
            end else begin : DELAY_WEIGHT
                reg [MUL_W_WIDTH-1:0] delay_q [0:col-1];
                integer d;
                always @(posedge clk or negedge rst_n) begin
                    if (!rst_n) begin
                        for (d=0; d<col; d=d+1) delay_q[d] <= 0;
                    end else begin
                        delay_q[0] <= selected_weight;
                        for (d=1; d<col; d=d+1) delay_q[d] <= delay_q[d-1];
                    end
                end
                assign column_weight[col*MUL_W_WIDTH +: MUL_W_WIDTH] = delay_q[col-1];
            end
        end
        for (row=0; row<PE_ROW; row=row+1) begin : GEN_ROW
            for (col=0; col<PE_COL; col=col+1) begin : GEN_COL
                wire [PE_DATA_WIDTH-1:0] act_in;
                wire v_in;
                if (col == 0) begin : FIRST
                    assign act_in = data_q[row*PE_DATA_WIDTH +: PE_DATA_WIDTH];
                    assign v_in = busy_pipe[0];
                end else begin : NEXT
                    assign act_in = data_wire[(row*PE_COL+col-1)*PE_DATA_WIDTH +: PE_DATA_WIDTH];
                    assign v_in = valid_wire[row*PE_COL+col-1];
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
                    .clk(clk), .rst_n(rst_n),
                    .sram_ce(sram_ce[row] && (sram_we[row] || read_req)),
                    .sram_we(sram_we[row]), .sram_addr(sram_addr),
                    .sram_bank_sel(sram_bank_sel),
                    .sram_wdata(weight_in[col*MUL_W_WIDTH +: MUL_W_WIDTH]),
                    .shared_weight(column_weight[col*MUL_W_WIDTH +: MUL_W_WIDTH]),
                    .data_in(act_in), .valid_in(v_in), .acc_clear(acc_clear),
                    .sram_q(sram_q[(row*PE_COL+col)*MUL_W_WIDTH +: MUL_W_WIDTH]),
                    .data_out(data_wire[(row*PE_COL+col)*PE_DATA_WIDTH +: PE_DATA_WIDTH]),
                    .valid_out(valid_wire[row*PE_COL+col]),
                    .psum_out(psum_out[(row*PE_COL+col)*PE_PSUM_WIDTH +: PE_PSUM_WIDTH])
                );
            end
        end
    endgenerate
endmodule
