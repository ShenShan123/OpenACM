`timescale 1ns/1ps
module tb_pe_array_WS #(

    // SRAM configuration. Each bank currently uses one 16x8 macro.
    parameter SRAM_ROW = 16,
    parameter SRAM_COL = 8,
    parameter SRAM_BANK = 1,

    // Parallel multiplier lanes and operand widths.
    parameter MUL_NUM = 4,
    parameter MUL_A_WIDTH = 8,
    parameter MUL_W_WIDTH = 8,
    parameter MUL_TYPE = 1,
    parameter MUL_SIGNED = 1,

    // ACC_WIDTH maps to ADD_WIDTH on the pe_array instance.
    parameter ACC_WIDTH = 32,
    parameter ADD_TYPE = 1,

    // Array dimensions.
    parameter PE_ROW = 16,
    parameter PE_COL = 16
);

// Python maintains this header; compile from the generated project root with -I.
`include "ws_vectors.vh"

reg clk;
reg rst_n;

reg [((SRAM_ROW > 1) ? $clog2(SRAM_ROW) : 1)-1:0] sram_addr;
// Select a local SRAM bank inside every PE.
reg [((SRAM_BANK > 1) ? $clog2(SRAM_BANK) : 1)-1:0] sram_bank_sel;
reg [PE_ROW-1:0] sram_ce;
reg [PE_ROW-1:0] sram_we;

reg [PE_COL*MUL_W_WIDTH-1:0] weight_in;

reg [PE_ROW*MUL_NUM*MUL_A_WIDTH-1:0] data_in;
reg [PE_COL*MUL_NUM*ACC_WIDTH-1:0] psum_in;

wire [PE_COL*MUL_NUM*ACC_WIDTH-1:0] psum_out;

pe_array #(
    .PE_ROW      (PE_ROW),
    .PE_COL      (PE_COL),
    .SRAM_ROW    (SRAM_ROW),
    .SRAM_BANK   (SRAM_BANK),
    .MUL_NUM     (MUL_NUM),
    .MUL_A_WIDTH (MUL_A_WIDTH),
    .MUL_W_WIDTH (MUL_W_WIDTH),
    .MUL_TYPE    (MUL_TYPE),
    .MUL_SIGNED  (MUL_SIGNED),
    .ADD_TYPE    (ADD_TYPE),
    .ADD_WIDTH   (ACC_WIDTH)
) u_pe_array (
    .clk       (clk),
    .rst_n     (rst_n),
    .sram_addr (sram_addr),
    .sram_bank_sel (sram_bank_sel),
    .sram_ce   (sram_ce),
    .sram_we   (sram_we),
    .weight_in (weight_in),
    .data_in   (data_in),
    .psum_in   (psum_in),
    .psum_out  (psum_out)
);

always #5 clk = ~clk;

integer r;
integer c;
integer edge_id;
integer lane;
integer checked;
integer result_fd;
integer addr_id;
integer bank_id;

reg [4095:0] result_path;

reg [ACC_WIDTH-1:0] expected_word;
reg [ACC_WIDTH-1:0] actual_word;

task load_all_weights;
    integer bank;
    integer addr;
    integer row;
    integer col;
    integer index;
    begin
        // Reset computation while writing; SRAM contents are not reset.
        rst_n = 1'b0;
        data_in = 0;
        psum_in = 0;
        for (bank = 0; bank < SRAM_BANK; bank = bank + 1) begin
            for (addr = 0; addr < SRAM_ROW; addr = addr + 1) begin
                for (row = 0; row < PE_ROW; row = row + 1) begin
                    @(negedge clk);
                    sram_bank_sel = bank;
                    sram_addr = addr;
                    sram_ce = 0;
                    sram_we = 0;
                    weight_in = 0;
                    sram_ce[row] = 1'b1;
                    sram_we[row] = 1'b1;
                    for (col = 0; col < PE_COL; col = col + 1) begin
                        index = ((bank*SRAM_ROW+addr)*PE_ROW+row)*PE_COL+col;
                        weight_in[col*MUL_W_WIDTH +: MUL_W_WIDTH] =
                            ws_weight_mem[index];
                    end
                    @(posedge clk);
                    #1;
                end
                $display("WEIGHT WRITE: bank=%0d addr=%0d completed", bank, addr);
            end
        end
        @(negedge clk);
        sram_ce = 0;
        sram_we = 0;
        weight_in = 0;
    end
endtask

