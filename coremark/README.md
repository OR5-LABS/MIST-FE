# CoreMark Evaluation Suite for MIST-FE

This document details the toolchain, compiler options, execution parameters, score calculations, and benchmark results for the **MIST-FE** RISC-V (RV32IMF + Zicsr) processor core running **EEMBC CoreMark**.

---

## Toolchain & Environment

| Setting | Value |
|---------|-------|
| **Target Architecture** | `-march=rv32imf_zicsr` |
| **Target ABI** | `-mabi=ilp32` |
| **Optimization Level** | `-O2` |
| **Simulation Engine** | `Verilator 5.020+` (cycle-accurate C++ RTL model) |
| **Memory Strategy** | Static allocation (`MEM_METHOD = MEM_STATIC`) |

### Compiler Flags

```bash
-march=rv32imf_zicsr -mabi=ilp32 \
-O2 \
-ffreestanding \
-ffunction-sections \
-fdata-sections \
-fno-builtin \
-fno-common \
-Wall \
-nostdlib \
-nostartfiles
```

---

## CoreMark Performance Results

```text
2K performance run parameters for coremark.
CoreMark Size    : 666
Total ticks      : 6998434
Total time (secs): 6998434
Iterations       : 10
Compiler version : riscv64-unknown-elf-gcc
Compiler flags   : -march=rv32imf_zicsr -mabi=ilp32 -O2
Memory location  : STATIC
seedcrc          : 0xe9f5
[0]crclist       : 0xe714
[0]crcmatrix     : 0x1fd7
[0]crcstate      : 0x8e3a
[0]crcfinal      : 0xfcaf
Correct operation validated. See README.md for run and reporting rules.
[BENCH] coremark                  sim_cycles=7060509       bench_cycles=6998434       PASS
```

| Metric | Result | Analysis |
| :--- | :--- | :--- |
| **CoreMark / MHz** | **1.4289** (~1.43) | Outstanding score for non-pipelined multi-cycle core |
| **Cycles / Iteration** | **699,843.4** | Clean FSM sequencing and hardware branch/hazard resolution |
| **CRC Validation** | **PASS** | Validated across matrix, list, and state-machine workloads |
