// fp_test.S — directed, self-checking RV32F test for the MIST-FE core.
// Builds operands from integer bit patterns via fmv.w.x, runs each F-extension
// op, and compares the bit-exact result. Writes 1 to tohost on full PASS, or a
// per-test fail code (>=2) on the first mismatch.  No data section needed.
    .section .text.init, "ax"
    .globl _start
_start:
    fmv.w.x f0, x0
    li   sp, 0x80008000
    li   t0, 0x20000000          // t0 = tohost (reserved)

    // ---- FADD.S : 1.0 + 2.0 = 3.0 (0x40400000) -------------------------
    li   a0, 2
    li   a1, 0x3F800000
    fmv.w.x f1, a1               // f1 = 1.0
    li   a2, 0x40000000
    fmv.w.x f2, a2               // f2 = 2.0
    fadd.s  f3, f1, f2
    fmv.x.w a3, f3
    li   a4, 0x40400000
    bne  a3, a4, fail

    // ---- FSUB.S : 3.0 - 2.0 = 1.0 --------------------------------------
    li   a0, 3
    fsub.s  f4, f3, f2
    fmv.x.w a3, f4
    li   a4, 0x3F800000
    bne  a3, a4, fail

    // ---- FMUL.S : 3.0 * 2.0 = 6.0 (0x40C00000) -------------------------
    li   a0, 4
    fmul.s  f5, f3, f2
    fmv.x.w a3, f5
    li   a4, 0x40C00000
    bne  a3, a4, fail

    // ---- FSGNJ.S : inject sign of -2.0 onto 1.0 -> -1.0 (0xBF800000) ---
    li   a0, 5
    li   a2, 0xC0000000
    fmv.w.x f6, a2               // f6 = -2.0
    fsgnj.s f7, f1, f6
    fmv.x.w a3, f7
    li   a4, 0xBF800000
    bne  a3, a4, fail

    // ---- FMIN.S(1.0,2.0)=1.0 ; FMAX.S(1.0,2.0)=2.0 --------------------
    li   a0, 6
    fmin.s  f8, f1, f2
    fmv.x.w a3, f8
    li   a4, 0x3F800000
    bne  a3, a4, fail
    li   a0, 7
    fmax.s  f9, f1, f2
    fmv.x.w a3, f9
    li   a4, 0x40000000
    bne  a3, a4, fail

    // ---- FCVT.W.S : (int)3.0 = 3 --------------------------------------
    li   a0, 8
    fcvt.w.s a3, f3
    li   a4, 3
    bne  a3, a4, fail

    // ---- FCVT.S.W : (float)7 = 7.0 (0x40E00000) -----------------------
    li   a0, 9
    li   a5, 7
    fcvt.s.w f10, a5
    fmv.x.w a3, f10
    li   a4, 0x40E00000
    bne  a3, a4, fail

    // ---- FEQ.S(1.0,1.0)=1 ; FLT.S(1.0,2.0)=1 ; FLE.S(2.0,1.0)=0 -------
    li   a0, 10
    feq.s   a3, f1, f1
    li   a4, 1
    bne  a3, a4, fail
    li   a0, 11
    flt.s   a3, f1, f2
    li   a4, 1
    bne  a3, a4, fail
    li   a0, 12
    fle.s   a3, f2, f1
    li   a4, 0
    bne  a3, a4, fail

    // ---- FCLASS.S(1.0) -> +normal = bit6 = 0x40 -----------------------
    li   a0, 13
    fclass.s a3, f1
    li   a4, 0x40
    bne  a3, a4, fail

    // ---- RNE tie-to-even: 1.0 + 2^-24 -> 1.0 --------------------------
    li   a0, 14
    li   a2, 0x33800000          // 2^-24 = exactly half a ULP of 1.0
    fmv.w.x f11, a2
    fadd.s  f12, f1, f11
    fmv.x.w a3, f12
    li   a4, 0x3F800000          // ties to even -> stays 1.0
    bne  a3, a4, fail

    // ---- FSW then FLW round-trip through DRAM -------------------------
    li   a0, 15
    li   a1, 0x40490FDB          // ~pi
    fmv.w.x f13, a1
    li   a5, 0x80000100
    fsw  f13, 0(a5)
    flw  f14, 0(a5)
    fmv.x.w a3, f14
    bne  a3, a1, fail

    // ---- FCSR: fflags should be NONZERO after an inexact add ----------
    // 1.0 + 2^-25 is inexact (rounds down) -> NX flag set.
    li   a0, 16
    csrw fflags, zero
    li   a2, 0x33000000          // 2^-25
    fmv.w.x f15, a2
    fadd.s  f16, f1, f15         // inexact
    csrr a3, fflags
    beqz a3, fail                // expect at least NX set

    // ---- misa must advertise RV32IMAF (base + I + M + A + F) ---------
    li   a0, 17
    csrr a3, misa
    li   a4, 0x40001121          // (1<<30)|I(1<<8)|M(1<<12)|F(1<<5)|A(1<<0)
    bne  a3, a4, fail

    // ---- fused, division, square root, subnormals, flags in the core ---
    .macro FCHK n, r, v, fl       // result bits and exact flags
    li   a0, \n
    fmv.x.w a3, \r
    li   a4, \v
    bne  a3, a4, fail
    csrrw a3, fflags, x0
    li   a4, \fl
    bne  a3, a4, fail
    .endm
    .macro FSET r, v
    li   a5, \v
    fmv.w.x \r, a5
    .endm
    csrw fflags, x0
    FSET f1, 0x3F800000           // 1.0
    FSET f2, 0x40000000           // 2.0
    FSET f3, 0x40400000           // 3.0
    fmadd.s  f4, f2, f3, f1       //  2*3+1 = 7
    FCHK 18, f4, 0x40E00000, 0
    fmsub.s  f4, f2, f3, f1       //  2*3-1 = 5
    FCHK 19, f4, 0x40A00000, 0
    fnmsub.s f4, f2, f3, f1       // -2*3+1 = -5
    FCHK 20, f4, 0xC0A00000, 0
    fnmadd.s f4, f2, f3, f1       // -2*3-1 = -7
    FCHK 21, f4, 0xC0E00000, 0
    FSET f5, 0x3F800001           // (1+u)^2 - (1+2u) = u^2: only with one rounding
    FSET f6, 0xBF800002
    fmadd.s  f4, f5, f5, f6
    FCHK 22, f4, 0x28800000, 0
    fdiv.s   f4, f1, f3           // 1/3, inexact
    FCHK 23, f4, 0x3EAAAAAB, 1
    fsqrt.s  f4, f2
    FCHK 24, f4, 0x3FB504F3, 1
    fdiv.s   f4, f1, f0           // 1/0 = inf, DZ
    FCHK 25, f4, 0x7F800000, 8
    FSET f7, 0x00800000           // 2^-126
    FSET f8, 0x3F000000           // 0.5
    fmul.s   f4, f7, f8           // exact subnormal
    FCHK 26, f4, 0x00400000, 0
    fdiv.s   f4, f7, f2
    FCHK 27, f4, 0x00400000, 0
    fadd.s   f4, f4, f4           // and back
    FCHK 28, f4, 0x00800000, 0
    fdiv.s   f4, f7, f3           // inexact subnormal: UF and NX
    FCHK 29, f4, 0x002AAAAB, 3
    FSET f9, 0x7F7FFFFF
    fadd.s   f4, f9, f9           // OF and NX
    FCHK 30, f4, 0x7F800000, 5
    li   a5, 0x01000001           // 2^24+1 does not fit: NX
    fcvt.s.w f4, a5
    FCHK 31, f4, 0x4B800000, 1

    // ---- all good ----------------------------------------------------
    li   a0, 1
fail:
    sw   a0, 0(t0)
1:  j    1b
