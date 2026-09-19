# Agni

**RV32IMF floating-point embedded core**. Part of the OR5 Labs AstraV core family.

[![CI](https://github.com/OR5-LABS/agni/actions/workflows/ci.yml/badge.svg)](https://github.com/OR5-LABS/agni/actions/workflows/ci.yml)

> **Status: research prototype.** It builds and passes its own self-checking simulations and the official `riscv-tests` ISA suites for its ISA (see [Test status](#test-status) and [ISA test results](#isa-test-results)). It has not been through architectural compliance testing (RISCOF), formal verification or silicon, and is not yet production-ready.

## Purpose

The family's floating-point embedded core: a small multi-cycle design for control code that needs single-precision math.

| | |
|---|---|
| ISA | RV32IMF (single-precision F) + Zicsr |
| Specialty | Floating point on a minimal-area core. |
| License | MIT |

## Microarchitecture

- Multi-cycle FSM in the style of Kavacha: `FETCH → EXEC → {LOAD | MD} → FETCH`.
- Single-precision FP arithmetic uses the combinational `nandaka_fpu` and retires straight from EXEC.
- 32-entry f-register file and a local FCSR (`frm`, `fflags`); `FLW`/`FSW` reuse the integer load/store path.
- Misaligned loads and stores are completed in hardware as two bus beats (`S_LOAD2` / `S_STORE2`); they do not trap.
- Traps: illegal instruction, ECALL, EBREAK and instruction-address-misaligned (a jump or taken branch to a target with bit 1 set, since IALIGN is 32), plus M-mode timer/software interrupts.
- The SoC's low memory is one unified read/write RAM: the core fetches from it and may also load from and store to it.

## Build and test

Requirements: Icarus Verilog 12, Python 3 (with `numpy` for the FPU vectors), and a RISC-V GCC. Scripts look for `riscv-none-elf-gcc` on `PATH`, or in the directory given by `RISCV_TC`. On Ubuntu, `gcc-riscv64-unknown-elf` works once aliased to the `riscv-none-elf-` prefix (see `.github/workflows/ci.yml`).

```bash
./run_tests.sh             # run every test and compare with tests/expected.txt
./run_tests.sh --baseline  # re-record the baseline after an intended change
./build.sh [sim|fptest|roundtest|rvfi|debug]   # directed simulations
./run_isa.sh [rv32ui rv32um rv32uf rv32mi]     # official riscv-tests suites
```

`run_tests.sh` compares each script's exit code and PASS/FAIL verdict counts with the recorded baseline, because most testbenches end with `$finish` and exit 0 even on failure. Every simulation `build.sh` starts is additionally checked by its `run_sim` helper: the script exits non-zero unless the testbench printed a pass verdict and no `FAIL` / `TIMEOUT` / `MISMATCH` / `FATAL` / `ERROR` line. `run_isa.sh` exits non-zero if any ISA test fails or fails to build.

## Test status

Recorded in an Ubuntu 24.04 container (Icarus Verilog 12, GCC 13.2 for RISC-V) on 20 September 2026.

| Script | Exit | PASS lines | FAIL lines | Result |
|---|---|---|---|---|
| `build.sh` | 0 | 2 | 0 | Pass (baseline) |
| `run_isa.sh` | 0 | 75 | 0 | Pass (baseline) |

`build.sh` runs the directed FP test and the dynamic-rounding test. `build.sh debug` (JTAG debug module) and `build.sh rvfi` (RVFI retire checks) also pass but are not part of the baseline; they were run by hand for this release.

## ISA test results

`./run_isa.sh` builds the official [riscv-tests](https://github.com/riscv-software-src/riscv-tests) ISA suites for the ISA this core claims and runs them on the core's own SoC testbench (`tb/tb_agni.sv`), using an Agni adaptation of the riscv-test-env "p" environment (`third_party/riscv-tests/env`): code and data are linked together at `0x0` in the SoC's low memory, and `tohost` is the SoC register at `0x2000_0000`. A test passes when its first `tohost` write is 1.

Run on 20 September 2026 in the container described above:

| Suite | Passed | Failed | Skipped |
|---|---|---|---|
| `rv32ui` | 42 | 0 | 0 |
| `rv32um` | 8 | 0 | 0 |
| `rv32uf` | 11 | 0 | 0 |
| `rv32mi` | 14 | 0 | 2 |
| **Total** | **75** | **0** | **2** |

All 11 `rv32uf` tests pass, including the ones that exercise subnormal operands; none of them requires a subnormal *result*, which this FPU flushes to zero (see Known limitations).

Skipped tests, with the reason (`run_isa.sh` prints these; they are never dropped silently):

| Test | Reason |
|---|---|
| `rv32mi/csr` | Needs `mstatus.FS` to gate the F extension: its test 13 stores an FP register with `FS=0` and requires the store to have no effect or to trap. Agni has no `FS` field; FP state is always enabled. |
| `rv32mi/pmpaddr` | Assumes PMP is implemented (it reads back `pmpaddr0` to discover the granularity). Agni instantiates `gandiva_csr` with `PMP_REGIONS=0`, so `pmpaddr0` reads as zero. |

The `rv32ua`, `rv32uc` and `rv32si` suites are not run: Agni claims RV32IMF + Zicsr. (The core does contain an inline RV32A implementation and `misa` advertises `A`, but the A extension is outside the ISA this repository claims and is not covered by these results.)

## Known limitations

- No double precision (D).
- No User mode, no PMP, no MMU; no `mstatus.FS` FP-disable gate; `misa` is read-only.
- No unprivileged Zicntr counters (`cycle`/`time`/`instret` at `0xC00`-`0xC02`); only the machine-mode counters exist.
- Subnormal *results* are flushed to zero in add, multiply, fused multiply-add and divide/square-root, which is not IEEE-754/RISC-V compliant; subnormal inputs are handled.
- No riscv-arch-test (RISCOF) results, riscv-formal proofs, coverage data, FPGA timing closure or ASIC results are published yet.

## Vendored dependencies

- Stateless datapath leaf cells from the AstraV-era Gandiva (ALU, multiply/divide, register file, immediate generator and related packages) are vendored in `shared/gandiva/rtl/`. They are an older snapshot and are **not** kept in sync with [OR5-LABS/gandiva](https://github.com/OR5-LABS/gandiva).
- Kavacha's debug module and the Nandaka FPU (`shared/kavacha/rtl/`, `shared/fpu/rtl/`) are vendored.
- Common test programs, linker script and `bin2hex.py` from the AstraV tree are vendored in `shared/sw/`.
- The official riscv-tests sources used by `run_isa.sh` (the `rv32ui`/`rv32um`/`rv32uf`/`rv32mi` wrappers and the `rv64*` test bodies they include, `test_macros.h` and `encoding.h`) are vendored in `third_party/riscv-tests/`, with their `LICENSE`. `third_party/riscv-tests/env/` is this repository's Agni adaptation of the riscv-test-env "p" environment.

## Design notes

The original author notes are in [`docs/design-notes.md`](docs/design-notes.md). They have not been re-verified; where they disagree with this README, this README and the tests are authoritative.

## The AstraV family

See [or5.org](https://or5.org) and the other OR5-LABS repositories. Each core has a distinct role; pick the one whose purpose matches your workload.

## License

MIT. See [LICENSE](LICENSE).
