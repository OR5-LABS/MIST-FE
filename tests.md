# Test report: MIST-FE

MIST-FE is a multi-cycle RV32IMAF core with a single-precision floating-point unit.

| | |
| :--- | :--- |
| Tested RTL | commit `f4049b9` |
| Simulator | Verilator 5.036 |
| Compiler | xPack GCC 14.2.0; GCC 15 for the architecture tests |
| Reference models | Spike `7d673bd`, Sail RISC-V model 0.17.1, Berkeley TestFloat 3e |
| FPGA tool and board | AMD Vivado 2023.2, Digilent Arty A7-100T |

## 1. Summary

| Test | What it checks | Amount | Result | Section |
| :--- | :--- | :--- | :--- | :---: |
| Repository regression | All suites of `build.sh` | 8 suites | 8 / 8 | 2 |
| Directed tests | FP instructions, rounding, CSRs, traps, debug | 5 programs and benches | pass | 3 |
| Architecture tests | Instructions, CSRs, traps, interrupts | 201 programs | 201 / 201 | 4 |
| Random programs against Spike | Whole core state after every instruction | 16,000,000 instructions | 0 differences | 5 |
| Upstream `riscv-tests` | RV32IMAF and machine mode | 88 programs | 87 / 88 | 6 |
| Berkeley TestFloat, level 1 | FPU results and flags | 123,746,352 vectors | 0 wrong | 7 |
| Instruction timing | Clock cycles for each instruction | 16 instructions each | measured | 8 |
| All instruction codes | Decoder against the specification | 2^30 32-bit codes, every 16-bit code | 0 errors | 9 |
| Planted bugs | Quality of the test benches | 21 bugs | 21 found | 10 |
| CoreMark, Dhrystone on the board | Scores at 100 MHz | 27.1 s, 3.8 s | validated | 11 |

## 2. Repository regression

`run_tests.sh` compares the exit code and the number of PASS and FAIL lines of every script with
`tests/expected.txt`. The GitHub workflow runs the same list.

| Suite | What it checks | PASS lines | FAIL lines | Result |
| :--- | :--- | :---: | :---: | :---: |
| `build.sh sim` | Self-checking program: ALU, branches, memory, traps | 1 | 0 | pass |
| `build.sh cosim` | The same program, each of its 142 retired instructions against the Python ISA model | 1 | 0 | pass |
| `build.sh fptest` | FP instructions in the core with result and flags | 1 | 0 | pass |
| `build.sh roundtest` | Static and dynamic rounding modes, trap on a reserved mode | 1 | 0 | pass |
| `build.sh privtest` | `mstatus.FS`, CSR rules, counters, jumps, misaligned accesses | 1 | 0 | pass |
| `build.sh fpu` | 40,191 stored TestFloat vectors, 600,000 operations against a model | 1 | 0 | pass |
| `build.sh rvfi` | RVFI trace: order numbers, PC chain, writes to `x0` | 1 | 0 | pass |
| `build.sh debug` | JTAG transport and debug module | 1 | 0 | pass |

## 3. Directed tests

| Program or bench | What it covers |
| :--- | :--- |
| `programs/build_smoke.py` | ALU, multiply and divide, branches, byte, halfword and word accesses, CSR access, ECALL and MRET |
| `sw/fp_test.S` | Arithmetic, fused, division, square root, subnormal results, compare, convert, classify, `FLW`, `FSW`, `misa` |
| `sw/fp_round_test.S` | Rounding modes from the instruction and from `frm`, trap on a reserved mode |
| `sw/priv_test.S` | `mstatus.FS`, CSR existence and access rights, CSR fields, misaligned atomics, reserved encodings, `minstret` and the programmable counters, traps of misaligned jumps, misaligned `FLW` and `FSW`, interrupt priority |
| `tb/tb_mist_fe_debug.sv` | JTAG: IDCODE, halt, resume, single step, `x` and `f` registers, `misa`, `dpc`, `fcsr`, memory |

## 4. RISC-V architecture tests

Suite: `riscv-arch-test` `ff048d2`. Every test compares its results with values computed by the Sail RISC-V model 0.17.1. Compiler: GCC 15.
Bench: the core with a 16 MB RAM and test devices for the timer, software and external interrupts.

