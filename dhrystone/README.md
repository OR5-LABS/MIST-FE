# Dhrystone v2.1 Evaluation Suite for MIST-FE

This document details the toolchain, compiler options, execution parameters, score calculations, and benchmark results for the **MIST-FE** RISC-V (RV32IMF + Zicsr) processor core running the **Dhrystone v2.1** benchmark.

---

## Toolchain & Environment

| Setting | Value |
|---------|-------|
| **Target Architecture** | `-march=rv32imf_zicsr` |
| **Target ABI** | `-mabi=ilp32` |
| **Optimization Level** | `-O2` |
| **Simulation Engine** | `Verilator 5.020+` (cycle-accurate C++ RTL model) |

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
-nostartfiles \
-std=gnu99 \
-DNUM_RUNS=1000 \
-DTIME \
-DRISCV \
-Wno-implicit-int \
-Wno-return-type \
-Wno-implicit-function-declaration
```

### Linker Script

```bash
-T ../bench/common/bench.ld -Wl,--gc-sections -lgcc
```

---

## Benchmark Results

```text
Number_Of_Runs: 1000
User_Time: 1132058 cycles, 492029 insn
Cycles_Per_Instruction: 2.300
Dhrystones_Per_Second_Per_MHz: 883
DMIPS_Per_MHz: 0.502
[BENCH] dhrystone                 sim_cycles=1256450       PASS
```

| Metric | Result | Analysis |
| :--- | :--- | :--- |
| **DMIPS/MHz** | **0.502** | Strong multi-cycle integer performance |
| **Dhrystones/sec/MHz** | **883** | Normalized to 1757 Dhrystones/VAX MIPS |
| **CPI (Cycles/Insn)** | **2.300** | Efficient non-pipelined state machine execution |
