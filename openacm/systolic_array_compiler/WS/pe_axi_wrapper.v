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
    localparam PSUM_WIDTH = PE_COL * MUL_NUM * ADD_WIDTH;
    localparam PE_DATA_WIDTH = MUL_NUM * MUL_A_WIDTH;
    localparam PE_PSUM_WIDTH = MUL_NUM * ADD_WIDTH;
    localparam SRAM_ADDR_WIDTH =
        (SRAM_ROW > 1) ? $clog2(SRAM_ROW) : 1;
    localparam BANK_SEL_WIDTH =
        (SRAM_BANK > 1) ? $clog2(SRAM_BANK) : 1;

    localparam WEIGHT_BUFFER_WIDTH = ((WEIGHT_WIDTH + 63) / 64) * 64;
    localparam DATA_BUFFER_WIDTH   = ((DATA_WIDTH   + 63) / 64) * 64;
    localparam PSUM_BUFFER_WIDTH   = ((PSUM_WIDTH   + 63) / 64) * 64;

    // ============================================================
    // MMIO Register Map
    //
    // 0x000 : SRAM_ADDR
    // 0x008 : SRAM_CE
    // 0x010 : SRAM_WE       one-cycle pulse
    // 0x018 : SRAM_BANK_SEL
    // 0x020 - 0x02F : WEIGHT_IN
    //                  128 bit = 2 x 64 bit
    //
    // 0x100 - 0x13F : DATA_IN
    //                  512 bit = 8 x 64 bit
    //
    // 0x200 - 0x2FF : PSUM_IN
    //                  2048 bit = 32 x 64 bit
    //
    // 0x400 - 0x4FF : PSUM_OUT
    //                  2048 bit = 32 x 64 bit
    //
    //
    // For PE_ROW=N=16:
    //
    // WEIGHT:
    //
    // 0x020 -> weight_in[ 63:  0]
    // 0x028 -> weight_in[127: 64]
    //
    //
    // DATA:
    //
    // 0x100 -> data_in[ 63:  0]
    // 0x108 -> data_in[127: 64]
    // ...
    // 0x138 -> data_in[511:448]
    //
    //
    // PSUM INPUT:
    //
    // 0x200 -> psum_in[  63:   0]
    // 0x208 -> psum_in[ 127:  64]
    // ...
    // 0x2F8 -> psum_in[2047:1984]
    //
    //
    // PSUM OUTPUT:
    //
    // 0x400 -> psum_out[  63:   0]
    // 0x408 -> psum_out[ 127:  64]
    // ...
    // 0x4F8 -> psum_out[2047:1984]
    //
    //
    // 0xF00 : START
    //         Write bit 0 = 1 to request computation.
    //
    // 0xF08 : STATUS
    //         Bit 0: BUSY
    //         Bit 1: DONE
    // ============================================================


    // ============================================================
    // PE Array control / input registers
    // ============================================================

    reg [SRAM_ADDR_WIDTH-1:0] sram_addr_reg;
    reg [BANK_SEL_WIDTH-1:0]  sram_bank_sel_reg;
    reg [PE_ROW-1:0]          sram_ce_reg;
    reg [PE_ROW-1:0]          sram_we_reg;

    reg [WEIGHT_BUFFER_WIDTH-1:0] weight_reg;
    reg [DATA_BUFFER_WIDTH-1:0]   data_reg;
    reg [PSUM_BUFFER_WIDTH-1:0]   psum_in_reg;

    reg start_pulse;
    // Signals actually driven into the array
    reg [DATA_WIDTH-1:0] array_data_in;
    reg [PSUM_WIDTH-1:0] array_psum_in;
    reg [PE_ROW-1:0]     array_sram_ce;
    reg [PE_ROW-1:0]     array_sram_we;

    // Computation states
    localparam [1:0] ST_IDLE        = 2'd0;
    localparam [1:0] ST_READ_WEIGHT = 2'd1;
    localparam [1:0] ST_WAIT_WEIGHT = 2'd2;
    localparam [1:0] ST_RUN         = 2'd3;

    reg [1:0] state;

    // Computation status
    wire busy;
    reg  done;

    // Cycle counter used during computation
    integer run_cycle;

    // Saved computation results
    reg [PSUM_WIDTH-1:0] result_reg;

    assign busy = (state != ST_IDLE) || start_pulse;

    // ============================================================
    // PE Array output
    //
    //
    // Software must ensure the PE array output is stable before
    // reading the complete result.
    // ============================================================

    wire [PSUM_WIDTH-1:0] psum_out_wire;

    wire [WEIGHT_BUFFER_WIDTH-1:0] weight_read_wire;
    wire [DATA_BUFFER_WIDTH-1:0]   data_read_wire;
    wire [PSUM_BUFFER_WIDTH-1:0]   psum_in_read_wire;
    wire [PSUM_BUFFER_WIDTH-1:0]   psum_out_read_wire;

    assign weight_read_wire   = weight_reg[WEIGHT_WIDTH-1:0];
    assign data_read_wire     = data_reg[DATA_WIDTH-1:0];
    assign psum_in_read_wire  = psum_in_reg[PSUM_WIDTH-1:0];
    assign psum_out_read_wire = result_reg;

    integer input_row;
    integer input_col;

    // ============================================================
    // Controller output logic
    // ============================================================
    always @(*) begin

        // Default: inject zeros and disable SRAM access.
        array_data_in = {DATA_WIDTH{1'b0}};
        array_psum_in = {PSUM_WIDTH{1'b0}};
        array_sram_ce = {PE_ROW{1'b0}};
        array_sram_we = {PE_ROW{1'b0}};

        case (state)

            ST_IDLE: begin
                array_sram_ce = sram_ce_reg;
                array_sram_we = sram_we_reg;
            end

            ST_READ_WEIGHT: begin
                array_sram_ce = {PE_ROW{1'b1}};
            end

            ST_WAIT_WEIGHT: begin
            end

            ST_RUN: begin

                for (input_row = 0;
                    input_row < PE_ROW;
                    input_row = input_row + 1) begin

                    if (run_cycle == input_row) begin
                        array_data_in[
                            input_row*PE_DATA_WIDTH +: PE_DATA_WIDTH
                        ] = data_reg[
                            input_row*PE_DATA_WIDTH +: PE_DATA_WIDTH
                        ];
                    end

                end

                for (input_col = 0;
                    input_col < PE_COL;
                    input_col = input_col + 1) begin

                    if (run_cycle == input_col + 1) begin
                        array_psum_in[
                            input_col*PE_PSUM_WIDTH +: PE_PSUM_WIDTH
                        ] = psum_in_reg[
                            input_col*PE_PSUM_WIDTH +: PE_PSUM_WIDTH
                        ];
                    end

                end

            end

            default: begin
            end

        endcase

    end

    
    // ============================================================
    // Controller state and result registers
    // ============================================================
    integer result_col;

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            state      <= ST_IDLE;
            run_cycle  <= 0;
            done       <= 1'b0;
            result_reg <= {PSUM_WIDTH{1'b0}};

        end
        else begin

            case (state)

                ST_IDLE: begin

                    run_cycle <= 0;

                    if (start_pulse) begin
                        done  <= 1'b0;
                        state <= ST_READ_WEIGHT;
                    end

                end

                ST_READ_WEIGHT: begin

                    state <= ST_WAIT_WEIGHT;

                end

                ST_WAIT_WEIGHT: begin

                    run_cycle <= 0;
                    state     <= ST_RUN;

                end

                ST_RUN: begin

                    // Capture each column at its valid cycle.
                    for (result_col = 0;
                        result_col < PE_COL;
                        result_col = result_col + 1) begin

                        if (run_cycle == PE_ROW + result_col + 1) begin

                            result_reg[
                                result_col*PE_PSUM_WIDTH +: PE_PSUM_WIDTH
                            ] <= psum_out_wire[
                                result_col*PE_PSUM_WIDTH +: PE_PSUM_WIDTH
                            ];

                        end

                    end

                    // The last column has now been captured.
                    if (run_cycle == PE_ROW + PE_COL) begin

                        done  <= 1'b1;
                        state <= ST_IDLE;

                    end
                    else begin

                        run_cycle <= run_cycle + 1;

                    end

                end

                default: begin

                    state     <= ST_IDLE;
                    run_cycle <= 0;
                    done      <= 1'b0;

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
        .sram_ce       (array_sram_ce),
        .sram_we       (array_sram_we),
        .weight_in     (weight_reg[WEIGHT_WIDTH-1:0]),
        .data_in       (array_data_in),
        .psum_in       (array_psum_in),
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

            sram_addr_reg <= {SRAM_ADDR_WIDTH{1'b0}};
            sram_bank_sel_reg <= {BANK_SEL_WIDTH{1'b0}};
            sram_ce_reg <= {PE_ROW{1'b0}};
            sram_we_reg <= {PE_ROW{1'b0}};

            weight_reg  <= {WEIGHT_BUFFER_WIDTH{1'b0}};
            data_reg    <= {DATA_BUFFER_WIDTH{1'b0}};
            psum_in_reg <= {PSUM_BUFFER_WIDTH{1'b0}};

            start_pulse <= 1'b0;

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

                    s_axi_bresp <= 2'b10;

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
                    // SRAM_BANK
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

                        start_pulse <= wstrb_reg[0] && wdata_reg[0];

                    end

                    // ============================================
                    // WEIGHT BUFFER
                    //
                    // PE_ROW=N=16:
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
                    // PE_ROW=N=16:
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
                    // PSUM INPUT BUFFER
                    //
                    // PE_ROW=N=16:
                    //
                    // 0x200 -> [63:0]
                    // ...
                    // 0x2F8 -> [2047:1984]
                    // ============================================

                    else if ((awaddr_reg[11:0] >= 12'h200) &&
                             (awaddr_reg[11:0] <
                              12'h200 +
                              ((PSUM_WIDTH + 63)/64)*8)) begin

                        write_index =
                            (awaddr_reg[11:0] - 12'h200) >> 3;

                        psum_in_reg[
                            write_index*64 +: 64
                        ] <= write64(
                            psum_in_reg[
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

                    // STATUS
                    else if (s_axi_araddr[11:0] == 12'hF08) begin

                        s_axi_rdata <= {
                            62'b0,
                            (done && !busy),
                            busy
                        };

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
                    // PSUM INPUT BUFFER READBACK
                    // ============================================

                    else if ((s_axi_araddr[11:0] >= 12'h200) &&
                             (s_axi_araddr[11:0] <
                              12'h200 +
                              ((PSUM_WIDTH + 63)/64)*8)) begin

                        read_index =
                            (s_axi_araddr[11:0] - 12'h200) >> 3;

                        s_axi_rdata <= psum_in_read_wire[read_index*64 +: 64];

                    end


                    // ============================================
                    // PSUM OUTPUT
                    //
                    // Read ALL PE array output results.
                    //
                    // N=16:
                    //
                    // psum_out = 2048 bit
                    //
                    // 0x400 -> [63:0]
                    // 0x408 -> [127:64]
                    // ...
                    // 0x4F8 -> [2047:1984]
                    //
                    // 32 x 64-bit AXI reads.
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