| Group | Passed |
| :--- | :---: |
| I | 39 / 39 |
| M | 8 / 8 |
| Zmmul | 4 / 4 |
| Zaamo | 9 / 9 |
| Zalrsc | 2 / 2 |
| F | 80 / 80 |
| Zicsr | 6 / 6 |
| Zicntr | 2 / 2 |
| Zifencei | 1 / 1 |
| Exceptions | 7 / 7 |
| Interrupts | 12 / 12 |
| Machine-mode CSRs and trap return (Sm) | 30 / 30 |
| CSRs of the floating-point unit (ZicsrF) | 1 / 1 |
| **Total** | **201 / 201** |

The architectural choices given to the reference model are in `tests/act/mkconfig.py`. The tests read `time` through a trap handler.

## 5. Random programs against Spike

Random programs run at the same time on the RTL and on Spike, configured as RV32IMAF. After every instruction the bench compares the address, the
integer result, all 32 `f` registers, `fcsr`, the memory writes and the trap state. `mhpmcounter3` to `6` and their event registers are compared with a small model.

The generator writes straight code, branches, loops, calls, self-modified code, multiplications and divisions,
aligned and misaligned loads and stores, atomics and `LR`/`SC` pairs, CSR accesses, undefined codes, traps and interrupts.
Timer, software and external interrupts arrive at random times; many of them directly after the CSR write or `MRET` that enables them.
Floating-point instructions with all rounding modes, special values, FS = Off and undefined FP codes are mixed in.

| Configuration | Seeds | Instructions | Differences |
| :--- | :---: | ---: | ---: |
| Memories without wait states | 1000 – 1999, 8,000 instructions each | 8,000,000 | 0 |
| Random wait states on both memory ports | 3000 – 3999, 8,000 instructions each | 8,000,000 | 0 |

| | |
| :--- | ---: |
| Instructions, half of them with wait states on both memory ports | 16,000,000 |
| Traps | 479,147 |
| Interrupts | 1,098,292 |
| FP instructions that completed, `FLW` and `FSW` included | 1,155,818 |
| Fused / add, subtract, multiply | 158,405 / 200,499 |
| `FDIV.S`, `FSQRT.S` | 79,784 |
| FP instructions with FS = Off, which must trap | 119,737 |
| Illegal codes in the FP opcodes | 105,536 |
| Misaligned jump targets, which must trap | 20,334 |
| Accesses to the programmable counters, equal to the model | 97,279 |
| Differences | 0 |

Differences that the specification allows are accepted and counted by name: a failing `SC` after another store, atomic or trap of
the hart, the exception type of misaligned atomics, `mtvec` with direct mode, `marchid`, cycle counters, interrupt lines in `mip`, `mtval` = 0 after EBREAK,
and `mstatus.FS`, which Spike sets to Dirty when an instruction raises a flag that is set already.

## 6. Upstream riscv-tests

Physical memory, GCC 14.2.0, `tests/riscv-tests.sh`.

| Group | Passed |
| :--- | :---: |
| rv32ui | 43 / 43 |
| rv32um | 8 / 8 |
| rv32ua | 10 / 10 |
| rv32uf | 11 / 11 |
| rv32mi | 15 / 16 |
| **Total** | **87 / 88** |

`rv32mi/pmpaddr` is for cores with PMP: it reads back `pmpaddr0` to find the granularity. On MIST-FE the PMP CSRs raise an illegal-instruction
exception.

## 7. Floating-point units against Berkeley TestFloat

TestFloat Release 3e, level 1, seed 1, built with the RISC-V rules: canonical NaN, tininess after rounding. The two units are driven through their
own ports. The operands change to random values as soon as the unit has taken them, and the result is read in the cycle in which the core reads it.
Every vector compares the result and all five flags.

