`timescale 1ns/1ps
module tb_pe_array_OS #(
    parameter SRAM_ROW = 16,
    parameter SRAM_COL = 8,
    parameter SRAM_BANK = 1,
    parameter MUL_NUM = 4,
    parameter MUL_A_WIDTH = 8,
    parameter MUL_W_WIDTH = 8,
    parameter MUL_TYPE = 1,
    parameter MUL_SIGNED = 1,
    parameter ACC_WIDTH = 32,
    parameter ADD_TYPE = 1,
    parameter PE_ROW = 16,
    parameter PE_COL = 16
);

`include "os_vectors.vh"
reg clk;
reg rst_n;
reg [((SRAM_ROW > 1) ? $clog2(SRAM_ROW) : 1)-1:0] sram_addr;
// Select the SRAM bank inside each PE; sram_ce separately selects a PE row.
reg [((SRAM_BANK > 1) ? $clog2(SRAM_BANK) : 1)-1:0] sram_bank_sel;
reg [PE_ROW-1:0] sram_ce;
reg [PE_ROW-1:0] sram_we;
reg [PE_COL*MUL_W_WIDTH-1:0] weight_in;
reg [PE_ROW*MUL_NUM*MUL_A_WIDTH-1:0] data_in;
reg step;
reg acc_clear;
wire busy;

wire [PE_ROW*PE_COL*MUL_NUM*ACC_WIDTH-1:0] psum_out;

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
    .step      (step),
    .acc_clear (acc_clear),

    .busy      (busy),
    .psum_out  (psum_out)
);

always #5 clk = ~clk;

task load_all_weights;
    integer storage_row;
    integer bank;
    integer addr;
    integer col;
    integer index;

    begin
        rst_n = 0;
        step = 0;
        acc_clear = 0;
        data_in = 0;

        // Match weights[storage_row][bank][addr][col] in verify_os.py.
        for (storage_row = 0; storage_row < PE_ROW;
             storage_row = storage_row + 1) begin
            for (bank = 0; bank < SRAM_BANK; bank = bank + 1) begin
                for (addr = 0; addr < SRAM_ROW; addr = addr + 1) begin
                    @(negedge clk);
                    sram_bank_sel = bank;
                    sram_addr = addr;
                    sram_ce = 0;
                    sram_we = 0;
                    weight_in = 0;
                    sram_ce[storage_row] = 1'b1;
                    sram_we[storage_row] = 1'b1;

                    for (col = 0; col < PE_COL; col = col + 1) begin
                        index =
                            ((storage_row*SRAM_BANK+bank)*SRAM_ROW+addr)
                            *PE_COL+col;
                        weight_in[
                            col*MUL_W_WIDTH +: MUL_W_WIDTH
                        ] = os_weight_mem[index];
                    end
                    @(posedge clk);
                    #1;
                end
                $display("WEIGHT BANK LOADED: storage_row=%0d bank=%0d",
                         storage_row, bank);
            end
        end
        @(negedge clk);
        sram_ce = 0;
        sram_we = 0;
        weight_in = 0;

        $display("ALL WEIGHT WRITES COMPLETED: words=%0d",
                 PE_ROW*SRAM_BANK*SRAM_ROW*PE_COL);
    end
endtask