task select_weights;
    input integer bank;
    input integer addr;
    begin
        // Clear previous computation and stop SRAM access first.
        @(negedge clk);
        rst_n = 1'b0;
        data_in = 0;
        psum_in = 0;
        sram_ce = 0;
        sram_we = 0;
        sram_bank_sel = bank;
        sram_addr = addr;
        @(posedge clk);
        #1;

        // Release reset BEFORE reading so read_bank_q can select a nonzero bank.
        @(negedge clk);
        rst_n = 1'b1;
        sram_ce = {PE_ROW{1'b1}};
        @(posedge clk);
        #1;  // SRAM read data and read_bank_q have updated.
        @(posedge clk);
        #1;  // Each PE has captured the selected weight in weight_reg.

        @(negedge clk);
        sram_ce = 0;
        sram_we = 0;
        $display("WEIGHT SELECTED: bank=%0d addr=%0d", bank, addr);
    end
endtask

task run_address;
    input integer bank;
    input integer addr;

    integer cycle_id;
    integer row;
    integer col;
    integer lane_id;
    integer t;
    integer index;

    reg [ACC_WIDTH-1:0] sample_word;

    begin
        // Read weights at this address and wait for the PE registers to become ready.
        select_weights(bank, addr);

        // Include both input injection and pipeline drain cycles.
        for (cycle_id = 1;
             cycle_id <= WS_TRANSACTIONS + PE_ROW + PE_COL;
             cycle_id = cycle_id + 1) begin

            @(negedge clk);

            // Drive zero into positions with no scheduled input.
            data_in = 0;
            psum_in = 0;

            // Part 1: schedule activations for each row.
            for (row = 0; row < PE_ROW; row = row + 1) begin
                t = cycle_id - row - 1;

                if (t >= 0 && t < WS_TRANSACTIONS) begin
                    for (lane_id = 0; lane_id < MUL_NUM;
                         lane_id = lane_id + 1) begin

                        index =
                            (((bank*SRAM_ROW+addr)*WS_TRANSACTIONS+t)*PE_ROW+row)
                            *MUL_NUM+lane_id;

                        data_in[
                            (row*MUL_NUM+lane_id)*MUL_A_WIDTH
                            +: MUL_A_WIDTH
                        ] = ws_activation_mem[index];
                    end
                end
            end

            // Part 2: schedule initial partial sums for each column.
            for (col = 0; col < PE_COL; col = col + 1) begin
                t = cycle_id - col - 2;

                if (t >= 0 && t < WS_TRANSACTIONS) begin
                    for (lane_id = 0; lane_id < MUL_NUM;
                         lane_id = lane_id + 1) begin

                        index =
                            (((bank*SRAM_ROW+addr)*WS_TRANSACTIONS+t)*PE_COL+col)
                            *MUL_NUM+lane_id;

                        psum_in[
                            (col*MUL_NUM+lane_id)*ACC_WIDTH
                            +: ACC_WIDTH
                        ] = ws_psum_mem[index];
                    end
                end
            end

            // The DUT samples on the rising edge; wait for outputs to settle.
            @(posedge clk);
            #1;

            // Part 3: record the transaction expected at this cycle.
            for (col = 0; col < PE_COL; col = col + 1) begin
                t = cycle_id - PE_ROW - col - 1;

                if (t >= 0 && t < WS_TRANSACTIONS) begin
                    for (lane_id = 0; lane_id < MUL_NUM;
                         lane_id = lane_id + 1) begin

                        sample_word = psum_out[
                            (col*MUL_NUM+lane_id)*ACC_WIDTH
                            +: ACC_WIDTH
                        ];

                        $fdisplay(
                            result_fd,
                            "R %0d %0d %0d %0d %0d %0d %h",
                            bank, addr, t, col, lane_id,
                            cycle_id, sample_word
                        );

                        checked = checked + 1;
                    end
                end
            end
        end

        $display("ADDRESS EXECUTED: bank=%0d addr=%0d", bank, addr);
    end
endtask

initial begin
    clk = 0;
    rst_n = 0;

    sram_addr = 0;
    sram_bank_sel = 0;
    sram_ce = 0;
    sram_we = 0;
    weight_in = 0;

    data_in = 0;
    psum_in = 0;
    checked = 0;

    if (SRAM_BANK != WS_VECTOR_BANKS)
        $fatal(1, "Vector bank count differs from TB: vectors=%0d TB=%0d",
               WS_VECTOR_BANKS, SRAM_BANK);
    if (WS_EXPECTED_COUNT !=
        SRAM_BANK*SRAM_ROW*WS_TRANSACTIONS*PE_COL*MUL_NUM)
        $fatal(1, "Vector output count differs from TB configuration");

    // Python supplies the result path for the current verification run.
    if (!$value$plusargs("RESULT_FILE=%s", result_path))
        $fatal(1, "Missing +RESULT_FILE");

    result_fd = $fopen(result_path, "w");

    if (result_fd == 0)
        $fatal(1, "Cannot open result file");

    $fdisplay(result_fd, "WS_RESULT_V2");

    // Load Python-generated vectors into TB arrays.
    ws_load_vectors;

    repeat (2) @(negedge clk);

    // Write TB weight vectors into the DUT SRAM through its ports.
    load_all_weights;

    $display("ALL WEIGHT WRITES COMPLETED");

    // Traverse every bank/address; result records include the bank index.
    for (bank_id = 0; bank_id < SRAM_BANK; bank_id = bank_id + 1) begin
        for (addr_id = 0; addr_id < SRAM_ROW; addr_id = addr_id + 1) begin
            run_address(bank_id, addr_id);
        end
        $display("BANK EXECUTED: bank=%0d", bank_id);
    end

    // Check record completeness; Python compares the numerical values.
    if (checked != WS_EXPECTED_COUNT)
        $fatal(1, "Wrong output count: expected=%0d actual=%0d",
               WS_EXPECTED_COUNT, checked);

    $fdisplay(result_fd, "DONE %0d", checked);
    $fclose(result_fd);

    $display("SIMULATION COMPLETED: recorded=%0d", checked);
    $finish;

end

endmodule
