`timescale 1ns/1fs
// v014 engineering timing shell. Functional contract follows reference SRAM.
// Read paths are conditioned on lib when "!ce_in & we_in".
// Edge-qualified $setuphold checks provide simulator-delayed reference/data.
// Functional sampling uses the same delayed signals as negative timing checks.
// All specify defaults are zero placeholders; SDF is required for timing acceptance.
module SRAM_6T_CORE_16x8_MC_TB(input [7:0] wd_in, output [7:0] rd_out,
 input [3:0] addr_in, input ce_in,we_in,clk);
reg [7:0] mem[0:15];
reg [7:0] rd_value;
reg notifier=0;
integer k;
wire clk_delayed, ce_delayed, we_delayed;
wire [7:0] wd_delayed;
wire [3:0] addr_delayed;
`ifndef NTC
// Unannotated functional comparison only; production SDF runs require NTC.
assign clk_delayed=clk;
assign wd_delayed=wd_in;
assign addr_delayed=addr_in;
assign ce_delayed=ce_in;
assign we_delayed=we_in;
`endif
assign rd_out=rd_value;
initial begin
 $display("SRAM_V014_TIMING_MODEL instance=%m");
`ifdef NTC
 $display("SRAM_V014_DELAYED_SAMPLING instance=%m");
`else
 $display("SRAM_V014_FUNCTIONAL_COMPARISON_ONLY instance=%m");
`endif
end
always @(posedge clk_delayed) begin
 if (!ce_delayed) begin
  if (!we_delayed) mem[addr_delayed] <= wd_delayed;
  else rd_value <= mem[addr_delayed];
 end
end
always @(notifier) if ($realtime>0) begin
 $display("SRAM_TIMING_VIOLATION instance=%m time_ns=%0.9f",$realtime);
 // Conservative corruption: hold violations may refer to an earlier address.
 for (k=0;k<16;k=k+1) mem[k] <= 8'hxx;
 rd_value <= 8'hxx;
end
specify
 if (!ce_in && we_in) (posedge clk => (rd_out[0] +: rd_value[0])) = (0,0);
 if (!ce_in && we_in) (posedge clk => (rd_out[1] +: rd_value[1])) = (0,0);
 if (!ce_in && we_in) (posedge clk => (rd_out[2] +: rd_value[2])) = (0,0);
 if (!ce_in && we_in) (posedge clk => (rd_out[3] +: rd_value[3])) = (0,0);
 if (!ce_in && we_in) (posedge clk => (rd_out[4] +: rd_value[4])) = (0,0);
 if (!ce_in && we_in) (posedge clk => (rd_out[5] +: rd_value[5])) = (0,0);
 if (!ce_in && we_in) (posedge clk => (rd_out[6] +: rd_value[6])) = (0,0);
 if (!ce_in && we_in) (posedge clk => (rd_out[7] +: rd_value[7])) = (0,0);
