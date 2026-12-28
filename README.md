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
| **Floating-Point Unit** | Single precision (binary32), registers between all steps; iterative FDIV and FSQRT |
| **Privilege Modes** | Machine (M) |
| **Register Files** | Integer GPR (`x0`–`x31`) and Floating-Point FPR (`f0`–`f31`), both 32×32-bit |
| **Interrupts** | Machine timer, software and external; the small SoC has a CLINT (`mtime`, `mtimecmp`, `msip`) |
| **Bus Interfaces** | Separate instruction and data ports for synchronous memories, with a wait input |
| **Counters** | `mcycle`, `minstret`, and `mhpmcounter3` to `6` for cycles (event 1) or instructions (event 2) |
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

Measured on a Digilent Arty A7-100T, code and data in on-chip block RAM, GCC 14.2.0. CoreMark uses the unmodified EEMBC sources and runs for more than 10 seconds; Dhrystone is built without inlining. Both are integer programs and do not use the floating-point units.

| Benchmark | 100 MHz |
| :--- | :---: |
| CoreMark, `rv32im` | **184.2 CoreMark**, 1.842 CoreMark/MHz |
| Dhrystone 2.1 | **75.1 DMIPS**, 0.751 DMIPS/MHz |

Board logs and the steps to reproduce the scores: [fpga/arty_bench/](fpga/arty_bench/).

---

## FPGA Implementation

Core only, placed and routed in the benchmark design with AMD Vivado 2023.2 for the Artix-7 `xc7a100tcsg324-1` (slowest speed grade).

| | |
| :--- | :---: |
| Clock (timing met) | 100 MHz |
| LUTs | 4,146 |
| Registers | 1,910 |
| DSP blocks | 6 |
| Block RAM | 0 |

---

## Verification

| Method | Result |
| :--- | :--- |
| RISC-V architecture tests (`riscv-arch-test`, Sail reference) | **201 / 201** |
| Berkeley TestFloat vectors, all rounding modes | 123,746,352, 0 wrong |
| Random programs with FP instructions and interrupts compared with Spike | 16,000,000 instructions, 0 differences |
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
./build.sh privtest   # mstatus.FS, CSR access rules, counters, misaligned jumps and accesses, traps
./build.sh rvfi       # RISC-V Formal Interface trace self-check
./build.sh debug      # JTAG DTM & Debug Module verification
./build.sh clean      # remove build artifacts
./run_tests.sh        # full regression battery checked against tests/expected.txt
```

`make` runs the smoke test; `make help` lists the shortcuts for the other scripts.

---

## Instruction Timing

Clock cycles for each instruction, with fetch, measured in simulation with memories without wait states:

| Group | Instructions | Cycles | Notes |
| :--- | :--- | :---: | :--- |
| **Arithmetic, Fused** | `FADD.S`, `FSUB.S`, `FMUL.S`, `FMADD.S`, `FMSUB.S`, `FNMADD.S`, `FNMSUB.S` | 8 | One datapath computes a·b + c with one rounding; add and multiply are cases of it |
| **Division / Sqrt** | `FDIV.S`, `FSQRT.S` | 33 | One result bit per cycle; up to 83 with subnormal operands or results, 5 for special values |
| **Compare, MinMax, Classify** | `FEQ.S`, `FLT.S`, `FLE.S`, `FMIN.S`, `FMAX.S`, `FCLASS.S` | 3 | Quiet and signaling NaN as in the F extension |
| **Float to Integer** | `FCVT.W.S`, `FCVT.WU.S` | 5 | |
| **Integer to Float** | `FCVT.S.W`, `FCVT.S.WU` | 6 | |
| **Moves, Sign-Injection** | `FMV.X.W`, `FMV.W.X`, `FSGNJ.S`, `FSGNJN.S`, `FSGNJX.S` | 3 | |
| **Load / Store** | `FLW`, `FSW` | 3, 2 | One more when misaligned |
| **Integer** | ALU, branch, jump, CSR / load / store | 2 / 3 / 2 | Load and store: one more when misaligned |
| **Integer Multiply / Divide** | `MUL*` / `DIV*`, `REM*` | 4 / 37 | |
| **Atomics** | `LR.W` / `AMO*.W` | 4 / 6 | |

---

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
├── tests/                      regression list, FPU vectors, riscv-tests, architecture tests, comparison with Spike
├── programs/                   smoke test generator
├── sw/                         directed test programs
└── tools/                      Python ISA model and co-simulation driver
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.
