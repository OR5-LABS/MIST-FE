// priv_test.S - directed, self-checking test of the machine-mode rules around the FPU:
// mstatus.FS, fflags of register moves, CSR access rights and fields, misaligned atomics,
// WFI, reserved encodings, counters, misaligned jumps and misaligned FP memory accesses.
// Writes 1 to tohost on PASS, else the failing test number (>= 2).
    .option norvc
    .section .text.init, "ax"
    .globl _start

// expect a trap with cause \c (and \c only) from the instruction that follows
    .macro EXPECT c
    li   s0, \c                  // cause to expect
    li   s1, 0                   // causes seen
    .endm
    .macro TRAPPED
    addi a0, a0, 1
    li   t1, 1
    bne  s1, t1, fail
    li   s0, -1
    .endm
    .macro CHECK r, v
    addi a0, a0, 1
    li   t1, \v
    bne  \r, t1, fail
    .endm

_start:
    li   t0, 0x20000000          // tohost
    li   a0, 1
    li   s0, -1                  // no trap expected
    la   t1, handler
    csrw mtvec, t1

    // 2, 3: a register move changes no flag, whatever the bits are (f1 = signalling NaN)
    csrw fflags, x0
    li   t2, 0x7f800001
    fmv.w.x f0, t2
    fmv.w.x f1, t2
    csrr t3, fflags
    CHECK t3, 0
    fmv.x.w t2, f1
    csrr t3, fflags
    CHECK t3, 0

    // 4, 5: FS = Clean stays clean when nothing changes, becomes Dirty (with SD) by an f write
    li   t2, 0x6000
    csrc mstatus, t2
    li   t2, 0x4000
    csrs mstatus, t2
    fmv.x.w t2, f1
    csrr t3, mstatus
    CHECK t3, 0x5800
    fmv.w.x f2, x0
    csrr t3, mstatus
    CHECK t3, 0x80007800

    // 6 to 11: FS = Off makes FP instructions, FP memory accesses and fcsr illegal; no effect
    li   t2, 0x6000
    csrc mstatus, t2
    EXPECT 2
    fadd.s f2, f2, f2
    TRAPPED
    EXPECT 2
    flw  f2, 0(x0)
    TRAPPED
    la   a2, word
    EXPECT 2
    fsw  f1, 0(a2)
    TRAPPED
    lw   t3, 0(a2)
    CHECK t3, 0x12345678
    EXPECT 2
    csrw fcsr, t1                // t1 is not zero
    TRAPPED
    li   t2, 0x2000
    csrs mstatus, t2
    csrr t3, fcsr
    CHECK t3, 0

    // 12, 13: CSRs that do not exist; 14, 15: read-only CSRs can be read but not written
    EXPECT 2
    csrr t3, 0x3a0               // pmpcfg0
    TRAPPED
    EXPECT 2
    csrw 0x180, x0               // satp
    TRAPPED
    EXPECT 2
    csrw mhartid, x0
    TRAPPED
    csrr t3, mhartid
    CHECK t3, 0

    // 16 to 20: fields without a function read as zero
    li   t2, -1
    csrw mie, t2
    csrr t3, mie
    csrw mie, x0
    CHECK t3, 0x888
    csrr t4, mtvec
    ori  t2, t4, 3
    csrw mtvec, t2
    csrr t3, mtvec
    sub  t3, t3, t4
    CHECK t3, 0
    li   t2, 0x1003
    csrw mepc, t2
    csrr t3, mepc
    CHECK t3, 0x1000
    csrr t4, mstatus
    li   t2, -1
    csrw mstatush, t2
    li   t2, 0xffffe777          // everything but MPP, MIE and MPIE
    csrs mstatus, t2
    csrr t3, mstatus
    CHECK t3, 0x80007880          // MPIE is 1 after the returns above
    csrw mstatus, x0
    csrr t3, mstatus
    CHECK t3, 0x1800
    csrw mstatus, t4

    // 21 to 26: misaligned atomics trap and change nothing; mtval has the address
    la   a2, word + 2
    EXPECT 4
    lr.w t3, (a2)
    TRAPPED
    EXPECT 6
    sc.w t3, x0, (a2)
    TRAPPED
    EXPECT 6
    amoadd.w t3, t0, (a2)
    TRAPPED
    csrr t3, mtval
    sub  t3, t3, a2
    CHECK t3, 0
    lw   t3, -2(a2)
    CHECK t3, 0x12345678
    addi a2, a2, -2
    amoadd.w t3, x0, (a2)
    CHECK t3, 0x12345678

    // 27: WFI completes. 28 to 30: reserved encodings
    EXPECT -1
    wfi
    CHECK s1, 0
    EXPECT 2
    .word 0x40007033 | (5 << 7)  // funct7 of SUB with funct3 of AND
    TRAPPED
    EXPECT 2
    .word 0x00000073 | (1 << 7)  // ECALL with rd = 1
    TRAPPED
    EXPECT 2
    .word 0xe0100053 | (5 << 7)  // FMV.X.W with rs2 = 1
    TRAPPED

    // 31 to 33: illegal instructions of the multi-cycle kinds trap too
    EXPECT 2
    .word 0x00003003             // LD x0, 0(x0)
    TRAPPED
    EXPECT 2
    .word 0x00003007             // FLD
    TRAPPED
    EXPECT 2
    .word 0x1820d1d3             // FDIV.S with the reserved rounding mode 5
    TRAPPED

    // 34: an instruction that traps is not counted (the handler has 8 instructions)
    EXPECT 11
    csrr t2, minstret
    ecall
    csrr t3, minstret
    sub  t3, t3, t2
    CHECK t3, 9
    // 35: the counter can be written, and the write replaces the count of that instruction
    li   t2, 1000
    csrw minstret, t2
    csrr t3, minstret
    CHECK t3, 1000
    // 36: cycle and instret are readable copies
    csrr t2, instret
    csrr t3, minstret
    sub  t3, t3, t2
    CHECK t3, 1

    // 37 to 46: a jump or taken branch to an address that is not a multiple of 4 traps, writes no
    // register, and mtval has the target. A branch that is not taken does not trap.
    li   t4, 77
    EXPECT 0
    .word 0x00200eef             // jal t4, .+2
    TRAPPED
    CHECK t4, 77
    csrr t3, mtval
    csrr t5, mepc                // moved on by the handler
    sub  t3, t3, t5
    CHECK t3, -2
    la   t2, handler + 2
    EXPECT 0
    jalr t4, 1(t2)               // bit 0 is dropped, bit 1 stays
    TRAPPED
    CHECK t4, 77
    csrr t3, mtval
    sub  t3, t3, t2
    CHECK t3, 0
    EXPECT 0
    .word 0x00000163             // beq x0, x0, .+2
    TRAPPED
    EXPECT 0
    .word 0x00001163             // bne x0, x0, .+2
    CHECK s1, 0
    li   s0, -1

    // the programmable counters: event 2 counts instructions, 1 cycles, 0 nothing; both halves can be written
    csrw mhpmevent3, 2
    csrw mhpmcounter3, x0
    csrr t2, mhpmcounter3
    CHECK t2, 0
    csrr t2, mhpmcounter3
    csrr t3, minstret
    csrr t4, mhpmcounter3
    sub  t4, t4, t2
    CHECK t4, 2
    csrw mhpmcounter3, x0
    csrw mhpmcounter3h, 5        // a write to one half replaces the count of that instruction
    csrr t3, mhpmcounter3
    csrr t2, mhpmcounter3h
    CHECK t3, 0
    CHECK t2, 5
    csrw mhpmevent6, 1
    csrr t2, mhpmcounter6
    csrr t3, mcycle
    csrr t4, mhpmcounter6
    csrr t5, mcycle
    sub  t4, t4, t2
    sub  t5, t5, t3
    sub  t4, t4, t5
    CHECK t4, 0
    csrw mhpmevent6, x0
    csrr t2, mhpmcounter6
    nop
    csrr t3, mhpmcounter6
    sub  t3, t3, t2
    CHECK t3, 0
    csrr t2, mhpmevent3
    CHECK t2, 2
    csrw mhpmcounter7, t0        // no hardware behind it
    csrr t2, mhpmcounter7
    CHECK t2, 0

    // no trigger: tselect, tdata1 and tdata2 read as zero. mcounteren needs user mode
    csrw 0x7a0, t0
    csrr t2, 0x7a0
    CHECK t2, 0
    csrr t2, 0x7a1
    CHECK t2, 0
    EXPECT 2
    csrr t2, mcounteren
    TRAPPED

    // fcsr: frm and fflags are its fields; a flag stays set until it is written; conversions and compares set flags
    csrw fcsr, x0
    csrwi frm, 3
    li   t2, 0x7f800001
    fmv.w.x f1, t2
    flt.s t2, f1, f1             // NV
    csrr t3, fcsr
    CHECK t3, 0x70
    csrci fflags, 16
    li   t2, 0x01000001
    fcvt.s.w f2, t2              // NX, rounded up
    fmv.x.w t2, f2
    CHECK t2, 0x4b800001
    csrr t3, fcsr
    CHECK t3, 0x61
    csrw fcsr, x0

    // misaligned FLW and FSW complete in hardware
    la   a2, word
    flw  f3, 0(a2)
    fsw  f3, 5(a2)
    lw   t2, 5(a2)
    CHECK t2, 0x12345678
    flw  f4, 5(a2)
    fmv.x.w t2, f4
    CHECK t2, 0x12345678

    // last: with timer and software interrupt pending, software comes first
    li   t2, 0x02000000
    li   t3, 1
    sw   t3, 0(t2)               // msip
    li   t2, 0x02004000
    sw   x0, 0(t2)               // mtimecmp
    sw   x0, 4(t2)
    la   t1, irq
    csrw mtvec, t1
    li   t2, 0x88
    csrw mie, t2
    csrsi mstatus, 8
    nop
    nop
    addi a0, a0, 1               // no interrupt was taken
    j    fail
irq:
    csrr t3, mcause
    CHECK t3, 0x80000003

    li   a0, 1
fail:
    sw   a0, 0(t0)
1:  j    1b

    .align 2
handler:                         // counts the expected cause in s1, fails on any other
    csrr t5, mcause
    bne  t5, s0, fail
    addi s1, s1, 1
    csrr t5, mepc
    addi t5, t5, 4
    csrw mepc, t5
    nop
    mret
    .align 2
word:
    .word 0x12345678, 0, 0, 0
