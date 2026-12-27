# Tests of MIST-FE

RV32IMAF_Zicsr_Zifencei, machine mode. All results are for the RTL of commit `4775214`.

| Suite | Result | How to run |
| :--- | :--- | :--- |
| Berkeley TestFloat, level 1, all rounding modes | 123,746,352 vectors, 0 wrong | `TF=<dir> tests/fpu/run.sh full` |
| Stored sample of the TestFloat vectors | 40,191 vectors, 0 wrong | `./build.sh fpu` |
| riscv-arch-test `ff048d2`, reference Sail 0.17.1 | 201 of 201 passed | `tests/act` |
| riscv-tests (rv32ui, um, ua, uf, mi) | 87 of 88 passed | `tests/riscv-tests.sh` |
| Smoke test, co-simulation, directed tests, RVFI, debug | 7 of 7 passed | `./run_tests.sh` |

`./run_tests.sh` runs the eight `build.sh` suites and compares exit codes and verdicts with `tests/expected.txt`. The GitHub workflow runs the same list.

---

## Floating-point units

The two units are driven through their own ports. Every vector compares the result and all five flags; the vectors use the RISC-V rules (canonical NaN, tininess after rounding).

| Operations | Rounding modes | Vectors | Wrong |
| :--- | :---: | ---: | ---: |
| `FMADD.S`, `FMSUB.S`, `FNMSUB.S`, `FNMADD.S` | 5 | 122,664,960 | 0 |
| `FADD.S`, `FSUB.S`, `FMUL.S`, `FDIV.S` | 5 | 929,280 | 0 |
| `FSQRT.S` | 5 | 3,000 | 0 |
| `FCVT.W.S`, `FCVT.WU.S`, `FCVT.S.W`, `FCVT.S.WU` | 5 | 9,720 | 0 |
| `FEQ.S`, `FLT.S`, `FLE.S` | – | 139,392 | 0 |
| `FMIN.S`, `FMAX.S`, `FCLASS.S`, `FSGNJ.S`, `FSGNJN.S`, `FSGNJX.S` (against a model in the bench) | – | 600,000 | 0 |

Control: with one result bit flipped in every 1000th operation (`FAULT=1`), the bench reports 46 errors in 46,464 vectors.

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

The architectural choices given to the reference model are in `tests/act/mkconfig.py`. The core has no `time` CSR; the tests read the time through a trap handler. Log: `tests/results/certification_4775214.txt`.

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
| `build.sh privtest` | `mstatus.FS`, CSR existence and access rights, CSR fields, misaligned atomics, reserved encodings, `minstret`, interrupt priority |
| `build.sh rvfi` | RVFI trace: order numbers, PC chain, writes to `x0` |
| `build.sh debug` | JTAG and debug module: halt, step, resume, registers, memory |

---

## Instruction timing

Clock cycles with fetch, measured in simulation over 16 instructions each, memory without wait states:

| Instruction | Cycles | Instruction | Cycles |
| :--- | :---: | :--- | :---: |
| ALU, branch, jump, CSR | 2 | `FADD`, `FMUL`, `FMADD`, compare, convert | 4 |
| Load / misaligned | 3 / 4 | `FDIV.S`, `FSQRT.S` | 32 |
| Store / misaligned | 2 / 3 | FP division by zero | 4 |
| Multiply | 4 | `FMV.W.X` | 2 |
| Divide, remainder | 36 | `FLW` / `FSW` | 3 / 2 |
| AMO | 4 | | |

`FDIV.S` and `FSQRT.S` take longer with subnormal operands or results.

---

## FPGA implementation

Vivado 2023.2, `xc7a100tcsg324-1`, after place and route. Core only:

| Build | LUTs | Registers | DSP | BRAM | Worst slack |
| :--- | :---: | :---: | :---: | :---: | :---: |
| Benchmark design on the board, 50 MHz | 5,120 | 1,369 | 14 | 0 | setup +0.352 ns, hold +0.122 ns (timing met) |
| Core alone, out of context, 50 MHz | 5,753 | 1,443 | 14 | 0 | setup +0.525 ns (timing met) |

---

## Benchmarks

Digilent Arty A7-100T at 50 MHz, code and data in on-chip block RAM, xPack GCC 14.2.0, `-march=rv32im_zicsr`. CoreMark uses the unmodified EEMBC sources. Dhrystone 2.1 is built without inlining.

| Benchmark | Run | Cycles | Time from cycles | Time measured by the PC | Score |
| :--- | :--- | ---: | ---: | ---: | :--- |
| CoreMark 1.0 | 2,500 iterations, CRCs correct | 1,356,933,907 | 27.14 s | 27.15 s | **1.842 CoreMark/MHz** (92.1 CoreMark) |
| Dhrystone 2.1 | 500,000 runs | 378,000,039 | 7.56 s | 7.57 s | **0.752 DMIPS/MHz** (37.6 DMIPS) |

The time measured by the PC is the interval between the UART lines printed at the start and at the end of the run.

**Memory timing.** The core expects instruction and data words in the same cycle as the address. The board design meets this with block RAMs that read on the falling clock edge. The address of a load is computed one cycle before the read and held, so its path to the memory has one and a half cycles; the timing constraints say so, and a check in the simulation of the design stops if it does not hold.

**Compiler options.** CoreMark: `-O3 -funroll-all-loops -finline-limit=10000 --param max-inline-insns-auto=200 -mbranch-cost=1 -fno-code-hoisting -fno-if-conversion2`. Dhrystone: `-O3 -fno-inline -mbranch-cost=1 -fno-code-hoisting -fno-if-conversion2`.

Earlier versions of this report gave 1.4289 CoreMark/MHz and 0.502 DMIPS/MHz, from 10 iterations and 1,000 runs. Built at `-O2`, and for Dhrystone with byte-by-byte string functions, the present RTL gives 1.420 CoreMark/MHz and 0.530 DMIPS/MHz (simulation, GCC 14.2.0), close to the earlier scores: the increase comes from the compiler options and the library, not from the core.

Logs: [fpga/arty_bench/results/](fpga/arty_bench/results/).
