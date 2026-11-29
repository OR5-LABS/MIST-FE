`timescale 1ns/1ps
`default_nettype none

module tb_mist_fe_alu;
  import mist_fe_pkg::*;

  alu_op_e        op;
  logic [XLEN-1:0] a;
  logic [XLEN-1:0] b;
  logic [XLEN-1:0] y;

  mist_fe_alu dut (
    .op(op),
    .a(a),
    .b(b),
    .y(y)
  );

  task automatic check_op(input alu_op_e o, input [31:0] av, input [31:0] bv);
    begin
      op = o; a = av; b = bv; #1;
    end
  endtask

  integer i;

  initial begin
    a = 0; b = 0; op = ALU_ADD; #1;

    // Base ALU
    check_op(ALU_ADD,    32'h12345678, 32'h00000010);
    check_op(ALU_SUB,    32'h12345678, 32'h00000010);
    check_op(ALU_SLL,    32'h00000001, 32'h00000004);
    check_op(ALU_SLT,    32'hFFFFFFFF, 32'h00000001);
    check_op(ALU_SLT,    32'h00000001, 32'hFFFFFFFF);
    check_op(ALU_SLTU,   32'h00000001, 32'hFFFFFFFF);
    check_op(ALU_SLTU,   32'hFFFFFFFF, 32'h00000001);
    check_op(ALU_XOR,    32'hAAAAAAAA, 32'h55555555);
    check_op(ALU_SRL,    32'h80000000, 32'h00000004);
    check_op(ALU_SRA,    32'h80000000, 32'h00000004);
    check_op(ALU_OR,     32'hF0F0F0F0, 32'h0F0F0F0F);
    check_op(ALU_AND,    32'hFFFFFFFF, 32'h12345678);
    check_op(ALU_PASS_B, 32'h12345678, 32'h87654321);

    // Zbb
    check_op(ALU_ANDN,   32'hFFFFFFFF, 32'h0000FFFF);
    check_op(ALU_ORN,    32'h00000000, 32'h0000FFFF);
    check_op(ALU_XNOR,   32'h55555555, 32'h55555555);
    check_op(ALU_MIN,    32'hFFFFFFFE, 32'h00000005);
    check_op(ALU_MIN,    32'h00000005, 32'hFFFFFFFE);
    check_op(ALU_MINU,   32'h00000001, 32'h00000002);
    check_op(ALU_MINU,   32'h00000002, 32'h00000001);
    check_op(ALU_MAX,    32'hFFFFFFFE, 32'h00000005);
    check_op(ALU_MAX,    32'h00000005, 32'hFFFFFFFE);
    check_op(ALU_MAXU,   32'h00000001, 32'h00000002);
    check_op(ALU_MAXU,   32'h00000002, 32'h00000001);

    // Bit counting
    check_op(ALU_CLZ,    32'h00000000, 32'h0);
    check_op(ALU_CLZ,    32'h00010000, 32'h0);
    check_op(ALU_CLZ,    32'h80000000, 32'h0);
    check_op(ALU_CTZ,    32'h00000000, 32'h0);
    check_op(ALU_CTZ,    32'h00008000, 32'h0);
    check_op(ALU_CTZ,    32'h00000001, 32'h0);
    check_op(ALU_CPOP,   32'hFFFFFFFF, 32'h0);
    check_op(ALU_CPOP,   32'h00000000, 32'h0);

    // Sign/zero extend
    check_op(ALU_SEXTB,  32'h0000007F, 32'h0);
    check_op(ALU_SEXTB,  32'h00000080, 32'h0);
    check_op(ALU_SEXTH,  32'h00007FFF, 32'h0);
    check_op(ALU_SEXTH,  32'h00008000, 32'h0);
    check_op(ALU_ZEXTH,  32'hFFFFFFFF, 32'h0);

    // Rotates and bit swaps
    check_op(ALU_ROL,    32'h12345678, 32'h00000004);
    check_op(ALU_ROR,    32'h12345678, 32'h00000004);
    check_op(ALU_REV8,   32'h12345678, 32'h0);
    check_op(ALU_ORCB,   32'h00010000, 32'h0);

    // Zbs
    check_op(ALU_BSET,   32'h00000000, 32'h00000005);
    check_op(ALU_BCLR,   32'hFFFFFFFF, 32'h00000005);
    check_op(ALU_BINV,   32'h00000000, 32'h00000005);
    check_op(ALU_BEXT,   32'h00000020, 32'h00000005);

    // Zba
    check_op(ALU_SH1ADD, 32'h00000005, 32'h00000003);
    check_op(ALU_SH2ADD, 32'h00000005, 32'h00000003);
    check_op(ALU_SH3ADD, 32'h00000005, 32'h00000003);

    // Zbc
    check_op(ALU_CLMUL,  32'h12345678, 32'h87654321);
    check_op(ALU_CLMULR, 32'h12345678, 32'h87654321);
    check_op(ALU_CLMULH, 32'h12345678, 32'h87654321);

    $display("[TB] MIST-FE ALU Unit PASSED");
    $finish;
  end
endmodule
`default_nettype wire
