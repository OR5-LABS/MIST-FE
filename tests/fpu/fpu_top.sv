// fpu_top.sv - the two floating-point units of the core behind one test port:
// mist_fe_fpu (y and flags two clocks after the inputs) and mist_fe_fdivsqrt (start/done).
`default_nettype none
module fpu_top
  import mist_fe_fpu_pkg::*;
(
  input  wire logic        clk, rst,
  input  wire logic        start, is_sqrt,
  input  wire logic [4:0]  op,
  input  wire logic [2:0]  rm,
  input  wire logic [31:0] a, b, c,
  output logic [31:0]      y, dy,
  output logic [4:0]       flags, dflags,
  output logic             done
);
  logic busy;
  mist_fe_fpu u_fpu (.clk(clk), .op_i(fpu_op_e'(op)), .rm_i(rm), .a_i(a), .b_i(b), .c_i(c), .y(y), .flags(flags));
  mist_fe_fdivsqrt u_fds (.clk(clk), .rst(rst), .start(start), .is_sqrt(is_sqrt), .rm(rm),
                          .a(a), .b(b), .busy(busy), .done(done), .y(dy), .flags(dflags));
endmodule
`default_nettype wire
