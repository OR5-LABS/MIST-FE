// ============================================================================
// mist_fe_core.sv — RV32IMAF_Zicsr_Zifencei: the fast scalar core of the family
// (shared/mist_es/rtl, with FPU = 1) and its floating-point side, mist_fe_fp.sv.
// FLW and FSW use the load and store path of the scalar core.
//
// Memories are synchronous: a cycle with imem_en or dmem_re = 1 presents an address,
// the data is used in the next cycle. dmem_we writes at the end of its cycle.
// mem_stall = 1: the memory has not finished what was presented before; the core
// waits and takes read data in the first cycle with mem_stall = 0.
//
// Misaligned loads and stores are completed in hardware as two accesses. Misaligned atomics trap,
// and so does a jump or taken branch to an address that is not a multiple of 4.
// ============================================================================
`include "mist_es_pkg.sv"

module mist_fe_core
  import mist_es_pkg::*;
#(
  parameter logic [XLEN-1:0] RESET_PC = 32'h0000_0000
)(
  input  logic              clk,
  input  logic              rst,
  output logic [XLEN-1:0]   imem_addr,
  output logic              imem_en,
  input  logic [XLEN-1:0]   imem_rdata,
  output logic [XLEN-1:0]   dmem_addr,
  output logic              dmem_re,
  output logic              dmem_we,
  output logic [3:0]        dmem_be,
  output logic [XLEN-1:0]   dmem_wdata,
  input  logic [XLEN-1:0]   dmem_rdata,
  input  logic              irq_timer, irq_soft, irq_ext,      // tie 0 if unused
  input  logic              mem_stall,
  output logic              retire_valid,
  output logic [XLEN-1:0]   retire_pc,
  output logic [XLEN-1:0]   retire_instr,
  output logic              retire_rd_we,
  output logic [4:0]        retire_rd,
  output logic [XLEN-1:0]   retire_rd_val,
  output logic              retire_frd_we,    // retire_rd_val goes to f[retire_rd]
  // debug port (tie the inputs to 0 without a debug module). Registers: 0x00-0x1f x, 0x20-0x3f f; CSR addresses with dbg_ar_csr
  input  logic              dbg_haltreq, dbg_resumereq,
  output logic              dbg_halted,
  input  logic              dbg_ar_valid, dbg_ar_write, dbg_ar_csr,
  input  logic [11:0]       dbg_ar_regno,
  input  logic [XLEN-1:0]   dbg_ar_wdata,
  output logic [XLEN-1:0]   dbg_ar_rdata,
  output logic              dbg_ar_done
`ifdef RISCV_FORMAL
  ,
  // RISC-V Formal Interface (riscv-formal). Sampled when rvfi_valid=1. Lets the
  // standard riscv-formal checker prove ISA conformance.
  // Enabled only under -DRISCV_FORMAL (no synthesis cost).
  output logic              rvfi_valid,
  output logic [63:0]       rvfi_order,
  output logic [31:0]       rvfi_insn,
  output logic              rvfi_trap,
  output logic              rvfi_halt,
  output logic              rvfi_intr,
  output logic [1:0]        rvfi_mode,
  output logic [1:0]        rvfi_ixl,
  output logic [4:0]        rvfi_rs1_addr,
  output logic [4:0]        rvfi_rs2_addr,
  output logic [XLEN-1:0]   rvfi_rs1_rdata,
  output logic [XLEN-1:0]   rvfi_rs2_rdata,
  output logic [4:0]        rvfi_rd_addr,
  output logic [XLEN-1:0]   rvfi_rd_wdata,
  output logic [XLEN-1:0]   rvfi_pc_rdata,
  output logic [XLEN-1:0]   rvfi_pc_wdata,
  output logic [XLEN-1:0]   rvfi_mem_addr,
  output logic [3:0]        rvfi_mem_rmask,
  output logic [3:0]        rvfi_mem_wmask,
  output logic [XLEN-1:0]   rvfi_mem_rdata,
  output logic [XLEN-1:0]   rvfi_mem_wdata
