`timescale 1ns/1ps

module sram_multiplier_system #(
    parameter ID_WIDTH = 4,

    parameter PE_ROW = 16,
    parameter PE_COL = 16,

    parameter SRAM_ROW  = 16,
    parameter SRAM_BANK = 1,

    parameter MUL_NUM     = 4,
    parameter MUL_A_WIDTH = 8,
    parameter MUL_W_WIDTH = 8,
    parameter MUL_TYPE    = 1,
    parameter MUL_SIGNED  = 1,

    parameter ADD_TYPE  = 1,
    parameter ADD_WIDTH = 32
)(
    input  wire                    clk,
    input  wire                    rst_n,

    // ============================================================
    // AXI Write Address Channel
    // ============================================================
    input  wire [31:0]             s_axi_awaddr,
    input  wire [ID_WIDTH-1:0]     s_axi_awid,
    input  wire [7:0]              s_axi_awlen,
    input  wire [2:0]              s_axi_awsize,
    input  wire [1:0]              s_axi_awburst,
    input  wire                    s_axi_awvalid,
    output wire                    s_axi_awready,

    // ============================================================
    // AXI Write Data Channel
    // ============================================================
    input  wire [63:0]             s_axi_wdata,
    input  wire [7:0]              s_axi_wstrb,
    input  wire                    s_axi_wlast,
    input  wire                    s_axi_wvalid,
    output wire                    s_axi_wready,

    // ============================================================
    // AXI Write Response Channel
    // ============================================================
    output reg  [1:0]              s_axi_bresp,
    output reg  [ID_WIDTH-1:0]     s_axi_bid,
    output reg                     s_axi_bvalid,
    input  wire                    s_axi_bready,

    // ============================================================
    // AXI Read Address Channel
    // ============================================================
    input  wire [31:0]             s_axi_araddr,
    input  wire [ID_WIDTH-1:0]     s_axi_arid,
    input  wire [7:0]              s_axi_arlen,
    input  wire [2:0]              s_axi_arsize,
    input  wire [1:0]              s_axi_arburst,
    input  wire                    s_axi_arvalid,
    output wire                    s_axi_arready,

    // ============================================================
    // AXI Read Data Channel
    // ============================================================
    output reg  [63:0]             s_axi_rdata,
    output reg  [1:0]              s_axi_rresp,
    output reg  [ID_WIDTH-1:0]     s_axi_rid,
    output reg                     s_axi_rlast,
    output reg                     s_axi_rvalid,
    input  wire                    s_axi_rready
);


    // ============================================================
    // Width definition
    // ============================================================

    localparam WEIGHT_WIDTH = PE_COL * MUL_W_WIDTH;

    localparam DATA_WIDTH = PE_ROW * MUL_NUM * MUL_A_WIDTH;

    // OS exposes accumulators from every PE.
    localparam PSUM_WIDTH = PE_ROW * PE_COL * MUL_NUM * ADD_WIDTH;

    localparam PE_DATA_WIDTH = MUL_NUM * MUL_A_WIDTH;
    localparam PE_PSUM_WIDTH = MUL_NUM * ADD_WIDTH;

    localparam SRAM_ADDR_WIDTH = (SRAM_ROW > 1) ? $clog2(SRAM_ROW) : 1;

    localparam BANK_SEL_WIDTH = (SRAM_BANK > 1) ? $clog2(SRAM_BANK) : 1;

    // Round buffer widths up to multiples of 64 bits.
    localparam WEIGHT_BUFFER_WIDTH = ((WEIGHT_WIDTH + 63) / 64) * 64;

    localparam DATA_BUFFER_WIDTH = ((DATA_WIDTH + 63) / 64) * 64;

    localparam PSUM_BUFFER_WIDTH = ((PSUM_WIDTH + 63) / 64) * 64;


    // ============================================================
    // MMIO Register Map
    //
    // 0x000 : SRAM_ADDR
    // 0x008 : SRAM_CE
    // 0x010 : SRAM_WE       one-cycle pulse
    // 0x018 : SRAM_BANK_SEL
    //
    // 0x020 : WEIGHT_IN base, rounded to 64-bit words
    // 0x100 : DATA_IN base, rounded to 64-bit words
    // 0x200 : Reserved; OS has no external PSUM_IN
    // 0x400 : PSUM_OUT base, all PE accumulators
    //
    // 0xF00 : START
    //         Write bit 0 = 1 to request one multiply-accumulate step.
    //
    // 0xF08 : STATUS
    //         Bit 0: BUSY
    //         Bit 1: DONE
    //
    // 0xF10 : CLEAR
    //         Write bit 0 = 1 to request accumulator/pipeline clear.
    //
    // ============================================================


    // ============================================================
    // PE Array control / input registers
    // ============================================================

    reg [SRAM_ADDR_WIDTH-1:0] sram_addr_reg;
    reg [BANK_SEL_WIDTH-1:0]  sram_bank_sel_reg;

    reg [PE_ROW-1:0] sram_ce_reg;
    reg [PE_ROW-1:0] sram_we_reg;

    reg [WEIGHT_BUFFER_WIDTH-1:0] weight_reg;
    reg [DATA_BUFFER_WIDTH-1:0]   data_reg;

    // AXI command pulses, matching the WS START convention.
    reg start_pulse;
    reg clear_pulse;

    // Driven by the controller output logic below.
    reg array_step;
    reg array_acc_clear;

    // Array pipeline status and accumulator outputs.




    // ============================================================
    // PE Array output
    //
    // The controller captures a snapshot after the pipeline drains.
    // Software reads the saved result after DONE is asserted.
    // ============================================================

    wire array_busy;
    wire [PSUM_WIDTH-1:0] psum_out_wire;
    wire [WEIGHT_BUFFER_WIDTH-1:0] weight_read_wire;
    wire [DATA_BUFFER_WIDTH-1:0]   data_read_wire;
    wire [PSUM_BUFFER_WIDTH-1:0]   psum_out_read_wire;

    assign weight_read_wire = weight_reg[WEIGHT_WIDTH-1:0];

    assign data_read_wire = data_reg[DATA_WIDTH-1:0];

    assign psum_out_read_wire = result_reg;

    // ============================================================
    // Controller states
    // ============================================================
    localparam [1:0] ST_IDLE  = 2'd0;
    localparam [1:0] ST_STEP  = 2'd1;
    localparam [1:0] ST_WAIT  = 2'd2;
    localparam [1:0] ST_CLEAR = 2'd3;

    reg [1:0] state;

    wire busy;
    reg done;

    reg [PSUM_WIDTH-1:0] result_reg;

    assign busy = (state != ST_IDLE) ||
                start_pulse ||
                clear_pulse ||
                array_busy;


    // The START configuration must match pe_array.read_req:
    // select exactly one SRAM row, a valid bank, and no SRAM write.
    // This validates START; the Bank register write itself is unchanged.
    wire start_config_valid;
    assign start_config_valid =
        (sram_ce_reg != {PE_ROW{1'b0}}) &&
        ((sram_ce_reg & (sram_ce_reg - 1'b1)) == 0) &&
        (sram_we_reg == {PE_ROW{1'b0}}) &&
        (sram_bank_sel_reg < SRAM_BANK) &&
        (sram_addr_reg < SRAM_ROW);

    // ============================================================
    // Controller output logic
    // ============================================================

    always @(*) begin

        array_step      = 1'b0;
        array_acc_clear = 1'b0;

        case (state)

            ST_STEP: begin
                array_step = 1'b1;
            end

            ST_CLEAR: begin
                array_acc_clear = 1'b1;
            end

            default: begin
                // Keep both controls low.
            end

        endcase

    end

    // ============================================================
    // Controller state and result registers
    // ============================================================

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            state      <= ST_IDLE;
            done       <= 1'b0;
            result_reg <= {PSUM_WIDTH{1'b0}};

        end
        else begin

            case (state)

                ST_IDLE: begin

                    // CLEAR has priority if both pulses are asserted.
                    if (clear_pulse) begin
                        done  <= 1'b0;
                        state <= ST_CLEAR;
                    end
                    else if (start_pulse) begin
                        done  <= 1'b0;
                        state <= ST_STEP;
                    end

                end

                ST_STEP: begin

                    // The array samples step=1 on this edge.
                    // Its busy becomes active after this edge.
                    state <= ST_WAIT;

                end

                ST_WAIT: begin

                    // For an accepted START, the first WAIT edge sees
                    // array_busy=1. Capture only after it returns low.
                    if (!array_busy) begin
                        result_reg <= psum_out_wire;
                        done       <= 1'b1;
                        state      <= ST_IDLE;
                    end

                end

                ST_CLEAR: begin

                    // The array samples acc_clear=1 on this edge.
                    result_reg <= {PSUM_WIDTH{1'b0}};
                    done       <= 1'b0;
                    state      <= ST_IDLE;

                end

                default: begin

                    state      <= ST_IDLE;
                    done       <= 1'b0;
                    result_reg <= {PSUM_WIDTH{1'b0}};

                end

            endcase

        end

    end


    // ============================================================
    // PE Array
    // ============================================================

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
        .ADD_WIDTH   (ADD_WIDTH)
    ) u_pe_array (
        .clk           (clk),
        .rst_n         (rst_n),

        .sram_addr     (sram_addr_reg),
        .sram_bank_sel (sram_bank_sel_reg),
        .sram_ce       (sram_ce_reg),
        .sram_we       (sram_we_reg),

        .weight_in     (weight_reg[WEIGHT_WIDTH-1:0]),
        .data_in       (data_reg[DATA_WIDTH-1:0]),

        .step          (array_step),
        .acc_clear     (array_acc_clear),
        .busy          (array_busy),

        .psum_out      (psum_out_wire)
    );


    // ============================================================
    // AXI Write Channel Buffer
    //
    // AW and W are independent AXI channels.
    // Hold them until both have arrived.
    // ============================================================

    reg                     aw_pending;
    reg [31:0]              awaddr_reg;
    reg [ID_WIDTH-1:0]      awid_reg;
    reg [7:0]               awlen_reg;

    reg                     w_pending;
    reg [63:0]              wdata_reg;
    reg [7:0]               wstrb_reg;
    reg                     wlast_reg;


    assign s_axi_awready =
        (!aw_pending) && (!s_axi_bvalid);

    assign s_axi_wready =
        (!w_pending) && (!s_axi_bvalid);


    // ============================================================
    // 64-bit byte write helper
    // ============================================================

    function [63:0] write64;

        input [63:0] old_data;
        input [63:0] new_data;
        input [7:0]  strb;

        integer i;

        begin

            write64 = old_data;

            for (i = 0; i < 8; i = i + 1) begin

                if (strb[i])
                    write64[i*8 +: 8] =
                        new_data[i*8 +: 8];

            end

        end

    endfunction


    // ============================================================
    // AXI Write Logic
    // ============================================================

    integer write_index;

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            aw_pending <= 1'b0;
            awaddr_reg <= 32'b0;
            awid_reg   <= {ID_WIDTH{1'b0}};
            awlen_reg  <= 8'b0;

            w_pending  <= 1'b0;
            wdata_reg  <= 64'b0;
            wstrb_reg  <= 8'b0;
            wlast_reg  <= 1'b0;

            s_axi_bresp  <= 2'b00;
            s_axi_bid    <= {ID_WIDTH{1'b0}};
            s_axi_bvalid <= 1'b0;

            sram_addr_reg     <= {SRAM_ADDR_WIDTH{1'b0}};
            sram_bank_sel_reg <= {BANK_SEL_WIDTH{1'b0}};

            sram_ce_reg <= {PE_ROW{1'b0}};
            sram_we_reg <= {PE_ROW{1'b0}};

            weight_reg <= {WEIGHT_BUFFER_WIDTH{1'b0}};
            data_reg   <= {DATA_BUFFER_WIDTH{1'b0}};

            start_pulse <= 1'b0;
            clear_pulse <= 1'b0;
        end

        else begin


            // ====================================================
            // SRAM WE automatically returns to zero.
            //
            // Software only needs to write SRAM_WE once for
            // each SRAM write operation.
            // ====================================================

            sram_we_reg <= {PE_ROW{1'b0}};
            start_pulse <= 1'b0;
            clear_pulse <= 1'b0;


            // ====================================================
            // Capture AXI AW
            // ====================================================

            if (s_axi_awvalid && s_axi_awready) begin

                aw_pending <= 1'b1;

                awaddr_reg <= s_axi_awaddr;
                awid_reg   <= s_axi_awid;
                awlen_reg  <= s_axi_awlen;

            end


            // ====================================================
            // Capture AXI W
            // ====================================================

            if (s_axi_wvalid && s_axi_wready) begin

                w_pending <= 1'b1;

                wdata_reg <= s_axi_wdata;
                wstrb_reg <= s_axi_wstrb;
                wlast_reg <= s_axi_wlast;

            end


            // ====================================================
            // Execute AXI Write
            // ====================================================

            if ((!s_axi_bvalid) &&
                aw_pending &&
                w_pending) begin

                aw_pending <= 1'b0;
                w_pending  <= 1'b0;

                s_axi_bid    <= awid_reg;
                s_axi_bvalid <= 1'b1;


                // ------------------------------------------------
                // Only single-beat MMIO transaction supported
                // ------------------------------------------------

                if ((awlen_reg != 8'd0) ||
                    (!wlast_reg)) begin

                    s_axi_bresp <= 2'b10;     // SLVERR

                end

                else if (busy) begin

                    // Preserve the active request's inputs and config.
                    // Repeated START and CLEAR while busy are rejected.
                    s_axi_bresp <= 2'b10;     // SLVERR

                end

                else begin

                    s_axi_bresp <= 2'b00;     // OKAY


                    // ============================================
                    // SRAM_ADDR
                    // ============================================

                    if (awaddr_reg[11:0] == 12'h000) begin

                        sram_addr_reg <= write64(
                            sram_addr_reg,
                            wdata_reg,
                            wstrb_reg
                        );

                    end


                    // ============================================
                    // SRAM_CE
                    // ============================================

                    else if (awaddr_reg[11:0] == 12'h008) begin

                        sram_ce_reg <= write64(
                            sram_ce_reg,
                            wdata_reg,
                            wstrb_reg
                        );
                    end


                    // ============================================
                    // SRAM_WE
                    //
                    // one-cycle pulse
                    // ============================================

                    else if (awaddr_reg[11:0] == 12'h010) begin

                        sram_we_reg <= write64(
                            64'b0,
                            wdata_reg,
                            wstrb_reg
                        );

                    end


                    // ============================================
                    // BANK_SEL
                    // ============================================

                    else if (awaddr_reg[11:0] == 12'h018) begin

                        sram_bank_sel_reg <= write64(
                            sram_bank_sel_reg,
                            wdata_reg,
                            wstrb_reg
                        );

                    end


                    // ============================================
                    // START_COMMAND
                    // ============================================

                    else if (awaddr_reg[11:0] == 12'hF00) begin

                        if (wstrb_reg[0] && wdata_reg[0]) begin

                            if (start_config_valid)
                                start_pulse <= 1'b1;
                            else
                                s_axi_bresp <= 2'b10;  // SLVERR

                        end

                    end

                    // ============================================
                    // CLEAR_COMMAND
                    // ============================================

                    else if (awaddr_reg[11:0] == 12'hF10) begin

                        clear_pulse <= wstrb_reg[0] && wdata_reg[0];

                    end


                    // ============================================
                    // WEIGHT BUFFER
                    //
                    // M=N=16:
                    //
                    // 0x020 -> [63:0]
                    // 0x028 -> [127:64]
                    // ============================================

                    else if ((awaddr_reg[11:0] >= 12'h020) &&
                             (awaddr_reg[11:0] <
                              12'h020 +
                              ((WEIGHT_WIDTH + 63)/64)*8)) begin

                        write_index =
                            (awaddr_reg[11:0] - 12'h020) >> 3;

                        weight_reg[
                            write_index*64 +: 64
                        ] <= write64(
                            weight_reg[
                                write_index*64 +: 64
                            ],
                            wdata_reg,
                            wstrb_reg
                        );

                    end


                    // ============================================
                    // DATA INPUT BUFFER
                    //
                    // M=N=16:
                    //
                    // 0x100 -> [63:0]
                    // ...
                    // 0x138 -> [511:448]
                    // ============================================

                    else if ((awaddr_reg[11:0] >= 12'h100) &&
                             (awaddr_reg[11:0] <
                              12'h100 +
                              ((DATA_WIDTH + 63)/64)*8)) begin

                        write_index =
                            (awaddr_reg[11:0] - 12'h100) >> 3;

                        data_reg[
                            write_index*64 +: 64
                        ] <= write64(
                            data_reg[
                                write_index*64 +: 64
                            ],
                            wdata_reg,
                            wstrb_reg
                        );

                    end


                    // ============================================
                    // Invalid / read-only address
                    // ============================================

                    else begin

                        s_axi_bresp <= 2'b10;     // SLVERR

                    end

                end

            end


            // ====================================================
            // AXI B handshake
            // ====================================================

            if (s_axi_bvalid &&
                s_axi_bready) begin

                s_axi_bvalid <= 1'b0;

            end

        end

    end


    // ============================================================
    // AXI Read Logic
    //
    // One outstanding read.
    // Single-beat MMIO only.
    // ============================================================

    assign s_axi_arready = !s_axi_rvalid;

    integer read_index;

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            s_axi_rdata  <= 64'b0;
            s_axi_rresp  <= 2'b00;
            s_axi_rid    <= {ID_WIDTH{1'b0}};
            s_axi_rlast  <= 1'b0;
            s_axi_rvalid <= 1'b0;

        end

        else begin


            // ====================================================
            // Accept AXI AR
            // ====================================================

            if (s_axi_arvalid &&
                s_axi_arready) begin

                s_axi_rvalid <= 1'b1;
                s_axi_rlast  <= 1'b1;
                s_axi_rid    <= s_axi_arid;

                s_axi_rdata <= 64'b0;
                s_axi_rresp <= 2'b00;


                // ------------------------------------------------
                // Only single-beat transaction
                // ------------------------------------------------

                if (s_axi_arlen != 8'd0) begin

                    s_axi_rresp <= 2'b10;     // SLVERR

                end

                else begin


                    // ============================================
                    // SRAM_ADDR
                    // ============================================

                    if (s_axi_araddr[11:0] == 12'h000) begin

                        s_axi_rdata <= sram_addr_reg;

                    end


                    // ============================================
                    // SRAM_CE
                    // ============================================

                    else if (s_axi_araddr[11:0] == 12'h008) begin

                        s_axi_rdata <= sram_ce_reg;

                    end


                    // ============================================
                    // SRAM_WE
                    //
                    // pulse-only register
                    // ============================================

                    else if (s_axi_araddr[11:0] == 12'h010) begin

                        s_axi_rdata <= 64'b0;

                    end


                    // SRAM_BANK_SEL
                    else if (s_axi_araddr[11:0] == 12'h018) begin

                        s_axi_rdata <= sram_bank_sel_reg;

                    end

                    // START is a write-only command; read back zero.
                    else if (s_axi_araddr[11:0] == 12'hF00) begin

                        s_axi_rdata <= 64'b0;

                    end

                    // STATUS: same bit layout as the WS wrapper.
                    else if (s_axi_araddr[11:0] == 12'hF08) begin

                        s_axi_rdata <= {
                            62'b0,
                            (done && !busy),
                            busy
                        };

                    end

                    // CLEAR is a write-only command; read back zero.
                    else if (s_axi_araddr[11:0] == 12'hF10) begin

                        s_axi_rdata <= 64'b0;

                    end


                    // ============================================
                    // WEIGHT BUFFER READBACK
                    // ============================================

                    else if ((s_axi_araddr[11:0] >= 12'h020) &&
                             (s_axi_araddr[11:0] <
                              12'h020 +
                              ((WEIGHT_WIDTH + 63)/64)*8)) begin

                        read_index =
                            (s_axi_araddr[11:0] - 12'h020) >> 3;

                        s_axi_rdata <= weight_read_wire[read_index*64 +: 64];

                    end


                    // ============================================
                    // DATA BUFFER READBACK
                    // ============================================

                    else if ((s_axi_araddr[11:0] >= 12'h100) &&
                             (s_axi_araddr[11:0] <
                              12'h100 +
                              ((DATA_WIDTH + 63)/64)*8)) begin

                        read_index =
                            (s_axi_araddr[11:0] - 12'h100) >> 3;

                        s_axi_rdata <= data_read_wire[read_index*64 +: 64];

                    end


                    // ============================================
                    // PSUM OUTPUT
                    //
                    // Read all PE accumulators in 64-bit words.
                    // Payload width is PSUM_WIDTH; final padding is zero.
                    // ============================================

                    else if ((s_axi_araddr[11:0] >= 12'h400) &&
                             (s_axi_araddr[11:0] <
                              12'h400 +
                              ((PSUM_WIDTH + 63)/64)*8)) begin

                        read_index =
                            (s_axi_araddr[11:0] - 12'h400) >> 3;

                        s_axi_rdata <= psum_out_read_wire[read_index*64 +: 64];

                    end


                    // ============================================
                    // Invalid address
                    // ============================================

                    else begin

                        s_axi_rdata <= 64'b0;
                        s_axi_rresp <= 2'b10;     // SLVERR

                    end

                end

            end


            // ====================================================
            // AXI R handshake
            // ====================================================

            if (s_axi_rvalid &&
                s_axi_rready) begin

                s_axi_rvalid <= 1'b0;
                s_axi_rlast  <= 1'b0;

            end

        end

    end


    // ============================================================
    // Currently unused AXI attributes
    //
    // This wrapper currently implements single-beat MMIO.
    //
    // s_axi_awsize
    // s_axi_awburst
    // s_axi_arsize
    // s_axi_arburst
    // ============================================================


endmodule