| Operations | Rounding modes | Vectors | Wrong |
| :--- | :---: | ---: | ---: |
| `FMADD.S`, `FMSUB.S`, `FNMSUB.S`, `FNMADD.S` | 5 | 122,664,960 | 0 |
| `FADD.S`, `FSUB.S`, `FMUL.S`, `FDIV.S` | 5 | 929,280 | 0 |
| `FSQRT.S` | 5 | 3,000 | 0 |
| `FCVT.W.S`, `FCVT.WU.S`, `FCVT.S.W`, `FCVT.S.WU` | 5 | 9,720 | 0 |
| `FEQ.S`, `FLT.S`, `FLE.S` | – | 139,392 | 0 |
| `FMIN.S`, `FMAX.S`, `FCLASS.S`, `FSGNJ.S`, `FSGNJN.S`, `FSGNJX.S` (against a model in the bench) | – | 600,000 | 0 |

The vectors come from 68 runs. The regression uses a stored sample of 40,191 vectors. Control: with one result bit flipped in every 1000th operation
(`FAULT=1`), the bench reports 46 errors in 46,464 vectors.

## 8. Instruction timing

Clock cycles with fetch, measured in simulation over 16 instructions each, memory without wait states:

| Instruction | Cycles | Instruction | Cycles |
| :--- | :---: | :--- | :---: |
| ALU, branch, jump, CSR | 2 | `FADD`, `FSUB`, `FMUL`, fused | 8 |
| Load / misaligned | 3 / 4 | `FDIV.S`, `FSQRT.S` | 33 |
| Store / misaligned | 2 / 3 | FP division by zero | 5 |
| Multiply | 4 | Compare, minimum, maximum, classify, sign injection, moves | 3 |
| Divide, remainder | 37 | `FCVT.W.S` / `FCVT.S.W` | 5 / 6 |
| `LR.W` / AMO | 4 / 6 | `FLW` / misaligned | 3 / 4 |
| Access to `fcsr`, `frm`, `fflags` | 3 | `FSW` / misaligned | 2 / 3 |

`FDIV.S` and `FSQRT.S` take longer with subnormal operands or results, up to 83 cycles in this measurement.

## 9. Check of all instruction codes

Every 32-bit code (all 2^30 codes with the low bits 11) and every 16-bit code goes through the decode logic of the core. The illegal-instruction
signal is compared with the specification, taken from `riscv-opcodes`; for the standard scalar and
floating-point instructions this reference was itself compared with Spike, code by code.

| | |
| :--- | :--- |
| RTL | `2b37dd6`, rtl identical to the tested commit |
| Declared instructions | RV32IMAF, Zicsr, Zifencei |
| Configuration | Machine mode, `mstatus.FS` on |
| Undefined codes that run | 0 |
| Legal codes that trap | 0 |

## 10. Test bench quality

Twenty-one bugs were planted, one at a time, in copies of the RTL (`tests/spike/bugs.py`). The checks run in the order stored TestFloat vectors, Spike,
`privtest`, `debug`; the table shows the first one that found the bug. The unchanged RTL passes the same checks.

| Planted bug | Found by |
| :--- | :--- |
| Bits shifted out by more than the frame are lost | TestFloat vectors |
| Normalisation goes below the subnormal exponent | TestFloat vectors |
| Subtraction ignores the bits shifted out | TestFloat vectors |
| Exact zero is +0 also when rounding down | TestFloat vectors |
| 2^32 converts to an integer without a flag | TestFloat vectors |
| Inf - inf is not invalid | Spike |
| Result taken one cycle early | TestFloat vectors |
| Flags replace the old ones | Spike |
| Rounding mode 5 is accepted | Spike |
| A new flag alone does not make FS dirty | Spike |
| FS = Off does not stop the FPU | Spike |
| CSRRC of fcsr toggles bits | Spike |
| FLW does not make FS dirty | Spike |
| FSW stores the integer register | Spike |
| A branch that is not taken can trap for its target | Spike |
| An illegal F instruction writes its f register | Spike |
| FLW and FSW work with FS = Off | Spike |
| `mepc` keeps bit 1 | Spike |
| A write to mhpmcounterh does not replace the count | Spike |
| The debugger reads x instead of f registers | `debug` |
| A debugger write to f0 is lost | `debug` |

## 11. Benchmarks on the board

Method: Digilent Arty A7-100T, program and data in block RAM, xPack GCC 14.2.0, `-march=rv32im_zicsr`. CoreMark uses the unmodified EEMBC sources
(MD5 sums checked) with the performance seeds; Dhrystone is built without inlining. Each run is timed by the cycle counter of the SoC and by
the PC that receives the report.

