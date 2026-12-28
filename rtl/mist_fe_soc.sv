// ============================================================================
// mist_fe_soc.sv — Minimal SoC wrapper for the RV32IMAF MIST-FE core. Synchronous memories.
// Address map matches the family: IMEM @0, tohost @0x2000_0000,
// CLINT @0x0200_xxxx, DRAM @0x8000_0000. The low IMEM region is one unified
// read/write memory: the core fetches from it and may also load from and store
// to it (that is where GCC places .rodata and, for the riscv-tests images, the
// test data).
//
// Includes the RISC-V Debug Module + JTAG DTM (reuses mist_fe_debug — the
// transport/DM is core-agnostic; IDCODE identifies MIST-FE). Debug can inspect and
// modify GPRs, CSRs *and* the FP register file (regno 0x1020+). Tie tck/tms/tdi
// low if unused.
// ============================================================================
`include "mist_es_pkg.sv"

module mist_fe_soc
  import mist_es_pkg::*;
#(
  parameter int unsigned IMEM_WORDS = 8192,
  parameter int unsigned DRAM_WORDS = 8192,
  parameter logic [XLEN-1:0] DRAM_BASE   = 32'h8000_0000,
  parameter logic [XLEN-1:0] TOHOST_ADDR = 32'h2000_0000
)(
  input  logic              clk,
  input  logic              rst,
  // JTAG debug pins (tie 0 if unused)
  input  logic              tck,
  input  logic              tms,
  input  logic              tdi,
  output logic              tdo,
  output logic [XLEN-1:0]   tohost,
  output logic              tohost_we,
  output logic              retire_valid,
  output logic [XLEN-1:0]   retire_pc,
  output logic [XLEN-1:0]   retire_instr,
  output logic              retire_rd_we,
  output logic [4:0]        retire_rd,
  output logic [XLEN-1:0]   retire_rd_val,
  output logic              retire_frd_we
);
  logic [XLEN-1:0] imem [0:IMEM_WORDS-1];
  logic [XLEN-1:0] dram [0:DRAM_WORDS-1];

  logic [XLEN-1:0] imem_addr, imem_rdata;
  logic [XLEN-1:0] dmem_addr, dmem_wdata, dmem_rdata;
  logic            imem_en, dmem_re, dmem_we;
  logic [3:0]      dmem_be;

  logic [63:0] mtime, mtimecmp;
  logic        msip;
  wire         irq_timer_w = (mtime >= mtimecmp);
  wire         irq_soft_w  = msip;

  // ---- debug module <-> core interface -------------------------------------
  wire        dbg_haltreq, dbg_resumereq, dbg_halted, ndmreset;
  wire        dbg_ar_valid, dbg_ar_write, dbg_ar_csr, dbg_ar_done;
  wire [11:0] dbg_ar_regno;
  wire [31:0] dbg_ar_wdata, dbg_ar_rdata;
  wire        dm_mem_valid, dm_mem_write;
  wire [31:0] dm_mem_addr, dm_mem_wdata;
  logic [31:0] dm_mem_rdata;
  logic        dm_mem_ready;

  wire core_rst = rst | ndmreset;      // ndmreset resets the hart, not the DM

  mist_fe_core u_core (
    .clk(clk), .rst(core_rst),
    .imem_addr(imem_addr), .imem_en(imem_en), .imem_rdata(imem_rdata),
    .dmem_addr(dmem_addr), .dmem_re(dmem_re), .dmem_we(dmem_we),
    .dmem_be(dmem_be), .dmem_wdata(dmem_wdata), .dmem_rdata(dmem_rdata),
    .irq_timer(irq_timer_w), .irq_soft(irq_soft_w), .irq_ext(1'b0), .mem_stall(1'b0),
    .retire_valid(retire_valid), .retire_pc(retire_pc),
    .retire_instr(retire_instr), .retire_rd_we(retire_rd_we),
    .retire_rd(retire_rd), .retire_rd_val(retire_rd_val), .retire_frd_we(retire_frd_we),
    .dbg_haltreq(dbg_haltreq), .dbg_resumereq(dbg_resumereq), .dbg_halted(dbg_halted),
    .dbg_ar_valid(dbg_ar_valid), .dbg_ar_write(dbg_ar_write), .dbg_ar_csr(dbg_ar_csr),
    .dbg_ar_regno(dbg_ar_regno), .dbg_ar_wdata(dbg_ar_wdata),
    .dbg_ar_rdata(dbg_ar_rdata), .dbg_ar_done(dbg_ar_done)
  );

  mist_fe_debug #(.IDCODE(32'h4D49_5355)) u_dbg (   // "MIST-FE"
    .clk(clk), .rst(rst),
    .tck(tck), .tms(tms), .tdi(tdi), .tdo(tdo),
    .dbg_haltreq(dbg_haltreq), .dbg_resumereq(dbg_resumereq),
    .ndmreset(ndmreset), .dbg_halted(dbg_halted),
    .dbg_ar_valid(dbg_ar_valid), .dbg_ar_write(dbg_ar_write), .dbg_ar_csr(dbg_ar_csr),
    .dbg_ar_regno(dbg_ar_regno), .dbg_ar_wdata(dbg_ar_wdata),
    .dbg_ar_rdata(dbg_ar_rdata), .dbg_ar_done(dbg_ar_done),
    .dm_mem_valid(dm_mem_valid), .dm_mem_write(dm_mem_write),
    .dm_mem_addr(dm_mem_addr), .dm_mem_wdata(dm_mem_wdata),
    .dm_mem_rdata(dm_mem_rdata), .dm_mem_ready(dm_mem_ready)
  );

  wire [$clog2(IMEM_WORDS)-1:0] imem_idx = imem_addr[$clog2(IMEM_WORDS)+1:2];
  always_ff @(posedge clk) if (imem_en) imem_rdata <= imem[imem_idx];     // synchronous read

  wire in_dram = (dmem_addr >= DRAM_BASE) && (dmem_addr < DRAM_BASE + DRAM_WORDS*4);
  wire [$clog2(DRAM_WORDS)-1:0] dram_idx =
        dmem_addr[$clog2(DRAM_WORDS)+1:2] - DRAM_BASE[$clog2(DRAM_WORDS)+1:2];
  wire in_imem = (dmem_addr < IMEM_WORDS*4);
  wire [$clog2(IMEM_WORDS)-1:0] imem_didx = dmem_addr[$clog2(IMEM_WORDS)+1:2];
  wire in_clint = (dmem_addr[31:16] == 16'h0200);
  wire [31:0] mtime_lo = mtime[31:0], mtime_hi = mtime[63:32];
  wire [31:0] mtimecmp_lo = mtimecmp[31:0], mtimecmp_hi = mtimecmp[63:32];
  wire [31:0] clint_rdata =
        (dmem_addr[15:0]==16'h0000) ? {31'b0, msip}    :
        (dmem_addr[15:0]==16'h4000) ? mtimecmp_lo      :
        (dmem_addr[15:0]==16'h4004) ? mtimecmp_hi      :
        (dmem_addr[15:0]==16'hBFF8) ? mtime_lo         :
        (dmem_addr[15:0]==16'hBFFC) ? mtime_hi         : 32'h0;
  always_ff @(posedge clk)
    if (dmem_re) dmem_rdata <= in_dram  ? dram[dram_idx] :
                               in_clint ? clint_rdata :
                               in_imem  ? imem[imem_didx] : 32'h0;

  logic            tohost_we_r;
  logic [XLEN-1:0] tohost_r;
  assign tohost    = tohost_r;
  assign tohost_we = tohost_we_r;

  wire [XLEN-1:0] cur_word = in_dram ? dram[dram_idx] : imem[imem_didx];
  wire [XLEN-1:0] merged_word = {
    dmem_be[3] ? dmem_wdata[31:24] : cur_word[31:24],
    dmem_be[2] ? dmem_wdata[23:16] : cur_word[23:16],
    dmem_be[1] ? dmem_wdata[15:8]  : cur_word[15:8],
    dmem_be[0] ? dmem_wdata[7:0]   : cur_word[7:0]
  };

  always_ff @(posedge clk) begin
    tohost_we_r <= 1'b0;
    if (rst) begin
      mtime <= 64'd0; mtimecmp <= 64'hFFFF_FFFF_FFFF_FFFF; msip <= 1'b0;
    end else begin
      mtime <= mtime + 64'd1;
    end
    if (dmem_we) begin
      if (in_dram) dram[dram_idx] <= merged_word;
      // the low region is one unified RAM: the core fetches from it, reads
      // .rodata out of it and (like the debug module's system-bus port below)
      // may also write it. Stores there used to be dropped silently.
      else if (in_imem) imem[imem_didx] <= merged_word;
      else if (in_clint) begin
        if (dmem_addr[15:0]==16'h0000) msip           <= dmem_wdata[0];
        if (dmem_addr[15:0]==16'h4000) mtimecmp[31:0]  <= dmem_wdata;
        if (dmem_addr[15:0]==16'h4004) mtimecmp[63:32] <= dmem_wdata;
      end else if (dmem_addr == TOHOST_ADDR) begin
        tohost_r <= dmem_wdata; tohost_we_r <= 1'b1;
      end
    end
  end

  // ---- Debug-Module System-Bus memory path (1-cycle latency) ---------------
  // Independent of the core's dmem port: the hart is halted during SBA, so the
  // two never contend. Word access to IMEM and DRAM.
  wire dm_in_dram = (dm_mem_addr >= DRAM_BASE) && (dm_mem_addr < DRAM_BASE + DRAM_WORDS*4);
  wire dm_in_imem = (dm_mem_addr < IMEM_WORDS*4);
  wire [$clog2(DRAM_WORDS)-1:0] dm_dram_idx =
        dm_mem_addr[$clog2(DRAM_WORDS)+1:2] - DRAM_BASE[$clog2(DRAM_WORDS)+1:2];
  wire [$clog2(IMEM_WORDS)-1:0] dm_imem_idx = dm_mem_addr[$clog2(IMEM_WORDS)+1:2];

  always_ff @(posedge clk) begin
    dm_mem_ready <= 1'b0;
    if (dm_mem_valid) begin
      dm_mem_ready <= 1'b1;
      if (dm_mem_write) begin
        if      (dm_in_dram) dram[dm_dram_idx] <= dm_mem_wdata;
        else if (dm_in_imem) imem[dm_imem_idx] <= dm_mem_wdata;
      end else begin
        dm_mem_rdata <= dm_in_dram ? dram[dm_dram_idx] :
                        dm_in_imem ? imem[dm_imem_idx] : 32'h0;
      end
    end
  end
endmodule
