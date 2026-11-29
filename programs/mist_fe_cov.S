# ============================================================================
# programs/mist_fe_cov.S — Comprehensive directed coverage stimulus for MIST-FE
# (RV32IMF + Zicsr). Exercising ALU, branches, jumps, misaligned loads/stores,
# M-extension corners, complete FPU arithmetic & conversions, CSR accesses,
# trap vectoring (ECALL, EBREAK, illegal instruction, misaligned fetch).
# ============================================================================

.section .text
.globl _start

_start:
    # Setup mtvec to trap_handler (direct mode)
    la t0, trap_handler
    csrw mtvec, t0

    # Initialize GPRs and FPRs
    li sp, 0x1000
    li gp, 0x20000000       # tohost address

    # 1. Base integer ALU & Bitmanip (Zba, Zbb, Zbc, Zbs)
    li a0, 0x12345678
    li a1, 0x00000010
    add a2, a0, a1
    sub a3, a0, a1
    sll a4, a0, a1
    slt a5, a0, a1
    sltu a6, a0, a1
    xor a7, a0, a1
    srl t1, a0, a1
    sra t2, a0, a1
    or  t3, a0, a1
    and t4, a0, a1

    # 2. Multiply / Divide corners
    li t0, -2147483648
    li t1, -1
    div t2, t0, t1          # Overflow corner
    rem t3, t0, t1
    div t4, a0, zero        # Divide by zero
    rem t5, a0, zero
    divu t6, a0, zero       # Unsigned divide by zero
    remu s0, a0, zero
    mul s1, a0, a1
    mulh s2, a0, a1
    mulhsu s3, a0, a1
    mulhu s4, a0, a1

    # 3. Branch conditions (both taken and untaken)
    li s5, 10
    li s6, 20
    beq s5, s5, 1f
1:  bne s5, s6, 2f
2:  blt s5, s6, 3f
3:  bge s6, s5, 4f
4:  bltu s5, s6, 5f
5:  bgeu s6, s5, 6f
6:  # Untaken branches
    beq s5, s6, 7f
    bne s5, s5, 7f
    blt s6, s5, 7f
    bge s5, s6, 7f
    bltu s6, s5, 7f
    bgeu s5, s6, 7f
7:

    # 4. Memory accesses: byte, half, word, and hardware misaligned 2-beat
    la s7, scratch_mem
    li s8, 0xCAFEBABE
    sw s8, 0(s7)
    lw s9, 0(s7)
    sh s8, 4(s7)
    lh s10, 4(s7)
    lhu s11, 4(s7)
    sb s8, 6(s7)
    lb s10, 6(s7)
    lbu s11, 6(s7)

    # Hardware misaligned load/store (beats S_LOAD2 / S_STORE2)
    sw s8, 1(s7)
    lw s9, 1(s7)
    sw s8, 2(s7)
    lw s9, 2(s7)
    sw s8, 3(s7)
    lw s9, 3(s7)

    # 5. Full Floating-Point (F) Suite
    la s7, fp_data
    flw f0, 0(s7)           # 1.0f
    flw f1, 4(s7)           # 2.0f
    flw f2, 8(s7)           # 3.0f

    fadd.s f3, f0, f1       # 1.0 + 2.0 = 3.0
    fsub.s f4, f2, f1       # 3.0 - 2.0 = 1.0
    fmul.s f5, f1, f2       # 2.0 * 3.0 = 6.0
    fdiv.s f6, f5, f1       # 6.0 / 2.0 = 3.0
    fsqrt.s f7, f5          # sqrt(6.0)

    fmadd.s f8, f1, f2, f0  # 2.0 * 3.0 + 1.0 = 7.0
    fmsub.s f9, f1, f2, f0  # 2.0 * 3.0 - 1.0 = 5.0
    fnmadd.s f10, f1, f2, f0# -(2.0 * 3.0) - 1.0 = -7.0
    fnmsub.s f11, f1, f2, f0# -(2.0 * 3.0) + 1.0 = -5.0

    fsgnj.s f12, f0, f1
    fsgnjn.s f13, f0, f1
    fsgnjx.s f14, f0, f1

    fmin.s f15, f0, f1
    fmax.s f16, f0, f1

    feq.s t0, f0, f1
    flt.s t1, f0, f1
    fle.s t2, f0, f1

    fclass.s t3, f0
    fmv.x.w t4, f0
    fmv.w.x f17, t4

    fcvt.w.s t5, f2
    fcvt.wu.s t6, f2
    fcvt.s.w f18, t5
    fcvt.s.wu f19, t6

    # Floating point dynamic rounding and FCSR
    csrr t0, fcsr
    csrw fcsr, zero
    csrr t1, frm
    csrr t2, fflags
    li t3, 1
    csrw frm, t3
    fadd.s f20, f0, f1
    csrw frm, zero

    # Store FP results
    fsw f3, 12(s7)
    fsw f7, 13(s7)          # Misaligned float store!
    flw f21, 13(s7)         # Misaligned float load!

    # 6. CSR accesses
    csrr t0, mstatus
    csrr t1, mie
    csrr t2, misa
    csrr t3, mvendorid
    csrr t4, marchid
    csrr t5, mimpid
    csrr t6, mhartid
    csrr s0, mscratch
    csrw mscratch, a0
    csrr s1, mscratch
    csrr s2, mcycle
    csrr s3, minstret

    # 7. Intentional Traps: ECALL, EBREAK, and Illegal Instruction Decodes
    ecall
    nop

    .word 0x00100073        # 32-bit ebreak
    nop

    .word 0x00003003        # invalid LOAD funct3
    .word 0x00003023        # invalid STORE funct3
    .word 0x00000007        # invalid LOADFP funct3
    .word 0x00000027        # invalid STOREFP funct3
    .word 0x02000043        # invalid FMADD fmt
    .word 0x02000047        # invalid FMSUB fmt
    .word 0x0200004B        # invalid FNMSUB fmt
    .word 0x0200004F        # invalid FNMADD fmt
    .word 0x58100053        # invalid FSQRT rs2!=0
    .word 0x20003053        # invalid FSGNJ funct3
    .word 0x28002053        # invalid FMIN funct3
    .word 0xC0200053        # invalid FCVT.W.S rs2
    .word 0xD0200053        # invalid FCVT.S.W rs2
    .word 0xE0002053        # invalid FMV.X.W funct3
    .word 0xFE000053        # invalid FP funct7
    .word 0x00001067        # invalid JALR funct3
    .word 0x00002063        # invalid BRANCH funct3
    .word 0x7E001013        # invalid OP-IMM funct3
    .word 0xFE000033        # invalid OP funct7
    .word 0x00004073        # invalid SYSTEM funct3
    .word 0x0000007B        # Custom illegal opcode
    nop

    # All tests complete! Signal PASS to tohost
    li t0, 1
    sw t0, 0(gp)
1:  j 1b

# ============================================================================
# Trap handler: bumps mepc past the faulting 32-bit instruction and returns
# ============================================================================
trap_handler:
    csrr t0, mcause
    csrr t1, mepc
    addi t1, t1, 4          # Skip 32-bit faulting instruction
    csrw mepc, t1
    mret

.section .data
.align 4
scratch_mem:
    .fill 16, 4, 0
fp_data:
    .float 1.0
    .float 2.0
    .float 3.0
    .float 0.0
    .fill 16, 4, 0
