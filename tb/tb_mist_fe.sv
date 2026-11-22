// ============================================================================
// tb_mist_fe.sv — Self-checking testbench for mist_fe_soc (RV32IMF).
//   vvp sim/tb_mist_fe +IMEM=<hex>            (PASS = store 1 to tohost 0x2000_0000)
//   vvp sim/tb_mist_fe +IMEM=... +TRACE=1     (retire trace for co-sim)
// ============================================================================
`timescale 1ns/1ps

module tb_mist_fe;
  logic clk = 1'b0;
  always #5 clk = ~clk;
  logic rst;

  logic [31:0] tohost;
  logic        tohost_we;
  logic        retire_valid;
  logic [31:0] retire_pc, retire_instr, retire_rd_val;
  logic        retire_rd_we;
  logic [4:0]  retire_rd;

  mist_fe_soc dut (
    .clk(clk), .rst(rst),
    .tck(1'b0), .tms(1'b0), .tdi(1'b0), .tdo(),
    .tohost(tohost), .tohost_we(tohost_we),
    .retire_valid(retire_valid), .retire_pc(retire_pc),
    .retire_instr(retire_instr), .retire_rd_we(retire_rd_we),
    .retire_rd(retire_rd), .retire_rd_val(retire_rd_val)
  );

  string imem_file;
  integer trace_en;
  integer i;

  initial begin
    if (!$value$plusargs("IMEM=%s", imem_file)) begin
      $display("FATAL: no +IMEM=<file> given"); $finish;
    end
    trace_en = 0;
    if ($value$plusargs("TRACE=%d", trace_en)) ;
    for (i = 0; i < 8192; i = i + 1) begin
      dut.imem[i] = 32'h0000_0013;
      dut.dram[i] = 32'h0;
    end
    $display("[TB] Loading IMEM from: %s", imem_file);
    $readmemh(imem_file, dut.imem);
    if ($test$plusargs("VCD")) begin
      $dumpfile("tb_mist_fe.vcd"); $dumpvars(0, tb_mist_fe);
    end
    rst = 1'b1;
    repeat (4) @(posedge clk);
    rst = 1'b0;
    $display("[TB] Reset released");
  end

  always @(posedge clk) begin
    if (!rst && trace_en && retire_valid)
      $display("RETIRE pc=%08x instr=%08x rdwe=%0d rd=%0d rdval=%08x",
               retire_pc, retire_instr, retire_rd_we, retire_rd, retire_rd_val);
  end

  integer cycle = 0;
  always @(posedge clk) begin
    if (!rst) cycle <= cycle + 1;
    if (tohost_we) begin
      $display("[TB] tohost write: 0x%08x at cycle %0d", tohost, cycle);
      if (tohost == 32'd1) $display("[TB] PASS");
      else                 $display("[TB] FAIL (code %0d)", tohost);
      $finish;
    end
    if (cycle > 200000) begin $display("[TB] TIMEOUT"); $finish; end
  end
endmodule
