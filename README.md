<div align="center">

# MIST-FE

**A multi-cycle RV32IMAF core with a single-precision FPU, for embedded control, robotics and signal processing on FPGAs**

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMAF-orange" alt="ISA"/>
  <img src="https://img.shields.io/badge/Pipeline-Multi--cycle-purple" alt="Pipeline"/>
  <img src="https://img.shields.io/badge/CoreMark%2FMHz-1.84-0969da" alt="CoreMark/MHz"/>
  <img src="https://img.shields.io/badge/DMIPS%2FMHz-0.75-0969da" alt="DMIPS/MHz"/>
  <img src="https://img.shields.io/badge/Artix--7-100%20MHz-0969da" alt="Artix-7 clock"/>
  <a href="https://github.com/OR5-LABS/MIST-FE/actions/workflows/ci.yml"><img src="https://github.com/OR5-LABS/MIST-FE/actions/workflows/ci.yml/badge.svg" alt="CI"/></a>
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License"/>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5" alt="LinkedIn"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-brightgreen?logo=google-chrome" alt="or5.org"/></a>
</p>

</div>

![Block diagram of MIST-FE: fetch, execute, memory, multiply and divide, floating-point unit](diagram.svg)

## Overview

MIST-FE joins a small scalar core with a staged floating-point unit. Add, multiply and fused multiply-add share one datapath with a single rounding; division and square root are iterative. A small SoC adds memories, a CLINT and a JTAG debug module.

| | |
| :--- | :--- |
| **ISA** | `RV32IMAF_Zicsr_Zifencei` |
| **Microarchitecture** | Multi-cycle |
| **Floating-point unit** | Single precision (binary32), registers between all steps |
| **Registers** | `x0` – `x31` and `f0` – `f31`, 32 bits each |
| **Counters** | `mcycle`, `minstret`, `cycle`, `instret`; `mhpmcounter3` to `6` count cycles (event 1) or instructions (event 2) |
| **Privilege modes** | Machine (M) |
| **Interrupts** | Machine timer, software and external; CLINT in the small SoC |
| **Memory interface** | Separate instruction and data ports for synchronous memories, with a wait input |
| **Debug** | Debug port; JTAG transport and debug module (debug spec 0.13, IDCODE `0x4D49_5355`) in the small SoC, tested in simulation |
| **Target FPGA** | Digilent Arty A7-100T |

## Features

- **IEEE 754 single-precision arithmetic** as the F extension defines it, with subnormal operands and results
- **Rounding and flags:** five rounding modes, sticky exception flags, canonical NaN results
- **Fused multiply-add** with one rounding, 8 cycles like add and multiply
- **`mstatus.FS`** tracks the floating-point state and switches the unit off
- **Debugger functions:** halt, resume, single step, `x` and `f` registers, CSRs, memory
- **Misaligned loads and stores**, `FLW` and `FSW` included, complete in hardware
- **Plain SystemVerilog** without proprietary IP

## Performance

Measured on a Digilent Arty A7-100T, program and data in block RAM, GCC 14.2.0, `rv32im`, unmodified EEMBC CoreMark sources.

| Benchmark | 100 MHz | Per MHz |
| :--- | :---: | :---: |
| CoreMark | **184.2** | 1.842 |
| Dhrystone 2.1 | **75.2 DMIPS** | 0.752 |

Steps to repeat the runs: [fpga/arty_bench/](fpga/arty_bench/README.md).

## FPGA Implementation

The core in the benchmark SoC, placed and routed with AMD Vivado 2023.2 for the Artix-7 `xc7a100tcsg324-1`.

| | |
| :--- | :---: |
| Clock (timing met) | 100 MHz |
| LUTs | 4,146 |
| Registers | 1,910 |
| DSP blocks | 6 |
| Block RAM | 0 |

## Verification

| Method | Result |
| :--- | :--- |
| RISC-V architecture tests (Sail reference) | **201 / 201** |
| Berkeley TestFloat, level 1, all rounding modes | 123,746,352 vectors, 0 wrong |
| Random programs with FP instructions and interrupts against Spike | 16,000,000 instructions, 0 differences |
| Upstream `riscv-tests` | 87 / 88 |
| Planted bugs | 21 / 21 found |

Full report: [tests.md](tests.md).

## Getting Started

### Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.020 or later | RTL simulation |
| **RISC-V GCC** | 13.2 or later (`riscv-none-elf-*` or `riscv64-unknown-elf-*`) | Test programs |
| **Python** | 3.10 or later | Test programs and ISA model |
| **Vivado** | 2023.2 (optional) | FPGA builds |

Set `RISCV_TC=/path/to/toolchain/bin` if the RISC-V compiler is not on `PATH`.

### Build and test

```bash
./build.sh sim        # smoke test
./build.sh cosim      # smoke test against the Python RV32IM model
./build.sh fptest     # floating-point instructions
./build.sh roundtest  # rounding modes and reserved modes
./build.sh privtest   # mstatus.FS, CSRs, counters, misaligned jumps and accesses, traps
./build.sh fpu        # FPU against stored TestFloat vectors
./build.sh rvfi       # check of the RVFI trace in simulation
./build.sh debug      # JTAG transport and debug module
./run_tests.sh        # all of these against tests/expected.txt
```

## Instruction Timing

Clock cycles with fetch, memories without wait states.

| Instructions | Cycles |
| :--- | :---: |
| Integer ALU, branch, jump, CSR / load / store | 2 / 3 / 2 |
| Integer multiply / divide | 4 / 37 |
| `FADD.S`, `FSUB.S`, `FMUL.S`, fused multiply-add | 8 |
| `FDIV.S`, `FSQRT.S` | 33; up to 83 with subnormal numbers, 5 for special values |
| Compare, minimum, maximum, classify, moves, sign injection | 3 |
| `FCVT` float to integer / integer to float | 5 / 6 |
| `FLW` / `FSW` | 3 / 2 |
| `LR.W` / `AMO*.W` | 4 / 6 |

Notes on each group: [docs/design-notes.md](docs/design-notes.md).

## Repository Layout

```
MIST-FE/
├── rtl/
│   ├── mist_fe_core.sv         scalar core and floating-point side, connected
│   ├── mist_fe_fp.sv           f registers, fcsr, decoder and sequence of the FP instructions
│   ├── mist_fe_fpu.sv          add, multiply, fused, conversions, compares
│   ├── mist_fe_fdivsqrt.sv     iterative division and square root
│   ├── mist_fe_debug.sv        JTAG DTM and debug module (debug spec 0.13)
│   ├── mist_fe_soc.sv          small SoC: memories, CLINT, debug module, tohost
│   └── files.sh                list of the RTL files, for the scripts
├── shared/mist_es/rtl/         the scalar core
├── tb/                         testbenches
├── fpga/arty_bench/            CoreMark and Dhrystone on the Arty A7-100T
├── tests/                      regression list, FPU vectors, reference tests
├── programs/                   smoke test generator
├── sw/                         directed test programs
└── tools/                      Python ISA model and co-simulation driver
```

## Documentation

- [tests.md](tests.md): tests and results
- [docs/design-notes.md](docs/design-notes.md): scalar core parameters, floating-point side, timing, debug
- [tests/README.md](tests/README.md): set-up of the reference models
- [fpga/arty_bench/README.md](fpga/arty_bench/README.md): benchmark design for the Arty A7-100T

## License

Released under the [MIT License](LICENSE).
