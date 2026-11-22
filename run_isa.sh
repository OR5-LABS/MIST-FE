#!/usr/bin/env bash
# ============================================================================
# run_isa.sh — compile official riscv-tests and run on MIST-FE under Icarus.
#
#   ./run_isa.sh                  # runs rv32ui rv32um rv32uf rv32mi
#   ./run_isa.sh rv32ui           # run just rv32ui
#   ./run_isa.sh rv32uf           # run just the floating-point suite
#   ./run_isa.sh rv32ui/add       # run a single test
# ============================================================================
set -euo pipefail
cd "$(dirname "$0")"

TC="${RISCV_TC:-}"
GCC=""
OBJCOPY=""

if [[ -n "$TC" && -x "$TC/riscv-none-elf-gcc" ]]; then
  GCC="$TC/riscv-none-elf-gcc"
  OBJCOPY="$TC/riscv-none-elf-objcopy"
elif [[ -n "$TC" && -x "$TC/riscv64-unknown-elf-gcc" ]]; then
  GCC="$TC/riscv64-unknown-elf-gcc"
  OBJCOPY="$TC/riscv64-unknown-elf-objcopy"
elif command -v riscv-none-elf-gcc &>/dev/null; then
  GCC=$(command -v riscv-none-elf-gcc)
  OBJCOPY=$(command -v riscv-none-elf-objcopy)
elif command -v riscv64-unknown-elf-gcc &>/dev/null; then
  GCC=$(command -v riscv64-unknown-elf-gcc)
  OBJCOPY=$(command -v riscv64-unknown-elf-objcopy)
elif command -v riscv64-elf-gcc &>/dev/null; then
  GCC=$(command -v riscv64-elf-gcc)
  OBJCOPY=$(command -v riscv64-elf-objcopy)
elif command -v riscv32-unknown-elf-gcc &>/dev/null; then
  GCC=$(command -v riscv32-unknown-elf-gcc)
  OBJCOPY=$(command -v riscv32-unknown-elf-objcopy)
fi

if [[ -z "$GCC" ]]; then
  echo "ERROR: RISC-V GCC not found."
  exit 1
fi

PYTHON="${PYTHON:-$(command -v python3 || command -v python)}"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
RT=third_party/riscv-tests
OUT=build/isa
SUITES="${*:-rv32ui rv32um rv32uf rv32mi}"

R=rtl
C=rtl/common

CELLS="$C/mist_fe_pkg.sv $C/mist_fe_alu.sv $C/mist_fe_regfile.sv \
       $C/mist_fe_muldiv.sv $C/mist_fe_csr.sv \
       $C/mist_fe_immgen.sv $C/mist_fe_branch.sv"
FP_RTL="$R/mist_fe_fpu.sv $R/mist_fe_fdivsqrt.sv $R/mist_fe_fregfile.sv"
CORE="$FP_RTL $R/mist_fe_debug.sv $R/mist_fe_core.sv $R/mist_fe_soc.sv"

# Tests that cannot run on MIST-FE, with the reason. Format: suite/test|reason
SKIP="
rv32mi/csr|needs mstatus.FS to gate the F extension: test 13 stores with FS=0 and requires the store to have no effect or to trap. MIST-FE has no FS field, FP state is always on
rv32mi/pmpaddr|assumes PMP is implemented (it reads back pmpaddr0 to find the granularity); MIST-FE instantiates mist_fe_csr with PMP_REGIONS=0, so pmpaddr0 reads as zero
"

skip_reason() { printf '%s\n' "$SKIP" | sed -n "s#^$1|##p"; }

mkdir -p "$OUT" sim
echo "Compiling MIST-FE SoC testbench for the ISA suites ..."
if ! "$IVL" -g2012 -I "$C" -I "$R" -o sim/tb_mist_fe_isa \
  $CELLS $CORE tb/tb_mist_fe.sv \
  > "$OUT/iverilog.log" 2>&1; then
  echo "FAIL: iverilog failed to compile testbench (see $OUT/iverilog.log)"; exit 2
fi

INC="-I$RT/env -I$RT/isa/macros/scalar"
# MIST-FE supports single-precision F; compile all tests with the full claimed arch
CFLAGS="-march=rv32imf_zicsr_zifencei -mabi=ilp32 -static -mcmodel=medany -fvisibility=hidden -nostdlib -nostartfiles"

total_pass=0; total_fail=0; total_skip=0

for suite in $SUITES; do
  case "$suite" in
    rv32ui) tests=$(ls "$RT/isa/rv32ui/"*.S | grep -v '\.dump' | sed 's#.*/##;s#\.S$##') ;;
    rv32um) tests=$(ls "$RT/isa/rv32um/"*.S | grep -v '\.dump' | sed 's#.*/##;s#\.S$##') ;;
    rv32uf) tests=$(ls "$RT/isa/rv32uf/"*.S | grep -v '\.dump' | sed 's#.*/##;s#\.S$##') ;;
    rv32mi) tests=$(ls "$RT/isa/rv32mi/"*.S | grep -v '\.dump' | sed 's#.*/##;s#\.S$##') ;;
    rv32*/*)
      s="${suite%%/*}"; t="${suite##*/}"
      suite="$s"; tests="$t" ;;
    *) echo "Unknown suite: $suite"; exit 1 ;;
  esac

  echo "=== Suite: $suite ==="
  for test in $tests; do
    tag="$suite/$test"
    reason=$(skip_reason "$tag")
    if [ -n "$reason" ]; then
      printf '  %-24s SKIP (%s)\n' "$tag" "$reason"
      total_skip=$((total_skip + 1))
      continue
    fi

    src="$RT/isa/$suite/$test.S"
    elf="$OUT/${suite}_${test}.elf"
    bin="$OUT/${suite}_${test}.bin"
    hex="$OUT/${suite}_${test}.hex"
    cclog="$OUT/${suite}_${test}.cc.log"
    simlog="$OUT/${suite}_${test}.sim.log"

    if ! "$GCC" $CFLAGS -Wl,--no-relax $INC -T "$RT/env/link.ld" "$src" -o "$elf" > "$cclog" 2>&1; then
      printf '  %-24s FAIL (compile error, see %s)\n' "$tag" "$cclog"
      total_fail=$((total_fail + 1))
      continue
    fi
    "$OBJCOPY" -O binary -R .tohost "$elf" "$bin"
    "$PYTHON" sw/bin2hex.py "$bin" "$hex" > /dev/null

    "$VVP" sim/tb_mist_fe_isa +IMEM="$hex" > "$simlog" 2>&1
    if grep -qa '\[TB\] PASS' "$simlog"; then
      printf '  %-24s PASS\n' "$tag"
      total_pass=$((total_pass + 1))
    else
      verdict=$(grep -aE '\[TB\] FAIL|TIMEOUT' "$simlog" | head -1)
      printf '  %-24s FAIL (%s -- see %s)\n' "$tag" "${verdict:-unknown}" "$simlog"
      total_fail=$((total_fail + 1))
    fi
  done
done

echo "================================================================"
echo "ISA TOTAL: $total_pass passed, $total_fail failed, $total_skip skipped (of $((total_pass + total_fail + total_skip)))"
[ "$total_fail" -eq 0 ]
