`timescale 1ns/1ps
module rfsp16x8 #(
    parameter SRAM_ROW = 16,
    parameter SRAM_COL = 8
)(
    output [SRAM_COL-1:0] Q,
    input CLK,
    input CEN,
    input GWEN,
    input [((SRAM_ROW > 1) ? $clog2(SRAM_ROW) : 1)-1:0] A,
    input [SRAM_COL-1:0] D,
    input STOV,
    input [2:0] EMA,
    input [1:0] EMAW,
    input EMAS,
    input RET,
    input QNAP
);

// Compatibility wrapper for the v014 SRAM simulation model.
// CEN and GWEN are already active-low; pass them through unchanged.
SRAM_6T_CORE_16x8_MC_TB u_sram_model (
    .wd_in   (D),
    .rd_out  (Q),
    .addr_in (A),
    .ce_in   (CEN),
    .we_in   (GWEN),
    .clk     (CLK)
);

// STOV, EMA, EMAW, EMAS, RET and QNAP are retained for compatibility.
// The PE keeps their existing default ties. This model does not use them.
endmodule
