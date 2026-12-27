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

Core alone, out of context, placed and routed with Vivado 2023.2 for `xc7a100tcsg324-1` at a 20 ns clock:

| LUTs | Registers | DSP | BRAM | Worst slack |
| :---: | :---: | :---: | :---: | :---: |
| 5,753 | 1,443 | 14 | 0 | +0.525 ns (50 MHz met) |

---

## Benchmarks

Measured on the Digilent Arty A7-100T at 50 MHz:

| Benchmark | Parameters | Score |
| :--- | :---: | :---: |
| CoreMark 1.0 | 10 iterations | 1.4289 CoreMark/MHz |
| Dhrystone 2.1 | 1,000 runs | 0.502 DMIPS/MHz |