`endif
);
  wire        v_active, v_done, v_trap, v_rd_we, v_frd_we, v_dirty, fs_off, wr_fwe;
  wire [31:0] v_instr, v_rs1, v_rd_val, frs2, wr_val, core_rdata, dbg_fpr, dbg_fcsr;
  wire [4:0]  wr_rd;

  mist_es_core #(.RESET_PC(RESET_PC), .SECURE(1'b0), .ATOMIC(1'b1), .FPU(1'b1), .RVC(1'b0), .HPM(4), .M_ONLY(1'b1), .EBREAK_TVAL(1'b0)) u_core (
    .clk, .rst, .imem_addr, .imem_en, .imem_rdata, .dmem_addr, .dmem_re, .dmem_we, .dmem_be, .dmem_wdata, .dmem_rdata,
    .irq_timer, .irq_soft, .irq_ext, .mem_stall,
    .retire_valid, .retire_pc, .retire_instr, .retire_rd_we, .retire_rd, .retire_rd_val, .retire_frd_we, .wr_we(), .wr_rd, .wr_val, .wr_fwe,
    .dbg_haltreq, .dbg_resumereq, .dbg_halted, .dbg_ar_valid, .dbg_ar_write, .dbg_ar_csr, .dbg_ar_regno, .dbg_ar_wdata, .dbg_ar_rdata(core_rdata), .dbg_ar_done,
    .vec_active(v_active), .vec_instr(v_instr), .vec_rs1(v_rs1), .vec_rs2(), .vec_vs_off(fs_off),
    .vec_done(v_done), .vec_trap(v_trap), .vec_cause(CAUSE_ILLEGAL), .vec_rd_we(v_rd_we), .vec_frd_we(v_frd_we), .vec_rd_val(v_rd_val), .vec_dirty(v_dirty),
    .vec_addr(32'd0), .vec_re(1'b0), .vec_we(1'b0), .vec_wdata(32'd0), .fp_rs2(frs2)
`ifdef RISCV_FORMAL
    , .rvfi_valid, .rvfi_order, .rvfi_insn, .rvfi_trap, .rvfi_halt, .rvfi_intr, .rvfi_mode, .rvfi_ixl, .rvfi_rs1_addr, .rvfi_rs2_addr, .rvfi_rs1_rdata, .rvfi_rs2_rdata, .rvfi_rd_addr, .rvfi_rd_wdata, .rvfi_pc_rdata, .rvfi_pc_wdata, .rvfi_mem_addr, .rvfi_mem_rmask, .rvfi_mem_wmask, .rvfi_mem_rdata, .rvfi_mem_wdata
`endif
  );

  // the debugger reaches fflags, frm and fcsr (CSR 1, 2, 3) and the f registers here
  wire dbg_fc = dbg_ar_csr && (dbg_ar_regno[11:2] == 10'd0) && (dbg_ar_regno[1:0] != 2'd0);
  assign dbg_ar_rdata = dbg_fc ? dbg_fcsr : (!dbg_ar_csr && dbg_ar_regno[5]) ? dbg_fpr : core_rdata;

  mist_fe_fp u_fp (
    .clk, .rst, .active(v_active), .instr(v_instr), .rs1_val(v_rs1), .fs_off,
    .done(v_done), .trap(v_trap), .rd_we(v_rd_we), .frd_we(v_frd_we), .rd_val(v_rd_val), .dirty(v_dirty), .frs2,
    .wr_fwe, .wr_rd, .wr_val,
    .dbg_halted, .dbg_regno(dbg_ar_regno[4:0]), .dbg_fpr, .dbg_fcsr_we(dbg_halted && dbg_ar_valid && dbg_ar_write && dbg_fc),
    .dbg_fcsr_sel(dbg_ar_regno[1:0]), .dbg_wdata(dbg_ar_wdata), .dbg_fcsr);
endmodule
