// Verification top: the bare core with its memory ports, interrupts and trace exposed.
// Memory and devices are modelled in vtop.cpp.
module vtop (
  input  wire        clk, rst,
  output wire [31:0] imem_addr, input wire [31:0] imem_rdata,
  output wire [31:0] dmem_addr, output wire dmem_re, dmem_we, output wire [3:0] dmem_be,
  output wire [31:0] dmem_wdata, input wire [31:0] dmem_rdata,
  input  wire        irq_timer, irq_soft, irq_ext,
  output wire        retire_valid, output wire [31:0] retire_pc, retire_instr,
  output wire        retire_rd_we, output wire [4:0] retire_rd, output wire [31:0] retire_rd_val
);
  mist_fe_core #(.RESET_PC(32'h8000_0000)) u_core (
    .clk, .rst, .imem_addr, .imem_rdata, .dmem_addr, .dmem_re, .dmem_we, .dmem_be, .dmem_wdata, .dmem_rdata,
    .irq_timer, .irq_soft, .irq_ext,
    .retire_valid, .retire_pc, .retire_instr, .retire_rd_we, .retire_rd, .retire_rd_val,
    .dbg_haltreq(1'b0), .dbg_resumereq(1'b0), .dbg_halted(),
    .dbg_ar_valid(1'b0), .dbg_ar_write(1'b0), .dbg_ar_csr(1'b0), .dbg_ar_regno(12'd0), .dbg_ar_wdata(32'd0),
    .dbg_ar_rdata(), .dbg_ar_done());
endmodule
