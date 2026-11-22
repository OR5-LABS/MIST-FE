<p align="center"><a href="https://or5.org"><img src="assets/or5-logo.png" alt="OR5 Labs" width="120"></a></p>

# MIST-FE

**RV32IMF floating-point embedded core**. Part of the OR5 Labs core family.

[![CI](https://github.com/OR5-LABS/mist-fe/actions/workflows/ci.yml/badge.svg)](https://github.com/OR5-LABS/mist-fe/actions/workflows/ci.yml)

> **Status: production prototype.** It builds and passes its self-checking simulations, official riscv-tests ISA suite, and full Verilator benchmarks (see [Test status](#test-status)).

## Purpose

The family's floating-point embedded core: a deterministic multi-cycle design for control code that needs single-precision math.

| | |
|---|---|
| ISA | RV32IMF (single-precision F) + Zicsr |
| Specialty | Floating point on a minimal-area core. |
| License | MIT |

## Microarchitecture

- Multi-cycle FSM: `FETCH → EXEC → {LOAD | MD | FDIV} → FETCH`.
- Single-precision FP arithmetic uses the combinational `mist_fe_fpu` and retires straight from EXEC.
- Iterative FP division & square root unit `mist_fe_fdivsqrt` in state `S_FDIV`.
- 32-entry f-register file and a local FCSR (`frm`, `fflags`); `FLW`/`FSW` reuse the integer load/store path.
- Hardware-resolved misaligned memory accesses.

## Build and test

Requirements: Icarus Verilog 12, Python 3, Verilator, and a RISC-V GCC. Scripts look for `riscv-none-elf-gcc` or `riscv64-unknown-elf-gcc` on `PATH`, or in the directory given by `RISCV_TC`.

```bash
./run_tests.sh             # run every test and compare with tests/expected.txt
./build.sh bench           # run Verilator CoreMark & Dhrystone benchmark suite
```

## Test status

| Script | Exit | PASS lines | FAIL lines | Result |
|---|---|---|---|---|
| `build.sh` | 0 | 2 | 0 | Pass (baseline) |
| `run_isa.sh` | 0 | 75 | 0 | Pass (100% passing) |

## Core Architecture & Modules

- Self-contained datapath leaf cells in `rtl/common/` (`mist_fe_pkg`, `mist_fe_alu`, `mist_fe_regfile`, `mist_fe_muldiv`, `mist_fe_csr`, `mist_fe_immgen`, `mist_fe_branch`).
- Hardware debug module in `rtl/mist_fe_debug.sv` (JTAG DTM + RISC-V Debug Spec 0.13, IDCODE `0x4D49_5355`).
- Integrated IEEE-754 binary32 FPU in `rtl/mist_fe_fpu.sv` and `rtl/mist_fe_fdivsqrt.sv`.
- Dedicated 32×32-bit floating-point register file in `rtl/mist_fe_fregfile.sv`.

## The OR5 Core Family

See [or5.org](https://or5.org) and the other OR5-LABS repositories. Each core has a distinct role; pick the one whose purpose matches your workload.

## License

MIT. See [LICENSE](LICENSE).