| | CoreMark | Dhrystone 2.1 |
| :--- | :---: | :---: |
| Score | **184.2 CoreMark**, 1.842 per MHz | **75.2 DMIPS**, 0.752 per MHz |
| Iterations | 5,000 | 500,000 |
| Cycles | 2,713,867,761 | 378,500,039 |
| Time from the cycle counter | 27.14 s | 3.79 s |
| Time measured by the PC | 27.15 s | 3.79 s |
| Result check | Checksums correct | Correct |

The scores are computed from the cycle counts and rounded.

Compiler options, CoreMark: `-O3 -funroll-all-loops -finline-limit=10000 --param max-inline-insns-auto=200 -mbranch-cost=1 -fno-code-hoisting
-fno-if-conversion2`. Dhrystone: `-O3 -fno-inline -mbranch-cost=1 -fno-code-hoisting -fno-if-conversion2`.

## 12. FPGA implementation

AMD Vivado 2023.2, `xc7a100tcsg324-1` (slowest speed grade), benchmark design with block RAM, after place and route.

| | |
| :--- | :--- |
| Clock | 100 MHz, timing met |
| Setup slack | +0.373 ns |
| Hold slack | +0.108 ns |

| Part | LUTs | of these memory | Registers | DSP | RAMB36 / RAMB18 |
| :--- | ---: | ---: | ---: | :---: | :---: |
| Benchmark design | 4,209 | 110 | 2,051 | 6 | 24 / 0 |
| CSR file, part of the scalar core | 1,201 | 0 | 731 | 0 | 0 / 0 |
| Integer multiply and divide, part of the scalar core | 260 | 0 | 166 | 4 | 0 / 0 |
| Floating-point side | 1,655 | 66 | 725 | 2 | 0 / 0 |
| Divide and square root; part of the floating-point side | 354 | 0 | 229 | 0 | 0 / 0 |
| Add, multiply, fused, convert; part of the floating-point side | 1,202 | 0 | 471 | 2 | 0 / 0 |

The core alone, scalar core and floating-point side, uses 4,146 LUTs, 1,910 registers and 6 DSP blocks; the scalar core in it uses 2,486 LUTs, 1,185 registers and 4 DSP
blocks. Timing exception: the asynchronous reset button.

## 13. Tool versions

| Round | Verilator | RISC-V GCC | Commit | Regression |
| :--- | :--- | :--- | :---: | :---: |
| Main round | 5.036 | 14.2.0 | `f4049b9` | 8 / 8 |
| Versions of the GitHub workflow (Ubuntu 24.04) | 5.020 | 13.2 | `5779406` | 8 / 8 |

## 14. Errors found and fixed

| Error | Found by | Fixed in |
| :--- | :--- | :---: |
| `FMUL.S` with a subnormal operand gave wrong products | Reference vectors | `6d2781a` |
| Subnormal results and flags of the FPU | TestFloat, architecture tests | `9691b01` |
| Trap rules, CSR fields, `mstatus.FS`, alignment of atomics: 133 of 201 architecture tests passed before the FPU and core corrections, 201 after | Architecture tests | `7a89ad6` |
| A jump to an address that is not a multiple of 4 did not trap | `riscv-tests` | `0cbe056` |
| `mcycle` and `minstret` could not be written; `mstatus.MPP` accepted other modes | `riscv-tests` | `0cbe056` |
| Stores to the program memory of the small SoC were dropped | `riscv-tests` | `0cbe056` |

## 15. Reproducing the results

```bash
./run_tests.sh                                                      # regression
TF=<dir> tests/fpu/run.sh full                                      # TestFloat, level 1
tests/act/run.sh <vtop> <elf dir> <results file>                    # architecture tests
tests/riscv-tests.sh <riscv-tests> <work dir>                       # upstream riscv-tests
tests/spike/run.sh <spike> <spike build> <work dir> 1000 1000 8000  # comparison with Spike
tests/spike/bugs.py <spike> <spike build> <work dir>                # planted bugs
```

Set-up of the reference models: [tests/README.md](tests/README.md). Board: [fpga/arty_bench/README.md](fpga/arty_bench/README.md).
