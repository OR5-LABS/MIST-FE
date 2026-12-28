// ============================================================================
// mist_fe_fpu.sv - IEEE 754 single-precision unit with registers between its steps.
//
// Everything of RV32F except FDIV.S and FSQRT.S (see mist_fe_fdivsqrt.sv).
// Add, multiply and the four fused operations share one datapath: they all compute
// a*m + d and round once (add: m = 1; multiply: d = 0). Integer to float uses its
// normalisation and rounding. Subnormal operands and results, the five rounding modes
// and the flags {NV, DZ, OF, UF, NX} follow IEEE 754 with the RISC-V choices:
// canonical NaN results, tininess detected after rounding.
//
// A clock edge with load = 1 takes the operands, already sorted into classes. They stay in their
// registers until the next load, so every later register settles one cycle after the one before
// it, and no step needs an enable. y and flags are valid in cycle fp_cycles(op) after that edge
// and stay valid:
//   a*m + d     1 product, exponents | 2 align | 3 add | 4 leading zeros | 5 normalise | 6 round
//   int->float  1 magnitude          | 2 leading zeros | 3 normalise | 4 round
//   float->int  1 align              | 2 round | 3 range and sign
//   others      1
// ============================================================================

package mist_fe_fpu_pkg;
  typedef enum logic [4:0] {
    FADD, FSUB, FMUL, FMIN, FMAX, FSGNJ, FSGNJN, FSGNJX,
    FEQ, FLT, FLE, FCLASS, FCVT_WS, FCVT_WUS, FCVT_SW, FCVT_SWU,
    FDIV, FSQRT, FMADD, FMSUB, FNMADD, FNMSUB
  } fpu_op_e;

  localparam logic [31:0] FP_QNAN = 32'h7FC0_0000;

  // the cycle after the load in which y and flags are valid (1 = the first)
  function automatic logic [2:0] fp_cycles(input fpu_op_e op);
    case (op)
      FADD, FSUB, FMUL, FMADD, FMSUB, FNMADD, FNMSUB: fp_cycles = 3'd6;
      FCVT_SW, FCVT_SWU:  fp_cycles = 3'd4;
      FCVT_WS, FCVT_WUS:  fp_cycles = 3'd3;
      default:            fp_cycles = 3'd1;
    endcase
  endfunction

  // round a magnitude up? sgn: result sign, lsb: last kept bit, g: first dropped bit,
  // t: OR of the bits below it. rm: 0 RNE, 1 RTZ, 2 RDN, 3 RUP, 4 RMM
  function automatic logic fp_round_up(input logic [2:0] rm, input logic sgn, lsb, g, t);
    case (rm)
      3'd0:    fp_round_up = g & (t | lsb);
      3'd1:    fp_round_up = 1'b0;
      3'd2:    fp_round_up = sgn & (g | t);
      3'd3:    fp_round_up = ~sgn & (g | t);
      default: fp_round_up = g;
    endcase
  endfunction

  // Round and pack: returns {OF, UF, NX, result}. m[25:2] is the significand, m[1:0] the next
  // two bits and t the OR of all further ones; e1 is the biased exponent of m[25], minus 1. If
  // m[25] is 0, e1 must be 0 (subnormal range) or the value zero.
  function automatic logic [34:0] fp_round(input logic [2:0] rm, input logic sgn, input logic [9:0] e1,
                                           input logic [25:0] m, input logic t);
    logic        up, ovf, nx, tiny, to_inf;
    logic [33:0] r;
    up   = fp_round_up(rm, sgn, m[2], m[1], m[0] | t);
    // the hidden bit adds 1 to the exponent field, and so does a carry out of the fraction
    r    = {1'b0, e1, 23'b0} + {10'b0, m[25:2]} + {33'b0, up};
    ovf  = (r[33:23] >= 11'd255);
    nx   = (|m[1:0]) | t;
    // tiny unless rounding to 24 bits with an unbounded exponent already reaches 2^-126
    tiny = ~m[25] & ~((&m[24:1]) & fp_round_up(rm, sgn, 1'b1, m[0], t));
    to_inf = (rm == 3'd0) || (rm == 3'd4) || (rm == 3'd2 && sgn) || (rm == 3'd3 && !sgn);
    fp_round = ovf ? {3'b101, sgn, to_inf ? 31'h7F80_0000 : 31'h7F7F_FFFF}
                   : {1'b0, tiny & nx, nx, sgn, r[30:0]};
  endfunction
endpackage

module mist_fe_fpu
  import mist_fe_fpu_pkg::*;
(
  input  logic         clk,
  input  logic         load,          // take op_i, rm_i and the operands at this edge
  input  fpu_op_e      op_i,
  input  logic [2:0]   rm_i,          // rounding mode (000 RNE, 001 RTZ, 010 RDN, 011 RUP, 100 RMM)
  input  logic [31:0]  a_i,
  input  logic [31:0]  b_i,
  input  logic [31:0]  c_i,           // third operand (fused multiply-add only)
  output logic [31:0]  y,
  output logic [4:0]   flags          // {NV, DZ, OF, UF, NX}
);
  // ---- operand classes -------------------------------------------------------
  typedef struct packed {
    logic sgn, zero, sub, inf, nan, snan;
    logic [9:0]  e;                   // biased exponent, 1 for zero and subnormals
    logic [23:0] m;                   // significand with the hidden bit
  } num_t;
  function automatic num_t unpack(input logic [31:0] x);
    logic ez, eo, mz;
    ez = (x[30:23] == 8'd0); eo = &x[30:23]; mz = (x[22:0] == 23'd0);
    unpack.sgn  = x[31];
    unpack.zero = ez & mz;  unpack.sub  = ez & ~mz;
    unpack.inf  = eo & mz;  unpack.nan  = eo & ~mz;  unpack.snan = eo & ~mz & ~x[22];
    unpack.e    = {2'b0, x[30:24], x[23] | ez};
    unpack.m    = {~ez, x[22:0]};
  endfunction

  // ---- load: operands of a*m + d ------------------------------------------------
  wire i_add  = (op_i == FADD) || (op_i == FSUB);
  wire i_mul  = (op_i == FMUL);
  wire neg_p  = (op_i == FNMADD) || (op_i == FNMSUB);
  wire neg_d  = (op_i == FSUB) || (op_i == FMSUB) || (op_i == FNMADD);
  wire sp_i   = a_i[31] ^ (b_i[31] & ~i_add) ^ neg_p;                   // sign of the product
  wire [31:0] m_in = i_add ? 32'h3F80_0000 : b_i;
  wire [31:0] d_in = i_mul ? {sp_i, 31'b0} : i_add ? {b_i[31] ^ neg_d, b_i[30:0]} : {c_i[31] ^ neg_d, c_i[30:0]};
  fpu_op_e     op;
  logic [2:0]  rm;
  logic [31:0] a, b;                  // as given
  logic        sp, is_i2f;
  num_t        ua, um, ud;            // um is also the class of b, except for add and subtract
  always_ff @(posedge clk) if (load) begin
    op <= op_i; rm <= rm_i; a <= a_i; b <= b_i; sp <= sp_i;
    is_i2f <= (op_i == FCVT_SW) || (op_i == FCVT_SWU);
    ua <= unpack(a_i); um <= unpack(m_in); ud <= unpack(d_in);
  end

  // ---- 1: product, exponents, NaN and infinity ------------------------------------
  // F-bit frame; its top bit has the biased exponent t and takes the carry of the addition.
  // The operand with the larger exponent goes below it, the other one is shifted right.
  localparam int F = 52;
  wire p_inf   = ua.inf | um.inf;
  wire inf_x0  = (ua.inf & um.zero) | (ua.zero & um.inf);
  wire any_nan = ua.nan | um.nan | ud.nan;
  wire nv      = ua.snan | um.snan | ud.snan | inf_x0 | (~any_nan & p_inf & ud.inf & (sp ^ ud.sgn));
  wire signed [10:0] ep = $signed({1'b0, ua.e}) + $signed({1'b0, um.e}) - 11'sd126;   // of p[47]
  wire signed [10:0] ed = $signed({1'b0, ud.e});
  wire signed [10:0] diff = ep - ed;
  wire        p_top  = ~(ua.zero | um.zero) & ~diff[10];
  wire [10:0] gap    = p_top ? diff : -diff;
  logic [47:0] p1;
  logic        top1, far1, spec1, nv1;
  logic [5:0]  gap1;
  logic [10:0] t1;
  logic [31:0] spec_y1;
  always_ff @(posedge clk) begin
    p1   <= ua.m * um.m;
    top1 <= p_top;  gap1 <= gap[5:0];  far1 <= (gap > 11'd50);
    t1   <= (p_top ? ep : ed) + 11'sd1;
    spec1   <= any_nan | p_inf | ud.inf;  nv1 <= nv;
    spec_y1 <= (any_nan | nv) ? FP_QNAN : {p_inf ? sp : ud.sgn, 31'h7F80_0000};
  end

  // ---- 2: alignment -----------------------------------------------------------------
  wire [50:0]  px   = {p1, 3'b0}, dx = {ud.m, 27'b0};
  wire [50:0]  lo   = top1 ? dx : px;
  wire [101:0] shd  = {lo, 51'b0} >> gap1;
  logic [50:0] hi2, sml2;
  logic        st2;                                                     // bits shifted out
  always_ff @(posedge clk) begin
    hi2  <= top1 ? px : dx;
    sml2 <= far1 ? 51'b0 : shd[101:51];
    st2  <= far1 ? (|lo) : (|shd[50:0]);
  end

  // ---- 3: addition; an integer to convert enters here, in cycle 1 -----------------------
  wire          sub  = sp ^ ud.sgn;
  wire [F:0]    yx   = {2'b0, sml2} ^ {(F+1){sub}};
  wire [F:0]    s0   = {2'b0, hi2} + yx;                                // subtraction: difference - 1
  wire [F+1:0]  s1c  = {2'b0, hi2, 1'b1} + {yx, sub & ~st2};            // the same with a carry in
  wire [F:0]    s1   = s1c[F+1:1];
  wire          neg  = sub & s1[F];
  wire [F-1:0]  mag  = neg ? ~s0[F-1:0] : s1[F-1:0];
  wire          s_add = (top1 ^ neg) ? sp : ud.sgn;
  wire          i_sgn = (op == FCVT_SW) & a[31];
  wire [31:0]   i_mag = i_sgn ? -a : a;
  logic [F-1:0] r;
  logic [10:0]  t;
  logic         sr, str;
  always_ff @(posedge clk) begin
    r   <= is_i2f ? {i_mag, {(F-32){1'b0}}} : mag;
    t   <= is_i2f ? 11'd158 : t1;                                      // 127 + 31
    sr  <= is_i2f ? i_sgn : s_add;
    str <= ~is_i2f & st2;
  end

  // ---- 4: leading zeros; the shift does not go below the subnormal exponent ----------------
  function automatic logic [2:0] lz4(input logic [3:0] x);              // {none, count}
    lz4 = x[3] ? 3'd0 : x[2] ? 3'd1 : x[1] ? 3'd2 : x[0] ? 3'd3 : 3'd4;
  endfunction
  function automatic logic [4:0] lz16(input logic [15:0] x);            // {none, count}
    logic [3:0] z; logic [2:0] h; logic [1:0] l;
    for (int i = 0; i < 4; i++) z[i] = |x[4*i +: 4];
    h = lz4(z);
    l = 2'(lz4(x[4*(3 - int'(h[1:0])) +: 4]));
    lz16 = {h[2], h[1:0], l};
  endfunction
  wire [63:0]   rx = {r, {(64-F){1'b1}}};                               // no bit set: 52, more than any shift that matters
  wire [4:0]    z3 = lz16(rx[63:48]), z2 = lz16(rx[47:32]), z1 = lz16(rx[31:16]), z0 = lz16(rx[15:0]);
  wire [5:0]    lz = ~z3[4] ? {2'd0, z3[3:0]} : ~z2[4] ? {2'd1, z2[3:0]} : ~z1[4] ? {2'd2, z1[3:0]} : {2'd3, z0[3:0]};
  wire [10:0]   lim = t - 11'd1;
  logic [5:0]   nsh;
  logic         rz4;
  always_ff @(posedge clk) begin
    nsh <= (lim < {5'b0, lz}) ? lim[5:0] : lz;
    rz4 <= (r == '0) & ~str;
  end

  // ---- 5: normalisation ----------------------------------------------------------------------
  wire [F-1:0]  n = r << nsh;
  logic [25:0]  n5;
  logic [9:0]   e5;                                                     // exponent - 1
  logic         t5;
  always_ff @(posedge clk) begin
    n5 <= n[F-1 -: 26];
    t5 <= (|n[F-27:0]) | str;
    e5 <= 10'(lim - {5'b0, nsh});
  end

  // ---- 6: rounding ----------------------------------------------------------------------------
  // an exact zero: +0, or -0 when rounding down; a sum of equal signs keeps the sign
  wire          rzs = (sub & ~is_i2f) ? (rm == 3'd2) : sr;
  wire [34:0]   rnd = fp_round(rm, sr, e5, n5, t5);

  // ---- comparison, classification ----------------------------------------------------------
  wire both_zero = ua.zero & um.zero;
  wire ab_nan    = ua.nan | um.nan, ab_snan = ua.snan | um.snan;
  wire a_lt_b    = (a[31] != b[31]) ? a[31] : a[31] ? (a[30:0] > b[30:0]) : (a[30:0] < b[30:0]);   // -0 below +0
  wire feq       = ~ab_nan & ((a == b) | both_zero);
  wire flt       = ~ab_nan & a_lt_b & ~both_zero;
  wire ua_norm   = ~(ua.zero | ua.sub | ua.inf | ua.nan);
  wire [31:0] fclass = {22'b0, ua.nan & ~ua.snan, ua.snan, ~ua.sgn & ua.inf, ~ua.sgn & ua_norm, ~ua.sgn & ua.sub,
                        ~ua.sgn & ua.zero, ua.sgn & ua.zero, ua.sgn & ua.sub, ua.sgn & ua_norm, ua.sgn & ua.inf};

  // ---- float to integer ----------------------------------------------------------------------
  // k: 32 integer bits, the guard bit and 24 bits below it
  wire         k_uns = (op == FCVT_WUS);
  wire [9:0]   k_rsh = 10'd158 - ua.e;
  wire         k_far = (k_rsh > 10'd33);                               // no integer and no guard bit
  logic [56:0] k;
  logic        k_big, k_t, k_ix;
  logic [32:0] k_mag;
  wire         k_st  = (|k[23:0]) | k_t;
  always_ff @(posedge clk) begin
    // 1
    k     <= k_far ? 57'd0 : ({ua.m, 33'b0} >> k_rsh[5:0]);
    k_t   <= k_far & ~ua.zero;
    k_big <= (ua.e > 10'd158);                                         // 2^32 or more, infinity, NaN
    // 2
    k_mag <= {1'b0, k[56:25]} + {32'b0, fp_round_up(rm, a[31], k[25], k[24], k_st)};
    k_ix  <= k[24] | k_st;
  end
  // 3
  wire        k_nv  = k_big | (k_uns ? (a[31] ? (k_mag != 33'd0) : k_mag[32])
                                     : (a[31] ? (k_mag > 33'h0_8000_0000) : (k_mag > 33'h0_7FFF_FFFF)));
  wire        k_min = a[31] & ~ua.nan;
  wire [31:0] k_y   = ~k_nv ? (a[31] ? -k_mag[31:0] : k_mag[31:0])
                            : k_uns ? (k_min ? 32'd0 : 32'hFFFF_FFFF) : (k_min ? 32'h8000_0000 : 32'h7FFF_FFFF);

  // ---- result ----------------------------------------------------------------------------------
  always_comb begin
    y = 32'b0; flags = 5'b0;
    case (op)
      FADD, FSUB, FMUL, FMADD, FMSUB, FNMADD, FNMSUB, FCVT_SW, FCVT_SWU:
        if (spec1 & ~is_i2f) begin y = spec_y1; flags[4] = nv1; end
        else if (rz4) y = {rzs, 31'b0};
        else          begin y = rnd[31:0]; flags[2:0] = rnd[34:32]; end
      FMIN, FMAX: begin
        y = (ua.nan & um.nan) ? FP_QNAN : ua.nan ? b : um.nan ? a : (a_lt_b ^ (op == FMAX)) ? a : b;
        flags[4] = ab_snan;
      end
      FSGNJ:   y = {b[31], a[30:0]};
      FSGNJN:  y = {~b[31], a[30:0]};
      FSGNJX:  y = {a[31] ^ b[31], a[30:0]};
      FEQ:     begin y = {31'b0, feq};       flags[4] = ab_snan; end
      FLT:     begin y = {31'b0, flt};       flags[4] = ab_nan;  end
      FLE:     begin y = {31'b0, flt | feq}; flags[4] = ab_nan;  end
      FCLASS:  y = fclass;
      FCVT_WS, FCVT_WUS: begin y = k_y; flags[4] = k_nv; flags[0] = ~k_nv & k_ix; end
      default: ;
    endcase
  end
endmodule
