// formal/mist_fe_formal.sv — Formal SVA verification harness for MIST-FE RV32IMF core
`default_nettype none

module mist_fe_formal (
  input  logic        clk,
  input  logic        rst,
  input  logic [31:0] imem_rdata,
  input  logic [31:0] dmem_rdata,
  input  logic        irq_timer,
  input  logic        irq_soft,
  input  logic        irq_ext
);

  logic [31:0] imem_addr;
  logic [31:0] dmem_addr;
  logic        dmem_re;
  logic        dmem_we;
  logic [3:0]  dmem_be;
  logic [31:0] dmem_wdata;
  logic        retire_valid;
  logic [31:0] retire_pc;
  logic [31:0] retire_instr;
  logic        retire_rd_we;
  logic [4:0]  retire_rd;
  logic [31:0] retire_rd_val;
  logic        dbg_halted;
  logic [31:0] dbg_ar_rdata;
  logic        dbg_ar_done;

  mist_fe_core #(
    .RESET_PC(32'h0000_0000)
  ) dut (
    .clk           (clk),
    .rst           (rst),
    .imem_addr     (imem_addr),
    .imem_rdata    (imem_rdata),
    .dmem_addr     (dmem_addr),
    .dmem_re       (dmem_re),
    .dmem_we       (dmem_we),
    .dmem_be       (dmem_be),
    .dmem_wdata    (dmem_wdata),
    .dmem_rdata    (dmem_rdata),
    .irq_timer     (irq_timer),
    .irq_soft      (irq_soft),
    .irq_ext       (irq_ext),
    .retire_valid  (retire_valid),
    .retire_pc     (retire_pc),
    .retire_instr  (retire_instr),
    .retire_rd_we  (retire_rd_we),
    .retire_rd     (retire_rd),
    .retire_rd_val (retire_rd_val),
    .dbg_haltreq   (1'b0),
    .dbg_resumereq (1'b0),
    .dbg_halted    (dbg_halted),
    .dbg_ar_valid  (1'b0),
    .dbg_ar_write  (1'b0),
    .dbg_ar_csr    (1'b0),
    .dbg_ar_regno  (12'h0),
    .dbg_ar_wdata  (32'h0),
    .dbg_ar_rdata  (dbg_ar_rdata),
    .dbg_ar_done   (dbg_ar_done)
  );

  always_ff @(posedge clk) begin
    if (rst) begin
      assume (!irq_timer && !irq_soft && !irq_ext);
    end else begin
      // RV32IMF (no C extension): PC must remain 4-byte aligned
      assert (imem_addr[1:0] == 2'b00);
      // Never assert read and write simultaneously
      assert (!(dmem_re && dmem_we));
      // x0 writeback guard
      if (retire_valid && retire_rd_we && (retire_rd == 5'd0)) begin
        assert (retire_rd_val == 32'h0);
      end
    end
  end

endmodule
