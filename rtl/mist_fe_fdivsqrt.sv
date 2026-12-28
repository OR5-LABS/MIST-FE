// ============================================================================
// mist_fe_fdivsqrt.sv - iterative single-precision FDIV.S and FSQRT.S.
//
// One result bit per cycle; division and square root share the remainder register and
// the subtractor. Subnormal operands are normalised and subnormal results shifted into
// place one bit per cycle, so only those take longer.
// Flags {NV, DZ, OF, UF, NX}; results and flags as in mist_fe_fpu.sv.
//
// `start` is accepted when `busy` is 0; `done` is high for one cycle with y and flags.
// ============================================================================
`default_nettype none

module mist_fe_fdivsqrt
  import mist_fe_fpu_pkg::*;
(
  input  wire        clk,
  input  wire        rst,
  input  wire        start,
  input  wire        is_sqrt,   // 0 = a/b, 1 = sqrt(a)
  input  wire [2:0]  rm,        // rounding mode (latched at start)
  input  wire [31:0] a,
  input  wire [31:0] b,
  output wire        busy,
  output reg         done,
  output reg  [31:0] y,
  output reg  [4:0]  flags
);
  localparam logic [2:0] S_IDLE = 3'd0, S_LOAD = 3'd1, S_ITER = 3'd2, S_NORM = 3'd3, S_ROUND = 3'd4;
  logic [2:0]  st;
  logic        root, sa, sb;            // square root; operand signs
  logic [2:0]  rrm;
  logic [7:0]  xa, xb;                  // exponent fields as given
  logic [23:0] ma, mb;                  // significands, normalised in S_LOAD
  logic signed [10:0] ea, eb, e;        // biased exponents
  logic [4:0]  cnt;
  logic [27:0] rem;                     // partial remainder
  logic [25:0] q, rad;                  // result bits; radicand bits still to use
  logic        t;                       // nonzero bits below q
  assign busy = (st != S_IDLE);

  // classes of the latched operands
  wire a_zero = (xa == 0) && (ma == 0), b_zero = (xb == 0) && (mb == 0);
  wire a_inf  = (&xa) && (ma[22:0] == 0), b_inf = (&xb) && (mb[22:0] == 0) && !root;
  wire a_nan  = (&xa) && (ma[22:0] != 0), b_nan = (&xb) && (mb[22:0] != 0) && !root;
  wire snan   = (a_nan & ~ma[22]) | (b_nan & ~mb[22]);
  wire sgn    = ~root & (sa ^ sb);
  wire bad    = root ? (sa & ~a_zero) : ((a_inf & b_inf) | (a_zero & b_zero));

  // one step: subtract 2b (division) or {root,01} (square root) if it fits
  wire [28:0] sh    = root ? {rem[26:0], rad[25:24]} : {rem, 1'b0};
  wire [29:0] trial = {1'b0, sh} - (root ? {2'b0, q, 2'b01} : {5'b0, mb, 1'b0});
  wire [34:0] rnd   = fp_round(rrm, sgn, 10'(e - 11'sd1), q, t);

  always_ff @(posedge clk) begin
    done <= 1'b0;
    if (rst) st <= S_IDLE;
    else case (st)
      S_IDLE: if (start) begin
        root <= is_sqrt; rrm <= rm; sa <= a[31]; sb <= b[31]; xa <= a[30:23]; xb <= b[30:23];
        ma <= {a[30:23] != 0, a[22:0]};  mb <= {b[30:23] != 0, b[22:0]};
        ea <= {3'b0, a[30:24], a[23] | (a[30:23] == 0)};
        eb <= {3'b0, b[30:24], b[23] | (b[30:23] == 0)};
        st <= S_LOAD;
      end
      S_LOAD: begin
        flags <= 5'b0; cnt <= 5'd25; q <= '0; t <= 1'b0;
        rem   <= root ? 28'd0 : {4'b0, ma};
        rad   <= ea[0] ? {1'b0, ma, 1'b0} : {ma, 2'b0};        // odd true exponent: twice the significand
        e     <= root ? ((ea + 11'sd127) >>> 1) : (ea - eb + 11'sd127);
        if (a_nan | b_nan | bad)      begin y <= FP_QNAN; flags <= {snan | (bad & ~a_nan & ~b_nan), 4'b0}; done <= 1'b1; st <= S_IDLE; end
        else if (root & a_zero)       begin y <= {sa, 31'b0}; done <= 1'b1; st <= S_IDLE; end
        else if (a_inf | (b_zero & ~root)) begin
          y <= {sgn, 31'h7F80_0000}; flags <= {1'b0, ~a_inf, 3'b0}; done <= 1'b1; st <= S_IDLE;
        end
        else if (a_zero | b_inf)      begin y <= {sgn, 31'b0}; done <= 1'b1; st <= S_IDLE; end
        else if (~ma[23] | (~mb[23] & ~root)) begin             // a subnormal operand
          if (~ma[23])         begin ma <= ma << 1; ea <= ea - 11'sd1; end
          if (~mb[23] & ~root) begin mb <= mb << 1; eb <= eb - 11'sd1; end
        end
        else st <= S_ITER;
      end
      S_ITER: begin
        rem <= trial[29] ? sh[27:0] : trial[27:0];
        q   <= {q[24:0], ~trial[29]};
        rad <= rad << 2;
        cnt <= cnt - 5'd1;
        if (cnt == 5'd0) st <= S_NORM;
      end
      // take the remainder as sticky and normalise a quotient below 1
      S_NORM: begin
        t <= (rem != 0);
        if (~q[25]) begin q <= q << 1; e <= e - 11'sd1; end
        st <= S_ROUND;
      end
      S_ROUND:                                                  // first shift down to the subnormal range
        if (e < 11'sd1 && q != 0) begin q <= q >> 1; t <= t | q[0]; e <= e + 11'sd1; end
        else if (e < 11'sd1)      e <= 11'sd1;
        else begin y <= rnd[31:0]; flags <= {2'b0, rnd[34:32]}; done <= 1'b1; st <= S_IDLE; end
      default: st <= S_IDLE;
    endcase
  end
endmodule

`default_nettype wire
