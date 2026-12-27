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

A compact **RV32IMF** core with a single-precision FPU, for embedded control, edge DSP, robotics and resource-constrained FPGA soft-cores.

![diagram](diagram.svg)

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMF_Zicsr` |
| **Microarchitecture** | Multi-cycle FSM, non-pipelined, deterministic |
| **Floating-Point Unit** | Single-precision (binary32) FPU + iterative FDIV/FSQRT |
| **Privilege Modes** | Machine (M) |
| **Register Files** | Integer GPR (`x0`–`x31`) and Floating-Point FPR (`f0`–`f31`), both 32×32-bit |
| **Timer & Interrupts** | RISC-V CLINT (`mtime`, `mtimecmp`, `msip`) |
| **Debug** | RISC-V External Debug via JTAG (debug spec 0.13, DTM + DM, IDCODE `0x4D49_5355`) |
| **Target FPGA** | Digilent Arty A7-100T |

---

## Features

- **Rounding and flags:** all five rounding modes (RNE, RTZ, RDN, RUP, RMM), sticky exception flags (NV, DZ, OF, UF, NX), and a trap on illegal rounding modes
- **Misaligned integer and floating-point loads and stores** complete in hardware as two memory accesses, without a trap
- **Debugger functions:** halt, resume, single-step, inspection of `x0`–`x31`, `f0`–`f31` and CSRs, memory read and write
- **Plain SystemVerilog** without proprietary IP

---

## Resource Utilization

Synthesized and implemented using **AMD Vivado** for the `xc7a100tcsg324-1`.

| Configuration | LUTs | BRAM | DSP |
| :--- | :---: | :---: | :---: |
| **MIST-FE Core** (OOC) | 8,020 | 0 | 14 |

---

## Benchmark Metrics

Measured on FPGA **Arty A7-100T**.

| Benchmark | At 50 MHz |
| :--- | :--- |
| **CoreMark 1.0** (10 iter) | **1.4289 CoreMark/MHz** |
| **Dhrystone 2.1** (1,000 runs) | **0.502 DMIPS/MHz** |

Detailed results: **[tests.md](tests.md)**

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
./build.sh roundtest  # dynamic rounding & FCSR trap suite
./build.sh rvfi       # RISC-V Formal Interface trace self-check
./build.sh debug      # JTAG DTM & Debug Module verification
./build.sh clean      # remove build artifacts
./run_tests.sh        # full regression battery checked against tests/expected.txt
```

`make` runs the smoke test; `make help` lists the shortcuts for the other scripts.

---

## Floating-Point Unit & Rounding Architecture

| Group | Instructions | Latency / Cycles | Notes |
| :--- | :--- | :---: | :--- |
| **Arithmetic** | `FADD.S`, `FSUB.S`, `FMUL.S` | 1 | Combinational execution, retires from `EXEC` |
| **Fused Multiply-Add** | `FMADD.S`, `FMSUB.S`, `FNMADD.S`, `FNMSUB.S` | 1 | Single-cycle fused operation |
| **Division / Sqrt** | `FDIV.S`, `FSQRT.S` | ~51 / ~27 | Multi-cycle iterative digit recurrence, one result digit per cycle |
| **Compare / MinMax** | `FEQ.S`, `FLT.S`, `FLE.S`, `FMIN.S`, `FMAX.S` | 1 | IEEE-754 quiet/signaling NaN compliant |
| **Conversions** | `FCVT.W.S`, `FCVT.WU.S`, `FCVT.S.W`, `FCVT.S.WU` | 1 | Integer/float register conversion |
| **Sign-Injection** | `FSGNJ.S`, `FSGNJN.S`, `FSGNJX.S` | 1 | Bitwise sign manipulation |
| **Classify** | `FCLASS.S` | 1 | 10-bit numerical classification |
| **Load / Store** | `FLW`, `FSW` | 2–3 | Reuses integer memory AGU with unaligned handling |

---

## Repository Layout

```
MIST-FE/
├── rtl/
│   ├── common/                 shared leaf cells (pkg, ALU, RegFile, MulDiv, CSR, ImmGen, Branch)
│   ├── mist_fe_core.sv         multi-cycle RV32IMF datapath & control FSM
│   ├── mist_fe_fpu.sv          single-precision IEEE-754 FPU
│   ├── mist_fe_fdivsqrt.sv     iterative division & square-root engine
│   ├── mist_fe_fregfile.sv     32×32-bit floating-point register file (f0–f31)
│   ├── mist_fe_debug.sv        JTAG DTM + RISC-V Debug Module (0.13 spec)
│   └── mist_fe_soc.sv          minimal SoC wrapper (IMEM, DRAM, CLINT, tohost)
├── tb/                         testbenches
├── tests/                      regression test baseline (expected.txt)
├── programs/                   smoke test generator
├── sw/                         firmware, binary-to-hex utilities, linker script
└── tools/                      golden Python ISA model + co-simulation driver
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.
