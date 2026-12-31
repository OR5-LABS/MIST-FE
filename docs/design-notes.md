# MIST-FE design notes

The scalar core is the shared fast core of the family; the floating-point side is a module of its own.

## Scalar core

`shared/mist_es/rtl/mist_es_core.sv`: one instruction at a time, a fetch and an execute cycle for most instructions. MIST-FE sets
these parameters:

| Parameter | Value | Meaning |
| :--- | :---: | :--- |
| `ATOMIC` | 1 | LR, SC and AMO |
| `FPU` | 1 | FP opcodes go to the unit, `FLW` and `FSW` use the load and store path, `mstatus.FS`, `misa.F` |
| `RVC` | 0 | All instructions are 32 bits long: a jump to an address that is not a multiple of 4 traps |
| `HPM` | 4 | `mhpmcounter3` to `mhpmcounter6` with `mhpmevent3` to `mhpmevent6` |
| `M_ONLY` | 1 | CSR list of a hart with machine mode; `tselect`, `tdata1`, `tdata2` read as zero |
| `EBREAK_TVAL` | 0 | `mtval` is 0 after an EBREAK |

The defaults of the new parameters keep the shared core as other cores use it.

**Memory interface.** Memories are synchronous. A cycle with `imem_en` or `dmem_re` = 1 presents an address, and the data is used in the
next cycle. `dmem_we` writes at the end of its cycle. With `mem_stall` = 1 the core waits, presents nothing new, and takes read data in the
first cycle with `mem_stall` = 0.

**Interrupts** are taken between instructions, in the fetch cycle, with the priority external, software, timer.

## Floating-point side

An FP instruction takes the core from its execute state to `S_VEC`, where it waits for `mist_fe_fp.sv`. That module holds the f registers,
`fcsr`, the decoder of the FP instructions and the two arithmetic units. The f registers are read in the execute cycle into the operand
registers of the unit. The result returns through the result register of the core and is written one cycle after the instruction, before
the next one reads its operands.

`mist_fe_fpu.sv` computes everything except division and square root. Add, multiply and the fused instructions share one datapath for
a·m + d, rounded once. Every step starts and ends in registers:

| Cycle | Fused, add, multiply | Integer to float | Float to integer |
| :---: | :--- | :--- | :--- |
| 1 | Product, exponents, NaN and infinity | Magnitude | Align |
| 2 | Align the smaller operand | Count leading zeros | Round |
| 3 | Add | Normalise | Range and sign |
| 4 | Count leading zeros | Round | |
| 5 | Normalise | | |
| 6 | Round | | |

Moves, compares, minimum, maximum, classify, sign injection and accesses to `fcsr` take one cycle in the unit.
`mist_fe_fdivsqrt.sv` computes one bit of a quotient or root per cycle.

- **Operands** stay in their registers while an instruction is in the unit, so the steps need no enable signals.
- **Flags** are added to `fflags` in the cycle after the instruction.
- **`mstatus.FS`** is Initial after reset. It becomes Dirty when an f register is written, when `fcsr` is written, or when an instruction
  sets a flag that was not set. With FS = Off, FP instructions, `FLW`, `FSW` and accesses to `fcsr` are illegal instructions.
- **Rounding modes** 5 and 6, and 7 with a reserved value in `frm`, are illegal instructions.

## Debug

`mist_fe_debug.sv` is the JTAG transport and debug module. The debug port of the core reaches x0 to x31 (register numbers `0x1000` on), f0 to
f31 (`0x1020` on) and the CSRs, `fflags`, `frm` and `fcsr` included. The cycle counter stops while the hart is halted, as `dcsr.stopcount`
reports.

## Instruction timing

Clock cycles for each instruction, with fetch, measured in simulation with memories without wait states:

| Group | Instructions | Cycles | Notes |
| :--- | :--- | :---: | :--- |
| **Arithmetic, Fused** | `FADD.S`, `FSUB.S`, `FMUL.S`, `FMADD.S`, `FMSUB.S`, `FNMADD.S`, `FNMSUB.S` | 8 | One datapath computes a·b + c with one rounding; add and multiply are cases of it |
| **Division / Sqrt** | `FDIV.S`, `FSQRT.S` | 33 | One result bit per cycle; up to 83 with subnormal operands or results, 5 for special values |
| **Compare, MinMax, Classify** | `FEQ.S`, `FLT.S`, `FLE.S`, `FMIN.S`, `FMAX.S`, `FCLASS.S` | 3 | Quiet and signaling NaN as in the F extension |
| **Float to Integer** | `FCVT.W.S`, `FCVT.WU.S` | 5 | |
| **Integer to Float** | `FCVT.S.W`, `FCVT.S.WU` | 6 | |
| **Moves, Sign-Injection** | `FMV.X.W`, `FMV.W.X`, `FSGNJ.S`, `FSGNJN.S`, `FSGNJX.S` | 3 | |
| **Load / Store** | `FLW`, `FSW` | 3, 2 | One more when misaligned |
| **Integer** | ALU, branch, jump, CSR / load / store | 2 / 3 / 2 | Load and store: one more when misaligned |
| **Integer Multiply / Divide** | `MUL*` / `DIV*`, `REM*` | 4 / 37 | |
| **Atomics** | `LR.W` / `AMO*.W` | 4 / 6 | |
