// ============================================================================
// mist_fe_fpu.sv - IEEE 754 single-precision unit, two register ranks.
//
// Everything of RV32F except FDIV.S and FSQRT.S (see mist_fe_fdivsqrt.sv).
// Add, multiply and the four fused operations share one datapath: they all compute
// a*m + d and round once (add: m = 1; multiply: d = 0). Integer to float uses its
// normalisation and rounding. Subnormal operands and results, the five rounding modes
// and the flags {NV, DZ, OF, UF, NX} follow IEEE 754 with the RISC-V choices:
// canonical NaN results, tininess detected after rounding.
//
// The inputs must be held; y and flags are valid in the second cycle after they are applied
// (one rank registers the operands, the other the sum before normalisation).
// ============================================================================

package mist_fe_fpu_pkg;
  typedef enum logic [4:0] {
    FADD, FSUB, FMUL, FMIN, FMAX, FSGNJ, FSGNJN, FSGNJX,
    FEQ, FLT, FLE, FCLASS, FCVT_WS, FCVT_WUS, FCVT_SW, FCVT_SWU,
    FDIV, FSQRT, FMADD, FMSUB, FNMADD, FNMSUB
  } fpu_op_e;

  localparam logic [31:0] FP_QNAN = 32'h7FC0_0000;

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
  // two bits and t the OR of all further ones; e is the biased exponent of m[25]. If m[25]
  // is 0, e must be 1 (subnormal range) or the value zero.
  function automatic logic [34:0] fp_round(input logic [2:0] rm, input logic sgn, input logic [9:0] e,
                                           input logic [25:0] m, input logic t);
    logic        up, ovf, nx, tiny, to_inf;
    logic [33:0] r;
    up   = fp_round_up(rm, sgn, m[2], m[1], m[0] | t);
    // the hidden bit adds 1 to the exponent field, and so does a carry out of the fraction
    r    = {1'b0, e - 10'd1, 23'b0} + {10'b0, m[25:2]} + {33'b0, up};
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
  input  fpu_op_e      op_i,
  input  logic [2:0]   rm_i,          // rounding mode (000 RNE, 001 RTZ, 010 RDN, 011 RUP, 100 RMM)
  input  logic [31:0]  a_i,
  input  logic [31:0]  b_i,
  input  logic [31:0]  c_i,           // third operand (fused multiply-add only)
  output logic [31:0]  y,
  output logic [4:0]   flags          // {NV, DZ, OF, UF, NX}
);
  // ---- first rank: operands ----------------------------------------------------
  fpu_op_e     op;
  logic [2:0]  rm;
  logic [31:0] a, b, c;
  always_ff @(posedge clk) begin op <= op_i; rm <= rm_i; a <= a_i; b <= b_i; c <= c_i; end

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

  // ---- operands of a*m + d ---------------------------------------------------
  wire is_add  = (op == FADD) || (op == FSUB);
  wire is_mul  = (op == FMUL);
  wire neg_p   = (op == FNMADD) || (op == FNMSUB);
  wire neg_d   = (op == FSUB) || (op == FMSUB) || (op == FNMADD);
  wire is_i2f  = (op == FCVT_SW) || (op == FCVT_SWU);
  wire [31:0] m_in = is_add ? 32'h3F80_0000 : b;
  wire        sp   = a[31] ^ m_in[31] ^ neg_p;                          // sign of the product
  wire [31:0] d_in = is_mul ? {sp, 31'b0} : is_add ? {b[31] ^ neg_d, b[30:0]} : {c[31] ^ neg_d, c[30:0]};
  num_t ua, ub, um, ud;
  assign ua = unpack(a);
  assign ub = unpack(b);
  assign um = unpack(m_in);
  assign ud = unpack(d_in);

  // ---- NaN and infinity --------------------------------------------------------
  wire p_inf   = ua.inf | um.inf;
  wire inf_x0  = (ua.inf & um.zero) | (ua.zero & um.inf);
  wire any_nan = ua.nan | um.nan | ud.nan;
  wire nv      = ua.snan | um.snan | ud.snan | inf_x0 | (~any_nan & p_inf & ud.inf & (sp ^ ud.sgn));
  wire special = any_nan | p_inf | ud.inf;
  wire [31:0] special_y = (any_nan | nv) ? FP_QNAN : {p_inf ? sp : ud.sgn, 31'h7F80_0000};

  // ---- alignment -----------------------------------------------------------------
  // F-bit frame; its top bit has the biased exponent t and takes the carry of the addition.
  // The operand with the larger exponent goes below it, the other one is shifted right.
  localparam int F = 52;
  wire        p_zero = ua.zero | um.zero;
  wire [47:0] p      = ua.m * um.m;
  wire signed [10:0] ep = $signed({1'b0, ua.e}) + $signed({1'b0, um.e}) - 11'sd126;   // of p[47]
  wire signed [10:0] ed = $signed({1'b0, ud.e});
  wire signed [10:0] diff = ep - ed;
  wire        p_top  = ~p_zero & ~diff[10];
  wire [10:0] gap   = p_top ? diff : -diff;
  wire [10:0] t_add  = (p_top ? ep : ed) + 11'sd1;
  wire [50:0] px     = {p, 3'b0}, dx = {ud.m, 27'b0};
  wire [50:0] hi    = p_top ? px : dx;
  wire [50:0] lo  = p_top ? dx : px;
  wire        far    = (gap > 11'd50);
  wire [101:0] shd   = {lo, 51'b0} >> gap[5:0];
  wire [50:0] sml    = far ? 51'b0 : shd[101:51];
  wire        st     = far ? (|lo) : (|shd[50:0]);                      // bits shifted out

  // ---- addition --------------------------------------------------------------------
  wire          sub  = sp ^ ud.sgn;
  wire [F:0]    yx   = {2'b0, sml} ^ {(F+1){sub}};
  wire [F:0]    s0   = {2'b0, hi} + yx;                               // subtraction: difference - 1
  wire [F:0]    s1   = s0 + {{F{1'b0}}, sub & ~st};
  wire          neg  = sub & s1[F];
  wire [F-1:0]  mag  = neg ? ~s0[F-1:0] : s1[F-1:0];
  wire          s_big = p_top ? sp : ud.sgn;
  wire          s_sml = p_top ? ud.sgn : sp;
  wire          s_add = neg ? s_sml : s_big;

  // ---- integer to float enters here --------------------------------------------------
  wire          i_sgn = (op == FCVT_SW) & a[31];
  wire [31:0]   i_mag = i_sgn ? -a : a;
  // second rank: the sum or integer, its exponent and sign, and NaN and infinity results
  logic [F-1:0] r;
  logic [10:0]  t;
  logic         sr, str, sub_q, spec_q, nv_q;
  logic [31:0]  spec_y_q;
  always_ff @(posedge clk) begin
    r   <= is_i2f ? {i_mag, {(F-32){1'b0}}} : mag;
    t   <= is_i2f ? 11'd158 : t_add;                                   // 127 + 31
    sr  <= is_i2f ? i_sgn : s_add;
    str <= ~is_i2f & st;
    sub_q  <= ~is_i2f & sub;
    spec_q <= special & ~is_i2f;  spec_y_q <= special_y;  nv_q <= nv;
  end

  // an exact zero: +0, or -0 when rounding down; a sum of equal signs keeps the sign
  wire          rz  = (r == '0) & ~str;
  wire          rzs = sub_q ? (rm == 3'd2) : sr;

  // ---- normalisation, not below the subnormal exponent -----------------------------------
  logic [5:0]   lz;
  always_comb begin
    lz = 6'd63;                                                        // nothing but shifted-out bits: lowest exponent
    for (int i = 0; i < F; i++) if (r[i]) lz = 6'(F - 1 - i);
  end
  wire [10:0]   lim  = t - 11'd1;
  wire [5:0]    nsh  = (lim < {5'b0, lz}) ? lim[5:0] : lz;
  wire [F-1:0]  n    = r << nsh;
  wire [10:0]   en   = t - {5'b0, nsh};
  wire [34:0]   rnd  = fp_round(rm, sr, en[9:0], n[F-1 -: 26], (|n[F-27:0]) | str);

  // ---- comparison, classification ----------------------------------------------------------
  wire both_zero = ua.zero & ub.zero;
  wire ab_nan    = ua.nan | ub.nan, ab_snan = ua.snan | ub.snan;
  wire eq_bits   = (a == b);
  wire a_lt_b    = (a[31] != b[31]) ? a[31] : a[31] ? (a[30:0] > b[30:0]) : (a[30:0] < b[30:0]);   // -0 below +0
  wire feq       = ~ab_nan & (eq_bits | both_zero);
  wire flt       = ~ab_nan & a_lt_b & ~both_zero;
  wire ua_norm   = ~(ua.zero | ua.sub | ua.inf | ua.nan);
  wire [31:0] fclass = {22'b0, ua.nan & ~ua.snan, ua.snan, ~ua.sgn & ua.inf, ~ua.sgn & ua_norm, ~ua.sgn & ua.sub,
                        ~ua.sgn & ua.zero, ua.sgn & ua.zero, ua.sgn & ua.sub, ua.sgn & ua_norm, ua.sgn & ua.inf};

  // ---- float to integer ----------------------------------------------------------------------
  // k: 32 integer bits, the guard bit and 24 bits below it
  wire        k_uns = (op == FCVT_WUS);
  wire        k_big = (ua.e > 10'd158);                                // 2^32 or more, infinity, NaN
  wire [9:0]  k_rsh = 10'd158 - ua.e;
  wire [56:0] k     = (k_rsh > 10'd33) ? 57'd0 : ({ua.m, 33'b0} >> k_rsh[5:0]);
  wire        k_t   = (|k[23:0]) | ((k_rsh > 10'd33) & ~ua.zero);
  wire        k_up  = fp_round_up(rm, a[31], k[25], k[24], k_t);
  wire [32:0] k_mag = {1'b0, k[56:25]} + {32'b0, k_up};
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
        if (spec_q)  begin y = spec_y_q; flags[4] = nv_q; end
        else if (rz) y = {rzs, 31'b0};
        else         begin y = rnd[31:0]; flags[2:0] = rnd[34:32]; end
      FMIN, FMAX: begin
        y = (ua.nan & ub.nan) ? FP_QNAN : ua.nan ? b : ub.nan ? a : (a_lt_b ^ (op == FMAX)) ? a : b;
        flags[4] = ab_snan;
      end
      FSGNJ:   y = {b[31], a[30:0]};
      FSGNJN:  y = {~b[31], a[30:0]};
      FSGNJX:  y = {a[31] ^ b[31], a[30:0]};
      FEQ:     begin y = {31'b0, feq};       flags[4] = ab_snan; end
      FLT:     begin y = {31'b0, flt};       flags[4] = ab_nan;  end
      FLE:     begin y = {31'b0, flt | feq}; flags[4] = ab_nan;  end
      FCLASS:  y = fclass;
      FCVT_WS, FCVT_WUS: begin y = k_y; flags[4] = k_nv; flags[0] = ~k_nv & (k[24] | k_t); end
      default: ;
    endcase
  end
endmodule
