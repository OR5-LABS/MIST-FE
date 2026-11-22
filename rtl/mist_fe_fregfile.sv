// mist_fe_fregfile.sv — 32 x 32-bit IEEE-754 single-precision register file for
// the F extension. Unlike x-regs, f0 is a normal register (no hardwired zero).
// THREE read ports (frs1/frs2/frs3 — the third feeds the fused multiply-add);
// one write port. Deterministic power-up (zeroed) to avoid X-propagation when
// GCC-saved callee floats are read uninitialised.
module mist_fe_fregfile #(
  parameter int XLEN = 32
)(
  input  logic            clk,
  input  logic [4:0]      ra1,
  input  logic [4:0]      ra2,
  input  logic [4:0]      ra3,
  output logic [XLEN-1:0] rd1,
  output logic [XLEN-1:0] rd2,
  output logic [XLEN-1:0] rd3,
  input  logic            we,
  input  logic [4:0]      wa,
  input  logic [XLEN-1:0] wd
);
  logic [XLEN-1:0] fregs [0:31];
  integer i;
  initial for (i=0;i<32;i=i+1) fregs[i] = '0;

  always_ff @(posedge clk) if (we) fregs[wa] <= wd;

  assign rd1 = fregs[ra1];
  assign rd2 = fregs[ra2];
  assign rd3 = fregs[ra3];
endmodule
