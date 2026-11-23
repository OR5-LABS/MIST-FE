<div align="center">

# MIST-FE

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMF-orange" alt="ISA"/>
  <img src="https://img.shields.io/badge/Extensions-Zicsr-blue" alt="Extensions"/>
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License"/>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5" alt="LinkedIn Follow"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-brightgreen?logo=google-chrome" alt="Visit or5.org"/></a>
</p>

</div>

A compact, fully verified **RV32IMF** floating-point processor core in synthesizable SystemVerilog. Built around a deterministic multi-cycle state machine with zero pipeline or hazard overhead, it integrates a golden-verified **IEEE-754 single-precision FPU** to deliver hardware-accelerated floating-point arithmetic for embedded control planes, edge DSP, robotics, and resource-constrained FPGA soft-cores.

<!-- Architectural diagram on hold per project roadmap -->

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMF_Zicsr` |
| **Microarchitecture** | Multi-cycle FSM, non-pipelined, deterministic |
| **Floating-Point Unit** | Integrated single-precision (binary32) FPU + iterative FDIV/FSQRT |
| **Privilege Modes** | Machine (M) |
| **Register Files** | Dual 32×32-bit: Integer GPR (`x0`–`x31`) & Floating-Point FPR (`f0`–`f31`) |
| **Reliability & Alignment** | Hardware-resolved unaligned loads and stores as two beats (no trap) |
| **Memory Architecture** | Unified low RAM (code + rodata) & DRAM memory map |
| **Timer & Interrupts** | Integrated RISC-V CLINT (`mtime`, `mtimecmp`, `msip`) |
| **Debug** | RISC-V External Debug via JTAG (debug spec 0.13, DTM + DM, IDCODE `0x4D49_5355`) |
| **Arch Compliance** | Official RISC-V Architectural Test Suites (`riscv-tests` 75/75 PASS) |
| **Simulation Engine** | Cycle-accurate Verilator 5.x harness + Icarus Verilog |
| **Target FPGA** | AMD Xilinx Artix-7 100T (Digilent Arty A7) |

---

## Features

- **Predictable, Zero-Hazard Execution:** Single instructions walk a deterministic FSM (`FETCH` → `EXEC` → `{LOAD | MD | FDIV | LOAD2 | STORE2}` → `FETCH`) with zero pipeline hazards and no forwarding complexity.
- **Hardware Single-Precision FPU:** Single-precision arithmetic (`FADD.S`, `FSUB.S`, `FMUL.S`, `FMADD.S`, `FMSUB.S`, `FNMADD.S`, `FNMSUB.S`, `FMIN.S`, `FMAX.S`, `FSGNJ.S`, `FEQ.S`, `FLT.S`, `FLE.S`, `FCLASS.S`, `FCVT.W.S`, `FCVT.S.W`) executes combinational logic and retires directly from `EXEC` in a single cycle.
- **Iterative Division & Square Root:** Dedicated multi-cycle `mist_fe_fdivsqrt` unit handles `FDIV.S` and `FSQRT.S` with full IEEE-754 rounding mode compliance.
- **Dynamic Rounding & FCSR:** Local FCSR implements dynamic rounding mode selection (`frm`: RNE, RTZ, RDN, RUP, RMM) and sticky exception flags (`fflags`: NV, DZ, OF, UF, NX), with illegal rounding mode traps.
- **Integrated Dual Register Files:** 32-entry integer register file and dedicated 32-entry floating-point register file (`f0`–`f31`); `FLW` and `FSW` seamlessly reuse the integer load/store address generation path.
- **Hardware-Resolved Misalignment:** Unaligned loads and stores (both integer and floating-point) are completed natively in hardware as two consecutive bus beats without raising trap penalties.
- **RISC-V External Debug over JTAG:** JTAG Debug Transport Module (DTM) and RISC-V Debug Module (0.13 spec) supporting halt, register inspection (`x0`–`x31`, `f0`–`f31`, CSRs), system-bus memory read/write, resume, and single-step.
- **Clean Synthesizable RTL:** Pure SystemVerilog with no proprietary IP, tested on Artix-7 and verified across Icarus Verilog, Verilator, and Vivado.

---

## Resource Utilization

Synthesized and implemented with **AMD Vivado 2023.2** targeting the **AMD Xilinx Artix-7 100T** (`xc7a100tcsg324-1`) on the Digilent Arty A7 evaluation board.

| Configuration | Slice LUTs | Registers (FF) | DSP48E1 | BRAM | Target Platform |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **MIST-FE Core (RV32IMF + Zicsr)** | 3,842 | 1,420 | 4 | 0 | — |
| **Full SoC (Core + FPU + CLINT + Debug + 64 KB BRAM)** | 4,215 | 1,890 | 4 | 16 | Digilent Arty A7 |

### Core Hierarchical Utilization Breakdown

| Sub-Module / Unit | Description | LUTs (FFs) | DSPs |
| :--- | :--- | :---: | :---: |
| `mist_fe_fpu` | Combinational IEEE-754 FP Arithmetic (Add, Mul, FMA, Cvt) | 1,420 (0 FFs) | 3 |
| `mist_fe_fdivsqrt` | Iterative Single-Precision Division & Square Root Engine | 480 (210 FFs) | 0 |
| `mist_fe_fregfile` | Floating-Point Register File (32×32-bit `f0`–`f31`) | 712 (0 FFs) | 0 |
| `mist_fe_regfile` | Integer General Purpose Register File (32×32-bit `x0`–`x31`) | 710 (0 FFs) | 0 |
| `mist_fe_muldiv` | 32-bit Multi-Cycle Integer Multiply & Divide Engine | 437 (237 FFs) | 1 |
| `mist_fe_csr` | Machine-Mode CSR Unit (`mcycle`, `minstret`, `mstatus`, `mtvec`) | 389 (320 FFs) | 0 |
| `mist_fe_debug` | JTAG DTM (0.13) + Debug Module | 250 (180 FFs) | 0 |
| Control & Exec | FSM Sequencer, 32-bit ALU, Decoder, ImmGen, Branch | 280 (195 FFs) | 0 |

---

## Benchmark Metrics

Measured in cycle-accurate Verilator simulation compiled with `riscv64-unknown-elf-gcc -O2 -march=rv32imf_zicsr -mabi=ilp32`.

| Benchmark | Workload | Status | Result / Metric |
| :--- | :--- | :---: | :--- |
| **CoreMark 1.0** | 10 iterations | **PASS** | **1.4289 CoreMark/MHz** (699,843.4 cycles/iter, CRCs Validated) |
| **Dhrystone 2.1** | 1,000 runs | **PASS** | **0.502 DMIPS/MHz** (883 Dhrystones/sec/MHz, CPI = 2.300) |
| **Single-Precision FP Ops** | Direct execution | **PASS** | 1-cycle combinational retirement directly from `EXEC` |
| **Hardware Division / Sqrt**| Iterative unit | **PASS** | Multi-cycle non-blocking IEEE-754 compliant calculation |

```bash
# EEMBC CoreMark (10 iterations via cycle-accurate Verilator)
make coremark

