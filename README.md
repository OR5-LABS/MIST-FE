<div align="center">

# MIST-FE

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMAF-orange" alt="ISA"/>
  <img src="https://img.shields.io/badge/Extensions-Zicsr-blue" alt="Extensions"/>
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License"/>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5" alt="LinkedIn Follow"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-brightgreen?logo=google-chrome" alt="Visit or5.org"/></a>
</p>

</div>

A compact **RV32IMAF** core with a single-precision FPU, for embedded control, edge DSP, robotics and resource-constrained FPGA soft-cores.

![diagram](diagram.svg)

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMAF_Zicsr_Zifencei` |
| **Microarchitecture** | Multi-cycle FSM, non-pipelined, deterministic |
| **Floating-Point Unit** | Single-precision (binary32) FPU + iterative FDIV/FSQRT |
| **Privilege Modes** | Machine (M) |
| **Register Files** | Integer GPR (`x0`–`x31`) and Floating-Point FPR (`f0`–`f31`), both 32×32-bit |
| **Timer & Interrupts** | RISC-V CLINT (`mtime`, `mtimecmp`, `msip`) |
| **Debug** | RISC-V External Debug via JTAG (debug spec 0.13, DTM + DM, IDCODE `0x4D49_5355`) |
| **Target FPGA** | Digilent Arty A7-100T |

---

## Features

- **IEEE 754 single precision** with subnormal operands and results, all five rounding modes (RNE, RTZ, RDN, RUP, RMM), sticky exception flags (NV, DZ, OF, UF, NX), and a trap on illegal rounding modes
- **`mstatus.FS`** tracks the floating-point state and switches the FPU off
- **Misaligned integer and floating-point loads and stores** complete in hardware as two memory accesses, without a trap
- **Debugger functions:** halt, resume, single-step, inspection of `x0`–`x31`, `f0`–`f31` and CSRs, memory read and write
- **Plain SystemVerilog** without proprietary IP

---

## Performance

Measured on a Digilent Arty A7-100T at 50 MHz, code and data in on-chip block RAM, GCC 14.2.0. CoreMark uses the unmodified EEMBC sources and runs for more than 10 seconds; Dhrystone is built without inlining.

| Benchmark | Score | at 50 MHz |
| :--- | :---: | :---: |
| CoreMark, `rv32im` | **1.842 CoreMark/MHz** | 92.1 CoreMark |
| Dhrystone 2.1 | **0.752 DMIPS/MHz** | 37.6 DMIPS |

The core reads memory in the same cycle as the address; the board design provides this with block RAMs that read on the falling clock edge. The scores apply to such a memory.

Board logs and the steps to reproduce the scores: [fpga/arty_bench/](fpga/arty_bench/).

---

## FPGA Implementation

Core only, placed and routed with AMD Vivado 2023.2 for the Artix-7 `xc7a100tcsg324-1` (slowest speed grade).

| | |
| :--- | :---: |
| Clock (timing met) | 50 MHz |
| LUTs | 5,120 |
| Registers | 1,369 |
| DSP blocks | 14 |
| Block RAM | 0 |

---

## Verification

| Method | Result |
| :--- | :--- |
| RISC-V architecture tests (`riscv-arch-test`, Sail reference) | **201 / 201** |
| Berkeley TestFloat vectors, all rounding modes | 123,746,352, 0 wrong |
| Upstream `riscv-tests` | 87 / 88; the other one tests memory protection |

Details: [tests.md](tests.md).

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.018 or later | RTL simulation (`verilator --binary --timing`) |
| **Python** | 3.10 or later | Test-program builders and co-simulation |
| **RISC-V GCC** | 13.0 or later (`riscv-none-elf-*` or `riscv64-unknown-elf-*`) | Compiling firmware and test programs |
| **Vivado** | 2023.2 *(optional)* | FPGA builds |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

```bash
./build.sh sim        # smoke test
./build.sh cosim      # co-simulate against golden Python RV32IM model
./build.sh fptest     # directed floating-point tests
./build.sh fpu        # FPU against stored Berkeley TestFloat vectors
./build.sh roundtest  # dynamic rounding & FCSR trap suite
./build.sh privtest   # mstatus.FS, CSR access rules, atomics alignment, traps
./build.sh rvfi       # RISC-V Formal Interface trace self-check
./build.sh debug      # JTAG DTM & Debug Module verification
./build.sh clean      # remove build artifacts
./run_tests.sh        # full regression battery checked against tests/expected.txt
```

`make` runs the smoke test; `make help` lists the shortcuts for the other scripts.

---

## Floating-Point Unit & Rounding Architecture

Clock cycles for each instruction, with fetch, measured in simulation:

| Group | Instructions | Cycles | Notes |
| :--- | :--- | :---: | :--- |
| **Arithmetic** | `FADD.S`, `FSUB.S`, `FMUL.S` | 4 | One datapath computes a·b + c; add and multiply are cases of it |
| **Fused Multiply-Add** | `FMADD.S`, `FMSUB.S`, `FNMADD.S`, `FNMSUB.S` | 4 | One rounding of the exact result |
| **Division / Sqrt** | `FDIV.S`, `FSQRT.S` | 32 | One result bit per cycle; up to 82 with subnormal operands or results, 4 for special values |
| **Compare / MinMax** | `FEQ.S`, `FLT.S`, `FLE.S`, `FMIN.S`, `FMAX.S` | 4 | Quiet and signaling NaN as in the F extension |
| **Conversions** | `FCVT.W.S`, `FCVT.WU.S`, `FCVT.S.W`, `FCVT.S.WU` | 4 | |
| **Sign-Injection, Classify** | `FSGNJ.S`, `FSGNJN.S`, `FSGNJX.S`, `FCLASS.S` | 4 | |
| **Moves** | `FMV.X.W`, `FMV.W.X` | 2 | |
| **Load / Store** | `FLW`, `FSW` | 3, 2 | One more when misaligned |

---

## Repository Layout

```
MIST-FE/
├── rtl/
│   ├── common/                 shared leaf cells (pkg, ALU, RegFile, MulDiv, CSR, ImmGen, Branch)
│   ├── mist_fe_core.sv         multi-cycle RV32IMAF datapath & control FSM
│   ├── mist_fe_fpu.sv          single-precision IEEE-754 FPU
│   ├── mist_fe_fdivsqrt.sv     iterative division & square-root engine
│   ├── mist_fe_fregfile.sv     32×32-bit floating-point register file (f0–f31)
│   ├── mist_fe_debug.sv        JTAG DTM + RISC-V Debug Module (0.13 spec)
│   └── mist_fe_soc.sv          minimal SoC wrapper (IMEM, DRAM, CLINT, tohost)
├── tb/                         testbenches
├── fpga/arty_bench/            benchmarks on the Arty A7-100T
├── tests/                      regression list (expected.txt), FPU vectors and bench, riscv-tests, arch-test set-up
├── programs/                   smoke test generator
├── sw/                         firmware, binary-to-hex utilities, linker script
└── tools/                      golden Python ISA model + co-simulation driver
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.