`ifdef NTC
 $setuphold(posedge clk, posedge wd_in[0], 0, 0, notifier, , , clk_delayed, wd_delayed[0]);
 $setuphold(posedge clk, negedge wd_in[0], 0, 0, notifier, , , clk_delayed, wd_delayed[0]);
 $setuphold(posedge clk, posedge wd_in[1], 0, 0, notifier, , , clk_delayed, wd_delayed[1]);
 $setuphold(posedge clk, negedge wd_in[1], 0, 0, notifier, , , clk_delayed, wd_delayed[1]);
 $setuphold(posedge clk, posedge wd_in[2], 0, 0, notifier, , , clk_delayed, wd_delayed[2]);
 $setuphold(posedge clk, negedge wd_in[2], 0, 0, notifier, , , clk_delayed, wd_delayed[2]);
 $setuphold(posedge clk, posedge wd_in[3], 0, 0, notifier, , , clk_delayed, wd_delayed[3]);
 $setuphold(posedge clk, negedge wd_in[3], 0, 0, notifier, , , clk_delayed, wd_delayed[3]);
 $setuphold(posedge clk, posedge wd_in[4], 0, 0, notifier, , , clk_delayed, wd_delayed[4]);
 $setuphold(posedge clk, negedge wd_in[4], 0, 0, notifier, , , clk_delayed, wd_delayed[4]);
 $setuphold(posedge clk, posedge wd_in[5], 0, 0, notifier, , , clk_delayed, wd_delayed[5]);
 $setuphold(posedge clk, negedge wd_in[5], 0, 0, notifier, , , clk_delayed, wd_delayed[5]);
 $setuphold(posedge clk, posedge wd_in[6], 0, 0, notifier, , , clk_delayed, wd_delayed[6]);
 $setuphold(posedge clk, negedge wd_in[6], 0, 0, notifier, , , clk_delayed, wd_delayed[6]);
 $setuphold(posedge clk, posedge wd_in[7], 0, 0, notifier, , , clk_delayed, wd_delayed[7]);
 $setuphold(posedge clk, negedge wd_in[7], 0, 0, notifier, , , clk_delayed, wd_delayed[7]);
 $setuphold(posedge clk, posedge addr_in[0], 0, 0, notifier, , , clk_delayed, addr_delayed[0]);
 $setuphold(posedge clk, negedge addr_in[0], 0, 0, notifier, , , clk_delayed, addr_delayed[0]);
 $setuphold(posedge clk, posedge addr_in[1], 0, 0, notifier, , , clk_delayed, addr_delayed[1]);
 $setuphold(posedge clk, negedge addr_in[1], 0, 0, notifier, , , clk_delayed, addr_delayed[1]);
 $setuphold(posedge clk, posedge addr_in[2], 0, 0, notifier, , , clk_delayed, addr_delayed[2]);
 $setuphold(posedge clk, negedge addr_in[2], 0, 0, notifier, , , clk_delayed, addr_delayed[2]);
 $setuphold(posedge clk, posedge addr_in[3], 0, 0, notifier, , , clk_delayed, addr_delayed[3]);
 $setuphold(posedge clk, negedge addr_in[3], 0, 0, notifier, , , clk_delayed, addr_delayed[3]);
 $setuphold(posedge clk, posedge ce_in, 0, 0, notifier, , , clk_delayed, ce_delayed);
 $setuphold(posedge clk, negedge ce_in, 0, 0, notifier, , , clk_delayed, ce_delayed);
 $setuphold(posedge clk, posedge we_in, 0, 0, notifier, , , clk_delayed, we_delayed);
 $setuphold(posedge clk, negedge we_in, 0, 0, notifier, , , clk_delayed, we_delayed);
`else
 $setuphold(posedge clk, posedge wd_in[0], 0, 0, notifier);
 $setuphold(posedge clk, negedge wd_in[0], 0, 0, notifier);
 $setuphold(posedge clk, posedge wd_in[1], 0, 0, notifier);
 $setuphold(posedge clk, negedge wd_in[1], 0, 0, notifier);
 $setuphold(posedge clk, posedge wd_in[2], 0, 0, notifier);
 $setuphold(posedge clk, negedge wd_in[2], 0, 0, notifier);
 $setuphold(posedge clk, posedge wd_in[3], 0, 0, notifier);
 $setuphold(posedge clk, negedge wd_in[3], 0, 0, notifier);
 $setuphold(posedge clk, posedge wd_in[4], 0, 0, notifier);
 $setuphold(posedge clk, negedge wd_in[4], 0, 0, notifier);
 $setuphold(posedge clk, posedge wd_in[5], 0, 0, notifier);
 $setuphold(posedge clk, negedge wd_in[5], 0, 0, notifier);
 $setuphold(posedge clk, posedge wd_in[6], 0, 0, notifier);
 $setuphold(posedge clk, negedge wd_in[6], 0, 0, notifier);
 $setuphold(posedge clk, posedge wd_in[7], 0, 0, notifier);
 $setuphold(posedge clk, negedge wd_in[7], 0, 0, notifier);
 $setuphold(posedge clk, posedge addr_in[0], 0, 0, notifier);
 $setuphold(posedge clk, negedge addr_in[0], 0, 0, notifier);
 $setuphold(posedge clk, posedge addr_in[1], 0, 0, notifier);
 $setuphold(posedge clk, negedge addr_in[1], 0, 0, notifier);
 $setuphold(posedge clk, posedge addr_in[2], 0, 0, notifier);
 $setuphold(posedge clk, negedge addr_in[2], 0, 0, notifier);
 $setuphold(posedge clk, posedge addr_in[3], 0, 0, notifier);
 $setuphold(posedge clk, negedge addr_in[3], 0, 0, notifier);
 $setuphold(posedge clk, posedge ce_in, 0, 0, notifier);
 $setuphold(posedge clk, negedge ce_in, 0, 0, notifier);
 $setuphold(posedge clk, posedge we_in, 0, 0, notifier);
 $setuphold(posedge clk, negedge we_in, 0, 0, notifier);
`endif
 $width(posedge clk,0,0,notifier);
 $width(negedge clk,0,0,notifier);
 $period(posedge clk,0,notifier);
endspecify
endmodule