task run_requests;
    integer k;
    integer storage_row;
    integer bank;
    integer addr;
    integer row;
    integer lane;
    integer index;
    integer drain_cycles;

    begin

        @(negedge clk);
        rst_n = 1;
        acc_clear = 1;
        step = 0;
        sram_ce = 0;
        sram_we = 0;
        data_in = 0;

        @(posedge clk);
        #1;

        @(negedge clk);
        acc_clear = 0;

        for (k = 0; k < OS_K_COUNT; k = k + 1) begin
            @(negedge clk);
            // k identifies one physical storage row, local bank and address.
            storage_row = k / (SRAM_BANK * SRAM_ROW);
            bank = (k / SRAM_ROW) % SRAM_BANK;
            addr = k % SRAM_ROW;
            sram_bank_sel = bank;
            sram_addr = addr;
            sram_ce = 0;
            sram_ce[storage_row] = 1'b1;
            sram_we = 0;
            weight_in = 0;
            data_in = 0;

            for (row = 0; row < PE_ROW; row = row + 1) begin
                for (lane = 0; lane < MUL_NUM; lane = lane + 1) begin
                    index =
                        (k*PE_ROW + row)*MUL_NUM + lane;

                    data_in[
                        (row*MUL_NUM + lane)*MUL_A_WIDTH
                        +: MUL_A_WIDTH
                    ] = os_activation_mem[index];
                end
            end

            step = 1;

            @(posedge clk);
            #1;
        end

        @(negedge clk);
        step = 0;
        sram_ce = 0;
        sram_we = 0;
        data_in = 0;
        drain_cycles = 0;

        while ((busy !== 1'b0) &&
               (drain_cycles < PE_COL + 4)) begin
            @(posedge clk);
            #1;
            drain_cycles = drain_cycles + 1;
        end

        if (busy !== 1'b0)
            $fatal(1, "Pipeline did not drain: busy=%b", busy);

        $display("OS REQUESTS COMPLETED: requests=%0d",
                 OS_K_COUNT);
    end
endtask

task test_inflight_clear;
    integer row;
    integer lane;
    integer index;

    begin
        // Initialize the accumulators first.
        @(negedge clk);
        rst_n = 1;
        acc_clear = 1;
        step = 0;
        sram_ce = 0;
        sram_we = 0;
        data_in = 0;

        @(posedge clk);
        #1;

        @(negedge clk);
        acc_clear = 0;

        // Request 0: physical storage row 0, local bank 0, address 0.
        sram_bank_sel = 0;
        sram_addr = 0;
        sram_ce = 0;
        sram_ce[0] = 1;
        sram_we = 0;
        data_in = 0;

        for (row = 0; row < PE_ROW; row = row + 1) begin
            for (lane = 0; lane < MUL_NUM; lane = lane + 1) begin
                index = row*MUL_NUM + lane;

                data_in[
                    (row*MUL_NUM + lane)*MUL_A_WIDTH
                    +: MUL_A_WIDTH
                ] = os_activation_mem[index];
            end
        end

        step = 1;

        @(posedge clk);
        #1;

        if (busy !== 1'b1)
            $fatal(1, "Expected busy=1 after accepted request");

        // Clear while a request is still in flight.
        @(negedge clk);
        step = 0;
        acc_clear = 1;
        sram_ce = 0;
        data_in = 0;

        @(posedge clk);
        #1;

        if (busy !== 1'b0)
            $fatal(1, "acc_clear did not flush busy pipeline");

        if (psum_out !== {PE_ROW*PE_COL*MUL_NUM*ACC_WIDTH{1'b0}})
            $fatal(1, "acc_clear did not clear all partial sums");

        @(negedge clk);
        acc_clear = 0;

        // Do not clear or reset again; verify that flushed requests do not resume accumulation.
        repeat (PE_COL + 4) begin
            @(posedge clk);
            #1;
            if (busy !== 1'b0 ||
                psum_out !== {PE_ROW*PE_COL*MUL_NUM*ACC_WIDTH{1'b0}})
                $fatal(1, "Stale request survived in-flight clear");
        end

        $display("IN-FLIGHT CLEAR PASS: pipeline and accumulators cleared");
    end
endtask

task test_inflight_reset;
    integer row;
    integer lane;
    integer index;

    begin
        // Initialize the accumulators first.
        @(negedge clk);
        rst_n = 1;
        acc_clear = 1;
        step = 0;
        sram_ce = 0;
        sram_we = 0;
        data_in = 0;

        @(posedge clk);
        #1;

        @(negedge clk);
        acc_clear = 0;

        // Request 0: physical storage row 0, local bank 0, address 0.
        sram_bank_sel = 0;
        sram_addr = 0;
        sram_ce = 0;
        sram_ce[0] = 1;
        sram_we = 0;
        data_in = 0;

        for (row = 0; row < PE_ROW; row = row + 1) begin
            for (lane = 0; lane < MUL_NUM; lane = lane + 1) begin
                index = row*MUL_NUM + lane;

                data_in[
                    (row*MUL_NUM + lane)*MUL_A_WIDTH
                    +: MUL_A_WIDTH
                ] = os_activation_mem[index];
            end
        end

        step = 1;

        @(posedge clk);
        #1;

        if (busy !== 1'b1)
            $fatal(1, "Expected busy=1 after accepted request");

        // Assert reset with an in-flight request; do not substitute acc_clear for reset.
        @(negedge clk);
        step = 0;
        acc_clear = 0;
        sram_ce = 0;
        sram_we = 0;
        data_in = 0;
        rst_n = 0;

        // Asynchronous reset must clear compute state before the next rising edge.
        #1;
        if (busy !== 1'b0)
            $fatal(1, "Asynchronous reset did not clear busy");
        if (psum_out !== {PE_ROW*PE_COL*MUL_NUM*ACC_WIDTH{1'b0}})
            $fatal(1, "Asynchronous reset did not clear all partial sums");

        @(posedge clk);
        #1;
        if (busy !== 1'b0 ||
            psum_out !== {PE_ROW*PE_COL*MUL_NUM*ACC_WIDTH{1'b0}})
            $fatal(1, "Computation state changed while reset was asserted");

        @(negedge clk);
        rst_n = 1;

        // After release, issue no request or clear; verify that old requests do not resume.
        repeat (PE_COL + 4) begin
            @(posedge clk);
            #1;
            if (busy !== 1'b0 ||
                psum_out !== {PE_ROW*PE_COL*MUL_NUM*ACC_WIDTH{1'b0}})
                $fatal(1, "Stale request survived in-flight reset");
        end

        $display("IN-FLIGHT RESET PASS: pipeline and accumulators cleared");
    end
endtask

task save_results;
    integer result_fd;
    integer row;
    integer col;
    integer lane;
    integer index;
    integer recorded;

    reg [4095:0] result_path;
    reg [ACC_WIDTH-1:0] actual_word;

    begin
        // Python supplies the result-file path when launching vvp.
        if (!$value$plusargs("RESULT_FILE=%s", result_path))
            $fatal(1, "Missing +RESULT_FILE");

        result_fd = $fopen(result_path, "w");

        if (result_fd == 0)
            $fatal(1, "Cannot open result file");

        $fdisplay(result_fd, "OS_RESULT_V1");

        recorded = 0;

        for (row = 0; row < PE_ROW; row = row + 1) begin
            for (col = 0; col < PE_COL; col = col + 1) begin
                for (lane = 0; lane < MUL_NUM; lane = lane + 1) begin
                    index =
                        (row*PE_COL + col)*MUL_NUM + lane;

                    actual_word = psum_out[
                        index*ACC_WIDTH +: ACC_WIDTH
                    ];

                    // A result containing X or Z is not a valid numerical output.
                    if ((^actual_word) === 1'bx)
                        $fatal(
                            1,
                            "Unknown output: row=%0d col=%0d lane=%0d",
                            row, col, lane
                        );

                    $fdisplay(
                        result_fd,
                        "R %0d %0d %0d %h",
                        row, col, lane, actual_word
                    );

                    recorded = recorded + 1;
                end
            end
        end

        if (recorded != OS_EXPECTED_COUNT)
            $fatal(
                1,
                "Wrong output count: expected=%0d actual=%0d",
                OS_EXPECTED_COUNT, recorded
            );

        $fdisplay(result_fd, "DONE %0d", recorded);
        $fclose(result_fd);

        $display("OS RESULTS SAVED: outputs=%0d", recorded);
    end
endtask

initial begin
    clk = 0;
    rst_n = 0;

    sram_bank_sel = 0;
    sram_addr = 0;
    sram_ce = 0;
    sram_we = 0;
    weight_in = 0;

    data_in = 0;
    step = 0;
    acc_clear = 0;

    // Catch a stale Python header before accessing its vector arrays.
    if (SRAM_BANK != OS_VECTOR_BANKS)
        $fatal(1, "Bank count mismatch: TB=%0d vectors=%0d",
               SRAM_BANK, OS_VECTOR_BANKS);
    if (OS_K_COUNT != PE_ROW*SRAM_BANK*SRAM_ROW)
        $fatal(1, "Request count does not match TB configuration");
    if (OS_EXPECTED_COUNT != PE_ROW*PE_COL*MUL_NUM)
        $fatal(1, "Output count does not match TB configuration");

    os_load_vectors;

    repeat (2) @(negedge clk);

    load_all_weights;

    // Issue one request, then clear it while it is in flight.
    test_inflight_clear;

    // Reset compute state, preserve SRAM, and compute again without reloading weights.
    test_inflight_reset;

    // Recompute the complete request sequence; run_requests clears the accumulators first.
    run_requests;
    save_results;

    $display("OS SIMULATION COMPLETED; numerical comparison is done by Python.");
    $finish;
end

endmodule
