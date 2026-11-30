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

A compact **RV32IMF** floating-point core written in SystemVerilog. Built around a deterministic multi-cycle state machine with zero pipeline or hazard overhead, it integrates an **IEEE-754 single-precision FPU** for hardware-accelerated floating-point arithmetic in embedded control planes, edge DSP, robotics, and resource-constrained FPGA soft-cores.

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

- **Predictable, Zero-Hazard Execution:** Single instruction walks a short FSM (`FETCH` → `EXEC` → `{LOAD | MD | FDIV | LOAD2 | STORE2}` → `FETCH`) with zero pipeline hazards and no forwarding complexity
- **Hardware Single-Precision FPU:** `FADD.S`, `FSUB.S`, `FMUL.S`, the four fused multiply-adds, `FMIN/FMAX`, sign-injection, compares, `FCLASS.S`, and `FCVT` conversions retire from `EXEC` in a single cycle
- **Iterative Division & Square Root:** Dedicated multi-cycle `mist_fe_fdivsqrt` unit handles `FDIV.S` and `FSQRT.S` with full IEEE-754 rounding
- **Dynamic Rounding & FCSR:** Dynamic rounding mode (`frm`: RNE, RTZ, RDN, RUP, RMM) and sticky exception flags (`fflags`: NV, DZ, OF, UF, NX), with traps on illegal rounding modes
- **Dual Register Files:** Separate 32-entry integer and floating-point register files; `FLW` and `FSW` reuse the integer load/store address path
- **Hardware-Resolved Misalignment:** Unaligned integer and floating-point loads and stores are handled natively in hardware as two memory beats without raising exceptions
- **RISC-V External Debug over JTAG:** JTAG DTM and Debug Module (0.13 spec) supporting halt, register inspection (`x0`–`x31`, `f0`–`f31`, CSRs), system-bus memory read/write, resume, and single-step
- **Clean Synthesizable RTL:** Pure SystemVerilog with no proprietary IP, verified with Verilator and Vivado

---

## Resource Utilization

Synthesized and implemented using **AMD Vivado** targeting the **Arty A7-100T** (`xc7a100tcsg324-1`) evaluation board.

| Configuration | LUTs | BRAM | DSP |
| :--- | :---: | :---: | :---: |
| **MIST-FE Core** (OOC) | 8,020 | 0 | 14 |

---

## Benchmark Metrics

Measured on FPGA **Arty A7-100T**.

| Benchmark | FPGA (Arty A7-100T @ 50 MHz) |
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
| **Vivado** | 2023.2 *(optional)* | FPGA synthesis and implementation for Digilent Arty A7-100T (xc7a100tcsg324-1) |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

A single top-level **Makefile** covers the most common workflows. For fine-grained control every action is also available directly through `build.sh`.

### Makefile targets

```bash
make              # compile RTL + run self-checking smoke test
make cosim        # co-simulate against the golden ISA model
make fptest       # directed floating-point instruction suite
make roundtest    # directed dynamic-rounding & FCSR trap suite
make rvfi         # RISC-V Formal Interface trace validation
make debug        # JTAG DTM & Debug Module verification
make clean        # remove simulation and build artifacts
make help         # list all targets
```

### All `build.sh` actions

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

For in depth results and per-test details: **[tests.md](tests.md)**.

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
├── Makefile                    top-level build & test entry point
├── build.sh                    fine-grained simulation & test driver
├── tests.md                    comprehensive verification & test report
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