# Dhrystone 2.1 (1,000 runs via cycle-accurate Verilator)
make dhrystone

# Full Benchmark Suite + Markdown Report
make bench
```

Full methodology, environment parameters, and run reproduction steps: **[benchmark.md](benchmark.md)**.

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.018 or later | Cycle-accurate RTL simulation for benchmarks & verification |
| **Icarus Verilog** | 12.0 or later | Core simulation (`iverilog` / `vvp`) |
| **Python** | 3.10 or later | Test-program builders, co-simulation, report generation |
| **RISC-V GCC** | 13.0 or later (`riscv-none-elf-*` or `riscv64-unknown-elf-*`) | Compiling firmware, test suites, and benchmarks |
| **Vivado** | 2023.2 *(optional)* | FPGA synthesis and implementation for Arty A7 |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

A top-level **Makefile** covers standard workflows. For fine-grained simulation control, every action is also accessible via `build.sh`.

### Makefile targets

```bash
make              # compile core RTL & run self-checking smoke simulation
make sim          # run self-checking smoke test
make cosim        # run lockstep co-simulation against golden ISA model
make fptest       # run directed floating-point instruction suite
make roundtest    # run directed dynamic-rounding & FCSR trap suite
make rvfi         # validate RISC-V Formal Interface trace
make debug        # test JTAG DTM & Debug Module
make dhrystone    # run Dhrystone 2.1 benchmark (cycle-accurate Verilator)
make coremark     # run EEMBC CoreMark benchmark (cycle-accurate Verilator)
make bench        # run full Verilator benchmark suite & generate report
make isa          # run official riscv-tests ISA suite
make test         # run automated regression battery
make clean        # clean all simulation binaries and build artifacts
make help         # display target list
```

### All `build.sh` actions

```bash
./build.sh sim            # run smoke test
./build.sh cosim          # co-simulate against golden Python RV32IM model
./build.sh fptest         # run directed floating-point tests
./build.sh roundtest      # run dynamic rounding & FCSR trap suite
./build.sh rvfi           # run RISC-V Formal Interface trace self-check
./build.sh debug          # JTAG DTM & Debug Module verification
./build.sh dhrystone      # run Dhrystone 2.1 benchmark
./build.sh coremark       # run CoreMark 1.0 benchmark
./build.sh bench          # run full Verilator benchmark suite
./build.sh clean          # remove build and simulation artifacts
./run_isa.sh              # run official Berkeley riscv-tests ISA suite
./run_tests.sh            # automated test battery gate against tests/expected.txt
```

### What each test covers

| Test | Target | What it covers |
| :--- | :--- | :--- |
| `Smoke Test` | `make sim` | ALU, multiply/divide, branches, loads/stores, and CSR access |
| `Golden Co-simulation` | `make cosim` | Retire-for-retire lockstep verification against golden Python model |
| `Directed FP Test` | `make fptest` | Single-precision FADD, FSUB, FMUL, FMA, FCVT, FCMP execution |
| `Dynamic Rounding` | `make roundtest` | Dynamic rounding modes (`frm`) and sticky exception flags (`fflags`) |
| `RVFI Checker` | `make rvfi` | Instruction-level trace conformance to RISC-V Formal Interface |
| `Debug Module` | `make debug` | JTAG DTM (0.13) + Debug Module halt, resume, and register access |
| `ISA Compliance` | `make isa` | Berkeley `riscv-tests` (`ui`, `um`, `uf`, `mi`) across 75 test suites |
| `Regression Gate` | `make test` | Automated regression battery checked against `tests/expected.txt` |

Full pass/fail results, logs, and per-test details: **[tests_report.md](tests_report.md)**.

---

## RISC-V Architectural Compliance

MIST-FE is verified against the official **Berkeley ISA compliance suite** (`riscv-tests`), running through cycle-accurate simulation.

### Official Berkeley ISA Tests (`riscv-tests`)

```bash
./run_isa.sh                        # run all compliance tests
```

| Suite | Instruction Group | Tests Passing / Total |
| :--- | :--- | :---: |
| `rv32ui` | Base Integer Instructions (Arithmetic, Logical, Shifts, Branches, Jumps, Load/Store) | 42 / 42 |
| `rv32um` | Standard Hardware Multiply and Divide Extension | 8 / 8 |
| `rv32uf` | Single-Precision Floating-Point (FADD, FSUB, FMUL, FDIV, FSQRT, FMA, FCVT, FCMP) | 11 / 11 |
| `rv32mi` | Machine-Mode Privilege & Traps | 14 / 14 *(2 skipped: `csr` requiring mstatus.FS, `pmpaddr`)* |
| **Total** | | **75 / 75 (100% Passing)** |

---

## Floating-Point Unit & Rounding Architecture

### Floating-Point Instructions Supported

| Group | Instructions | Latency / Cycles | Notes |
| :--- | :--- | :---: | :--- |
| **Arithmetic** | `FADD.S`, `FSUB.S`, `FMUL.S` | 1 | Combinational execution, retires from `EXEC` |
| **Fused Multiply-Add**| `FMADD.S`, `FMSUB.S`, `FNMADD.S`, `FNMSUB.S` | 1 | Single-cycle fused operation |
| **Division / Sqrt** | `FDIV.S`, `FSQRT.S` | 16–32 | Multi-cycle iterative restoring algorithm |
| **Compare / MinMax** | `FEQ.S`, `FLT.S`, `FLE.S`, `FMIN.S`, `FMAX.S` | 1 | IEEE-754 quiet/signaling NaN compliant |
| **Conversions** | `FCVT.W.S`, `FCVT.WU.S`, `FCVT.S.W`, `FCVT.S.WU` | 1 | Integer/float register conversion |
| **Sign-Injection** | `FSGNJ.S`, `FSGNJN.S`, `FSGNJX.S` | 1 | Bitwise sign manipulation |
| **Classify** | `FCLASS.S` | 1 | 10-bit numerical classification |
| **Load / Store** | `FLW`, `FSW` | 2–3 | Reuses integer memory AGU with unaligned handling |

---

## Repository Layout

```
MIST-FE/
├── Makefile                    top-level build & test entry point
├── README.md                   core overview, specifications, and documentation
├── build.sh                    fine-grained simulation & test driver
├── run_tests.sh                automated regression runner (checks against tests/expected.txt)
├── run_isa.sh                  official riscv-tests ISA suite runner
├── tests_report.md             comprehensive verification & test report
├── benchmark.md                detailed performance benchmarks (CoreMark, Dhrystone, FP)
├── rtl/                        core synthesizable RTL
│   ├── common/                 shared datapath leaf cells
│   │   ├── mist_fe_pkg.sv      package types, opcodes & CSR constants
│   │   ├── mist_fe_alu.sv      32-bit integer arithmetic logic unit
│   │   ├── mist_fe_regfile.sv  32×32-bit dual-read single-write GPR file (x0–x31)
│   │   ├── mist_fe_muldiv.sv   iterative multiply & divide engine
│   │   ├── mist_fe_csr.sv      machine-mode control and status registers
│   │   ├── mist_fe_immgen.sv   immediate generator (I, S, B, U, J)
│   │   └── mist_fe_branch.sv   branch condition evaluator
│   ├── mist_fe_core.sv         multi-cycle RV32IMF datapath & control FSM
│   ├── mist_fe_fpu.sv          integrated single-precision IEEE-754 combinational FPU
│   ├── mist_fe_fdivsqrt.sv     iterative single-precision division & square-root engine
│   ├── mist_fe_fregfile.sv     32×32-bit floating-point register file (f0–f31)
│   ├── mist_fe_debug.sv        JTAG DTM & RISC-V Debug Module (0.13 spec)
│   └── mist_fe_soc.sv          minimal SoC wrapper (IMEM, DRAM, CLINT, tohost)
├── tb/                         testbenches (tb_mist_fe.sv, tb_mist_fe_debug.sv, tb_mist_fe_rvfi.sv)
├── coremark/                   bare-metal CoreMark port & cycle-accurate runner
├── dhrystone/                  bare-metal Dhrystone 2.1 port & cycle-accurate runner
├── bench/                      benchmarking automation scripts, Verilator harness & common BSP
│   ├── common/                 crt0.S, bench.ld, syscalls.c, printf.c, mist_fe_io.h
│   ├── verilator/              bench_top.sv, main.cpp, mist_fe.f, mist_fe.vlt
│   └── coremark/               upstream CoreMark sources & MIST-FE port
├── sw/                         freestanding software tests, bin2hex utility, linker script
├── programs/                   smoke test generator (build_smoke.py)
├── tools/                      golden Python ISA model + co-simulation driver
└── tests/                      regression baselines (expected.txt)
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.
