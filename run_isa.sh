#!/usr/bin/env bash
# ============================================================================
# run_isa.sh -- build and run the OFFICIAL riscv-tests ISA suites on the Agni
# SoC testbench (tb/tb_agni.sv, the same SoC the directed tests use).
#
#   ./run_isa.sh                   all suites: rv32ui rv32um rv32uf rv32mi
#   ./run_isa.sh rv32ui rv32uf     selected suites only
#
# Sources: third_party/riscv-tests (vendored test bodies, test_macros.h and
# encoding.h, with LICENSE) plus an Agni adaptation of the riscv-test-env "p"
# environment (third_party/riscv-tests/env: code and data linked together at
# 0x0 in the SoC's unified low memory, tohost at the SoC tohost register
# 0x2000_0000).  A test PASSes when its first tohost write is 1; any other
# value ((TESTNUM<<1)|1, or TESTNUM|1337 for an unexpected trap) and running
# out of the testbench cycle budget are FAILs.
#
# Tests that cannot run on this core are listed as SKIP with the reason (see
# SKIP below); they are never dropped silently.  Exit status is non-zero if any
# test fails to build or fails.
# ============================================================================
set -uo pipefail
cd "$(dirname "$0")"

TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
RT=third_party/riscv-tests
OUT=build/isa
SUITES="${*:-rv32ui rv32um rv32uf rv32mi}"
G=shared/gandiva/rtl
FPU=shared/fpu/rtl
DBG=shared/kavacha/rtl/kavacha_debug.sv

# Tests that cannot run on Agni, with the reason. Format: suite/test|reason
SKIP="
rv32mi/csr|needs mstatus.FS to gate the F extension: test 13 stores with FS=0 and requires the store to have no effect or to trap. Agni has no FS field, FP state is always on
rv32mi/pmpaddr|assumes PMP is implemented (it reads back pmpaddr0 to find the granularity); Agni instantiates gandiva_csr with PMP_REGIONS=0, so pmpaddr0 reads as zero
"

skip_reason() { printf '%s\n' "$SKIP" | sed -n "s#^$1|##p"; }

mkdir -p "$OUT" sim
echo "Compiling Agni SoC testbench for the ISA suites ..."
if ! "$IVL" -g2012 -I "$G" -I rtl -o sim/tb_agni_isa \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_csr.sv" \
  "$G/gandiva_immgen.sv" "$G/gandiva_branch.sv" \
  "$FPU/nandaka_fpu.sv" "$FPU/nandaka_fdivsqrt.sv" "$DBG" \
  rtl/agni_fregfile.sv rtl/agni_core.sv rtl/agni_soc.sv tb/tb_agni.sv \
  > "$OUT/iverilog.log" 2>&1; then
  cat "$OUT/iverilog.log"; echo "ISA: testbench compile error"; exit 1
fi

pass=0; fail=0; skip=0; failed=""
for d in $SUITES; do
  [ -d "$RT/isa/$d" ] || { echo "unknown suite $d"; exit 1; }
  for src in "$RT/isa/$d"/*.S; do
    t=$(basename "$src" .S)
    name="$d/$t"
    why=$(skip_reason "$name")
    if [ -n "$why" ]; then
      printf "  %-24s SKIP (%s)\n" "$name" "$why"; skip=$((skip+1)); continue
    fi
    elf="$OUT/$d-$t.elf"; bin="$OUT/$d-$t.bin"; hex="$OUT/$d-$t.hex"
    if ! "$GCC" -march=rv32imf_zicsr_zifencei -mabi=ilp32 -static -mcmodel=medany \
         -fvisibility=hidden -nostdlib -nostartfiles -Wl,--no-relax \
         -I "$RT/env" -I "$RT/isa/macros/scalar" -T "$RT/env/link.ld" \
         "$src" -o "$elf" > "$OUT/$d-$t.cc.log" 2>&1; then
      printf "  %-24s FAIL (build error, see %s)\n" "$name" "$OUT/$d-$t.cc.log"
      fail=$((fail+1)); failed="$failed $name"; continue
    fi
    "$OBJCOPY" -O binary -R .tohost "$elf" "$bin"
    python3 shared/sw/bin2hex.py "$bin" "$hex" > /dev/null
    log="$OUT/$d-$t.sim.log"
    "$VVP" -n sim/tb_agni_isa +IMEM="$hex" > "$log" 2>&1
    th=$(sed -n 's/.*tohost write: 0x\([0-9a-fA-F]*\).*/\1/p' "$log" | head -1)
    if [ "$th" = "00000001" ]; then
      printf "  %-24s PASS\n" "$name"; pass=$((pass+1))
    else
      if [ -z "$th" ]; then
        why="no tohost write ($(grep -m1 -oE 'TIMEOUT|FATAL.*' "$log" || echo 'see log'))"
      else
        v=$((16#$th))
        if [ $(((v >> 1) & 1337)) -eq 1337 ]; then why="tohost=0x$th (unexpected trap: TESTNUM|1337)"
        else why="tohost=0x$th (failing TESTNUM $((v >> 1)))"; fi
      fi
      printf "  %-24s FAIL (%s)\n" "$name" "$why"; fail=$((fail+1)); failed="$failed $name"
    fi
  done
done
echo "================================================================"
echo "ISA TOTAL: $pass passed, $fail failed, $skip skipped (of $((pass+fail+skip)))"
if [ "$fail" -ne 0 ]; then echo "ISA FAILED:$failed"; exit 1; fi
[ "$pass" -gt 0 ] || { echo "ISA: no tests ran"; exit 1; }
exit 0
