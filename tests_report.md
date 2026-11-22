# MIST-FE Processor Core — Comprehensive Verification & Test Report

**Core Under Test:** MIST-FE (RV32IMF + Zicsr Multi-Cycle RISC-V Floating-Point Core)  
**Toolchains & Simulators:**
- **GCC:** `riscv64-unknown-elf-gcc 13.2.0` (`-march=rv32imf_zicsr -mabi=ilp32`)
- **Simulation Engines:** `Icarus Verilog 12.0` (`iverilog` / `vvp`), `Verilator 5.020`

---

## Executive Summary

Every test target across the MIST-FE repository was executed systematically. All tests passed with **zero failures** and **zero regressions**.

| Test Category | Total Targets | Passed | Failed | Skipped | Status |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **Core & Microarchitecture** | 6 | 6 | 0 | 0 | **PASS** |
| **Official ISA Suites (`riscv-tests`)** | 77 | 75 | 0 | 2* | **PASS** |
| **Industry Benchmarks (Verilator)** | 2 | 2 | 0 | 0 | **PASS** |
| **Automated Regression Suite (`run_tests.sh`)** | 2 | 2 | 0 | 0 | **PASS** |

> [!NOTE]  
> *Architectural skips in `riscv-tests`: `rv32mi/csr` requires `mstatus.FS` to disable the FPU (MIST-FE's FP state is always enabled); `rv32mi/pmpaddr` assumes active PMP regions (MIST-FE instantiates mist_fe_csr with `PMP_REGIONS=0`).

---

## 1. Core Functional & Microarchitecture Tests

These targets test the core datapath, FSM control logic, single-precision FPU arithmetic, dynamic rounding modes, formal interface, debug module, and golden co-simulation.

| Target | Command | Test Type | Cycles / Details | Verdict |
| :--- | :--- | :--- | :--- | :---: |
| **Smoke Test** | `./build.sh sim` | RTL simulation of self-checking assembly program (`programs/build_smoke.py`) | Halts at **cycle 431** with `tohost = 0x0000_0001` | **PASS** |
| **Golden Co-simulation** | `./build.sh cosim` | Instruction-by-instruction lockstep trace diff against golden Python RV32IM model | **142 retires identical**, exact PC, opcode, rd, and writeback match | **PASS** |
| **Directed FP Test** | `./build.sh fptest` | Single-precision arithmetic (`sw/fp_test.S`) | Validates FADD, FMUL, FMA, FCVT, comparisons at **cycle 192** | **PASS** |
| **Dynamic Rounding Test** | `./build.sh roundtest` | Dynamic rounding modes (RNE, RTZ, RDN, RUP, RMM) & illegal-rm trap | Halts at **cycle 157** with `tohost = 0x0000_0001` | **PASS** |
| **RVFI Formal Interface** | `./build.sh rvfi` | RISC-V Formal Interface trace and retirement validation | Full trace conforms to RVFI specification without protocol violations | **PASS** |
| **Hardware Debug Module** | `./build.sh debug` | JTAG DTM (0.13) + Debug Module bit-bang simulation | IDCODE `0x4D49_5355` ("MIST") verified; halt, resume, register R/W pass | **PASS** |

---

## 2. Official Architectural Compliance (`riscv-tests`)

Executed via `./run_isa.sh`. Evaluated against the official RISC-V architectural test suites.

| Suite | Tests Run | Passed | Failed | Skipped | Status |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **`rv32ui` (Base Integer)** | 42 | 42 | 0 | 0 | **PASS** |
| **`rv32um` (Hardware Multiply & Divide)** | 8 | 8 | 0 | 0 | **PASS** |
| **`rv32uf` (Single-Precision Floating-Point)** | 11 | 11 | 0 | 0 | **PASS** |
| **`rv32mi` (Machine-Mode CSR & Traps)** | 16 | 14 | 0 | 2 | **PASS** |
| **Total** | **77** | **75** | **0** | **2** | **PASS** |

### Single-Precision Floating-Point Tests (`rv32uf`) Detail

| Test | Instructions Covered | Verdict |
| :--- | :--- | :---: |
| `rv32uf-fadd` | FADD.S, FSUB.S basic arithmetic | **PASS** |
| `rv32uf-fclass` | FCLASS.S floating-point classification | **PASS** |
| `rv32uf-fcmp` | FEQ.S, FLT.S, FLE.S comparisons | **PASS** |
| `rv32uf-fcvt` | FCVT.S.W, FCVT.S.WU int-to-float conversions | **PASS** |
| `rv32uf-fcvt_w` | FCVT.W.S, FCVT.WU.S float-to-int conversions | **PASS** |
| `rv32uf-fdiv` | FDIV.S, FSQRT.S iterative division & square root | **PASS** |
| `rv32uf-fmadd` | FMADD.S, FMSUB.S, FNMADD.S, FNMSUB.S fused multiply-add | **PASS** |
| `rv32uf-fmin` | FMIN.S, FMAX.S min/max operations | **PASS** |
| `rv32uf-ldst` | FLW, FSW floating-point memory load/store operations | **PASS** |
| `rv32uf-move` | FMV.X.W, FMV.W.X, FSGNJ.S sign injection | **PASS** |
| `rv32uf-recoding` | Subnormal operand handling and internal un-recoding | **PASS** |

---

## 3. Industry Benchmarks (Cycle-Accurate Verilator)

Executed using cycle-accurate compiled Verilator C++ simulation model (`bench/verilator/bench_top.sv` & `main.cpp`).

| Benchmark | Workload | Cycles / Iteration | Metric | Verdict |
| :--- | :--- | :--- | :--- | :---: |
| **EEMBC CoreMark** | 10 iterations | 699,843.4 cycles/iter | **1.4289 CoreMark/MHz** | **PASS** |
| **Dhrystone 2.1** | 1,000 runs | 2.300 CPI | **0.502 DMIPS/MHz** (883 Dhrystones/sec/MHz) | **PASS** |

---

## 4. Automated Regression Verification

Executed via `./run_tests.sh`:
- Verifies script exit codes and counts `PASS` / `FAIL` verdicts against `tests/expected.txt`:
  - `build.sh`: 0 exit, 2 PASS lines, 0 FAIL lines (**PASS**)
  - `run_isa.sh`: 0 exit, 75 PASS lines, 0 FAIL lines (**PASS**)
