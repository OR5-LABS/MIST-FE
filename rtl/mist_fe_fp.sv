// ============================================================================
// mist_fe_fp.sv - the floating-point side of MIST-FE: f registers, fcsr, decoding of
// the F instructions, and their sequence through mist_fe_fpu.sv and mist_fe_fdivsqrt.sv.
//
// The core (shared/mist_es, FPU = 1) hands over an instruction by staying in its state
// S_VEC (`active`), with instr and x[rs1] in registers. The f registers are read in the cycle
// before, S_EXEC, into the operand registers of the FPU. `done` ends the instruction; its
// result goes back through the result register of the core and is written to the x or f
// register one cycle later (wr_*), like the result of FLW. fflags are updated in that cycle too.
// The next instruction reads its operands one cycle after that.
//
// Cycles in S_VEC: moves, compares, min, max, class, sign injection, fcsr 1; float to integer 3;
// integer to float 4; add, multiply, fused 6; division and square root 31, more with subnormals, 3 for special values.
// ============================================================================
module mist_fe_fp
  import mist_fe_fpu_pkg::*;
(
  input  logic        clk, rst,
  input  logic        active,            // the core is in S_VEC
  input  logic [31:0] instr, rs1_val,
  input  logic        fs_off,            // mstatus.FS = Off
  output logic        done, trap,        // trap: with done, illegal instruction
  output logic        rd_we, frd_we,     // with done: rd_val goes to x[rd], f[rd]
  output logic [31:0] rd_val,
  output logic        dirty,             // f registers or fcsr change
  output logic [31:0] frs2,              // f[instr[24:20]] for FSW
  input  logic        wr_fwe,            // write port of the f registers
  input  logic [4:0]  wr_rd,
  input  logic [31:0] wr_val,
  // debugger, while the hart is halted
  input  logic        dbg_halted,
  input  logic [4:0]  dbg_regno,
  output logic [31:0] dbg_fpr,
  input  logic        dbg_fcsr_we,
  input  logic [1:0]  dbg_fcsr_sel,      // 1 fflags, 2 frm, 3 fcsr
  input  logic [31:0] dbg_wdata,
  output logic [31:0] dbg_fcsr
);
  // ---- f registers: three read ports, one write port ---------------------------
  logic [31:0] f [0:31];
  initial for (int i = 0; i < 32; i++) f[i] = '0;
  always_ff @(posedge clk) if (wr_fwe) f[wr_rd] <= wr_val;
  wire [31:0] frs1 = f[dbg_halted ? dbg_regno : instr[19:15]];
  wire [31:0] frs3 = f[instr[31:27]];
  assign frs2    = f[instr[24:20]];
  assign dbg_fpr = frs1;

  // ---- decode ------------------------------------------------------------------
  logic [4:0] fflags;
  logic [2:0] frm;
  wire  [6:0] f7  = instr[31:25];
  wire  [2:0] f3  = instr[14:12];
  wire  [4:0] rs2 = instr[24:20];
  wire        is_csr = (instr[6:4] == 3'b111);          // the core sends no other SYSTEM instruction than fcsr accesses
  fpu_op_e    d_op;
  logic       d_ill, d_rm, d_x, d_xs1, d_mv, d_fds;     // illegal; f3 is a rounding mode; result to x; operand from x; move of bits; division or root
  always_comb begin
    d_op = FSGNJ; d_ill = 0; d_rm = 0; d_x = 0; d_xs1 = 0; d_mv = 0; d_fds = 0;
    if (is_csr) d_x = 1;
    else if (!instr[4]) begin                            // fused; bits 26:25 = 00: single
      d_rm = 1; d_ill = (instr[26:25] != 2'b00);
      case (instr[3:2]) 2'b00: d_op = FMADD; 2'b01: d_op = FMSUB; 2'b10: d_op = FNMSUB; default: d_op = FNMADD; endcase
    end else case (f7)
      7'b0000000: begin d_op = FADD; d_rm = 1; end
      7'b0000100: begin d_op = FSUB; d_rm = 1; end
      7'b0001000: begin d_op = FMUL; d_rm = 1; end
      7'b0001100: begin d_op = FDIV; d_rm = 1; d_fds = 1; end
      7'b0101100: begin d_op = FSQRT; d_rm = 1; d_fds = 1; d_ill = (rs2 != 5'd0); end
      7'b0010000: case (f3) 3'd0: d_op = FSGNJ; 3'd1: d_op = FSGNJN; 3'd2: d_op = FSGNJX; default: d_ill = 1; endcase
      7'b0010100: case (f3) 3'd0: d_op = FMIN; 3'd1: d_op = FMAX; default: d_ill = 1; endcase
      7'b1010000: begin d_x = 1; case (f3) 3'd2: d_op = FEQ; 3'd1: d_op = FLT; 3'd0: d_op = FLE; default: d_ill = 1; endcase end
      7'b1100000: begin d_x = 1; d_rm = 1; d_op = rs2[0] ? FCVT_WUS : FCVT_WS; d_ill = (rs2[4:1] != 4'd0); end
      7'b1101000: begin d_xs1 = 1; d_rm = 1; d_op = rs2[0] ? FCVT_SWU : FCVT_SW; d_ill = (rs2[4:1] != 4'd0); end
      7'b1110000: begin d_x = 1; d_op = FCLASS; d_mv = (f3 == 3'd0); d_ill = (f3[2:1] != 2'd0) || (rs2 != 5'd0); end    // FMV.X.W, FCLASS
      7'b1111000: begin d_xs1 = 1; d_mv = 1; d_ill = (f3 != 3'd0) || (rs2 != 5'd0); end                                 // FMV.W.X
      default: d_ill = 1;
    endcase
  end
  wire [2:0] rm_eff = (f3 == 3'd7) ? frm : f3;            // 5, 6, and frm = 5..7 are reserved: illegal

  // ---- operand registers: loaded until the instruction starts ------------------------
  logic       q_ill, q_x, q_mv, q_fds, q_csr;
  logic [2:0] q_cyc, q_rm, c;                             // cycles needed; rounding mode; cycle in S_VEC, from 1, stops at 7
  always_ff @(posedge clk) begin
    if (!active) begin
      q_ill <= d_ill || fs_off || (d_rm && rm_eff > 3'd4);
      q_x <= d_x; q_mv <= d_mv; q_fds <= d_fds; q_csr <= is_csr;
      q_cyc <= fp_cycles(d_op); q_rm <= rm_eff;
    end
    if (rst || !active) c <= 3'd1; else if (c != 3'd7) c <= c + 3'd1;
  end

  wire [31:0] fa = d_xs1 ? rs1_val : frs1;                // also the value of a move
  wire [31:0] fpu_y, fds_y;
  wire [4:0]  fpu_fl, fds_fl;
  wire        fds_done;
  mist_fe_fpu u_fpu (.clk, .load(!active), .op_i(d_op), .rm_i(rm_eff), .a_i(fa), .b_i(frs2), .c_i(frs3), .y(fpu_y), .flags(fpu_fl));
  mist_fe_fdivsqrt u_fds (.clk, .rst, .start(active && c == 3'd1 && q_fds && !q_ill), .is_sqrt(instr[30]), .rm(q_rm), .a(frs1), .b(frs2),
                          .busy(), .done(fds_done), .y(fds_y), .flags(fds_fl));

  // ---- fcsr --------------------------------------------------------------------------
  wire [1:0]  sel  = instr[21:20];
  wire [7:0]  fcsr = {frm, fflags};
  function automatic logic [7:0] view(input logic [1:0] s, input logic [7:0] x);   // as software reads it
    view = (s == 2'd1) ? {3'd0, x[4:0]} : (s == 2'd2) ? {5'd0, x[7:5]} : x;
  endfunction
  wire [7:0]  cr   = view(sel, fcsr);
  wire [7:0]  csrc = f3[2] ? {3'd0, instr[19:15]} : rs1_val[7:0];
  wire [7:0]  cw   = (f3[1:0] == 2'd1) ? csrc : (f3[1:0] == 2'd2) ? (cr | csrc) : (cr & ~csrc);
  wire        fcsr_we = active && c == 3'd1 && q_csr && !q_ill && (f3[1:0] == 2'd1 || instr[19:15] != 5'd0);
  assign dbg_fcsr = {24'd0, view(dbg_fcsr_sel, fcsr)};

  // ---- result ------------------------------------------------------------------------
  wire arith = !q_csr && !q_mv;                           // it may raise flags
  assign trap   = q_ill;
  assign done   = active && (q_ill || (q_fds ? fds_done : c == (arith ? q_cyc : 3'd1)));
  assign rd_we  = q_x;
  assign frd_we = !q_x;
  assign rd_val = q_csr ? {24'd0, cr} : q_mv ? fa : q_fds ? fds_y : fpu_y;

  logic       fl_v;                                       // flags of the instruction that finished in the cycle before
  logic [4:0] fl;
  wire        ww = dbg_fcsr_we | fcsr_we;
  wire  [1:0] ws = dbg_fcsr_we ? dbg_fcsr_sel : sel;
  wire  [7:0] wv = dbg_fcsr_we ? dbg_wdata[7:0] : cw;
  always_ff @(posedge clk) begin
    fl_v <= !rst && done && !q_ill && arith;
    fl   <= q_fds ? fds_fl : fpu_fl;
    if (rst) begin fflags <= 5'd0; frm <= 3'd0; end
    else begin
      if (ww && ws[0]) fflags <= wv[4:0]; else if (fl_v) fflags <= fflags | fl;
      if (ww && ws[1]) frm <= ws[0] ? wv[7:5] : wv[2:0];
    end
  end
  assign dirty = (wr_fwe && !dbg_halted) || fcsr_we || (fl_v && |(fl & ~fflags));
endmodule
