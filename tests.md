# Tests of MIST-FE

RV32IMAF_Zicsr_Zifencei, machine mode. All results are for the RTL of commit `f4049b9`. Simulator: Verilator 5.036.

| Suite | Result | How to run |
| :--- | :--- | :--- |
| Berkeley TestFloat, level 1, all rounding modes | 123,746,352 vectors, 0 wrong | `TF=<dir> tests/fpu/run.sh full` |
| Stored sample of the TestFloat vectors | 40,191 vectors, 0 wrong | `./build.sh fpu` |
| Random programs with FP instructions and interrupts compared with Spike | 16,000,000 instructions, 0 differences | `tests/spike/run.sh` |
| Planted bugs | 21 of 21 found | `tests/spike/bugs.py` |
| riscv-arch-test `ff048d2`, reference Sail 0.17.1 | 201 of 201 passed | `tests/act` |
| riscv-tests (rv32ui, um, ua, uf, mi) | 87 of 88 passed | `tests/riscv-tests.sh` |
| Repository regression | 8 of 8 passed | `./run_tests.sh` |

`./run_tests.sh` runs the eight `build.sh` suites and compares exit codes and verdicts with `tests/expected.txt`. The GitHub workflow runs the same list. Set-up of the reference models: [tests/README.md](tests/README.md).

---

## Floating-point units

The two units are driven through their own ports. The operands change to random values as soon as the unit has taken them, and the result is read in the cycle in which the core reads it. Every vector compares the result and all five flags; the vectors use the RISC-V rules (canonical NaN, tininess after rounding).

| Operations | Rounding modes | Vectors | Wrong |
| :--- | :---: | ---: | ---: |
| `FMADD.S`, `FMSUB.S`, `FNMSUB.S`, `FNMADD.S` | 5 | 122,664,960 | 0 |
| `FADD.S`, `FSUB.S`, `FMUL.S`, `FDIV.S` | 5 | 929,280 | 0 |
| `FSQRT.S` | 5 | 3,000 | 0 |
| `FCVT.W.S`, `FCVT.WU.S`, `FCVT.S.W`, `FCVT.S.WU` | 5 | 9,720 | 0 |
| `FEQ.S`, `FLT.S`, `FLE.S` | – | 139,392 | 0 |
| `FMIN.S`, `FMAX.S`, `FCLASS.S`, `FSGNJ.S`, `FSGNJN.S`, `FSGNJX.S` (against a model in the bench) | – | 600,000 | 0 |

Control: with one result bit flipped in every 1000th operation (`FAULT=1`), the bench reports 46 errors in 46,464 vectors. List of all runs: `tests/results/testfloat_f4049b9.txt`.

---

## Comparison with Spike

Random programs run at the same time on the RTL and on Spike, the RISC-V reference simulator, configured as RV32IMAF. After every instruction the bench compares the address, the integer result, all 32 f registers, `fcsr`, the memory writes and the trap state. `mhpmcounter3` to `6` are compared with a small model, because they read as zero in Spike.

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

Differences that the specification allows are counted by name, not ignored: failing SC after another store of the hart, misaligned atomics (misaligned exception instead of access fault), `mtval` = 0 after EBREAK, `mtvec` with direct mode only, `marchid`, cycle counters, interrupt lines in `mip`, and `mstatus.FS`, which Spike sets to Dirty when an instruction raises a flag that is set already.

Bugs planted one at a time in copies of the RTL. The checks run in the order stored TestFloat vectors, Spike, `privtest`, `debug`; the table shows the first one that found the bug:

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
| Mepc keeps bit 1 | Spike |
| A write to mhpmcounterh does not replace the count | Spike |
| The debugger reads x instead of f registers | `debug` |
| A debugger write to f0 is lost | `debug` |

The first version of the random programs missed the bug in `mhpmcounterh`, because they never selected an event for the counters. They do now. The unchanged RTL passes the same checks.

---

## riscv-arch-test

| Group | Passed | Group | Passed |
| :--- | :---: | :--- | :---: |
| I | 39 / 39 | Zicsr | 6 / 6 |
| M | 8 / 8 | Zicntr | 2 / 2 |
| Zmmul | 4 / 4 | Zifencei | 1 / 1 |
| Zaamo | 9 / 9 | Machine mode (Sm) | 30 / 30 |
| Zalrsc | 2 / 2 | Exceptions | 7 / 7 |
| F | 80 / 80 | Interrupts | 12 / 12 |
| | | FP CSRs (ZicsrF) | 1 / 1 |

The architectural choices given to the reference model are in `tests/act/mkconfig.py`. The core has no `time` CSR; the tests read the time through a trap handler. Log: `tests/results/certification_f4049b9.txt`.

---

## riscv-tests

| Group | Passed |
| :--- | :---: |
| All tests of rv32ui, rv32um, rv32ua, rv32uf | all |
| rv32mi | all but `pmpaddr` |

`rv32mi/pmpaddr` reads back `pmpaddr0` to find the PMP granularity. MIST-FE has no PMP, and its PMP CSRs raise an illegal-instruction exception.

---

## Directed tests

| Suite | What it checks |
| :--- | :--- |
| `build.sh sim` | Self-checking program: ALU, branches, memory, traps |
| `build.sh cosim` | The same program, each of its 142 retired instructions against the Python ISA model |
| `build.sh fptest` | FP instructions in the core with result and flags: arithmetic, fused, division, square root, subnormal results, compare, convert, classify, `FLW`/`FSW`, `misa` |
| `build.sh roundtest` | Static and dynamic rounding modes, trap on a reserved mode |
| `build.sh privtest` | `mstatus.FS`, CSR existence and access rights, CSR fields, misaligned atomics, reserved encodings, `minstret` and the programmable counters, traps of misaligned jumps, misaligned `FLW` and `FSW`, interrupt priority |
| `build.sh rvfi` | RVFI trace: order numbers, PC chain, writes to `x0` |
| `build.sh debug` | JTAG and debug module: halt, step, resume, x and f registers, `fcsr`, memory |

---

## Instruction timing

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

---

## FPGA implementation

Vivado 2023.2, `xc7a100tcsg324-1`, benchmark design with real block RAM, after place and route:

| | |
| :--- | :--- |
| Clock | 100 MHz |
| Worst slack | setup +0.373 ns, hold +0.108 ns (timing met) |
| Core | 4,146 LUTs, 1,910 registers, 6 DSP blocks, no block RAM |
| Timing exceptions | The asynchronous reset button |

---

## Benchmarks

Digilent Arty A7-100T, 100 MHz, code and data in block RAM, xPack GCC 14.2.0, `-march=rv32im_zicsr`. Each run is timed by the cycle counter of the SoC and by the PC that receives the report. Both programs use integer instructions only.

| | CoreMark | Dhrystone 2.1 |
| :--- | :---: | :---: |
| Score | **184.2 CoreMark**, 1.842 per MHz | **75.1 DMIPS**, 0.751 per MHz |
| Iterations | 5,000 | 500,000 |
| Cycles | 2,713,867,761 | 378,500,039 |
| Time from the cycle counter | 27.14 s | 3.79 s |
| Time measured by the PC | 27.15 s | 3.81 s |
| Result check | Checksums correct | Correct |

Logs: [fpga/arty_bench/results/](fpga/arty_bench/results/).

**Compiler options.** CoreMark: `-O3 -funroll-all-loops -finline-limit=10000 --param max-inline-insns-auto=200 -mbranch-cost=1 -fno-code-hoisting -fno-if-conversion2`. Dhrystone: `-O3 -fno-inline -mbranch-cost=1 -fno-code-hoisting -fno-if-conversion2`.
