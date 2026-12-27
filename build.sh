#!/usr/bin/env bash
# ============================================================================
# build.sh — build & run MIST-FE (multi-cycle RV32IMF) under Verilator.
#
#   ./build.sh [all|sim|cosim|fptest|roundtest|privtest|fpu|rvfi|debug|clean]
#
#   all / default   the directed tests: fptest, roundtest, privtest
#   sim             compile core + SoC and run self-checking smoke test
#   cosim           run smoke, then co-simulate against golden RV32IM model
#   fptest          directed floating-point arithmetic test
#   roundtest       directed dynamic-rounding & FCSR illegal-rm trap test
#   privtest        directed test of mstatus.FS, CSR access, atomics alignment, flags of moves
#   fpu             floating-point units against stored TestFloat vectors (tests/fpu/run.sh)
#   rvfi            build the RVFI (riscv-formal interface) self-check
#   debug           build the JTAG / Debug-Module self-check
#   clean           remove simulation and build artifacts
# ============================================================================
set -euo pipefail
cd "$(dirname "$0")"

VERILATOR="${VERILATOR:-verilator}"
PYTHON="${PYTHON:-$(command -v python3 || command -v python)}"
ACTION="${1:-all}"
status=0

R=rtl
C=rtl/common

CELLS="$C/mist_fe_pkg.sv $C/mist_fe_alu.sv $C/mist_fe_regfile.sv \
       $C/mist_fe_muldiv.sv $C/mist_fe_csr.sv \
       $C/mist_fe_immgen.sv $C/mist_fe_branch.sv"
FP_RTL="$R/mist_fe_fpu.sv $R/mist_fe_fdivsqrt.sv $R/mist_fe_fregfile.sv"
CORE="$FP_RTL $R/mist_fe_debug.sv $R/mist_fe_core.sv $R/mist_fe_soc.sv"

# vl_build <top> <extra verilator args...> <sources...>
# Builds sim/<top> with Verilator (--binary --timing); output goes to sim/vl_<top>.
vl_build() {
  local top="$1"; shift
  mkdir -p sim
  "$VERILATOR" --binary --timing -j 2 -Wno-fatal -Wno-lint -Wno-style \
    --timescale 1ns/1ps --Mdir "sim/vl_$top" -o "../$top" --top-module "$top" \
    -I"$C" -I"$R" "$@" > "sim/vl_$top.log" 2>&1 \
    || { cat "sim/vl_$top.log"; echo "ERROR: Verilator build of $top failed"; exit 1; }
}

# ---- Toolchain Auto-Detection ----------------------------------------------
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

if [[ "$ACTION" == "clean" ]]; then
  rm -rf sim build obj_dir programs/build *.vcd
  echo "Cleaned build and simulation artifacts."
  exit 0
fi

mkdir -p sim build programs/build

# run_sim <label> <vvp args...> - run simulation, check verdicts
run_sim() {
  local label="$1"; shift
  local log="build/${label}.log" rc
  set +e
  "$@" 2>&1 | tee "$log"; rc=${PIPESTATUS[0]}
  set -e
  if [ "$rc" -ne 0 ]; then
    echo "[CHECK] $label: simulator exited $rc"; status=1
  elif grep -qaE '\[TB\] FAIL|\[DBG\] FAIL|RVFI: FAIL|DEBUG: FAIL|TIMEOUT|MISMATCH|FATAL|ERROR|errors=[1-9]' "$log"; then
    echo "[CHECK] $label: the testbench reported a failure (see $log)"; status=1
  elif ! grep -qaE '\[TB\] PASS|RVFI: PASS|DEBUG: PASS' "$log"; then
    echo "[CHECK] $label: no pass verdict from the testbench (see $log)"; status=1
  fi
}

# check_verdict <label> <logfile> <regex>
check_verdict() {
  if grep -aEq '\bFAIL|TIMEOUT|MISMATCH|FATAL|^ERROR' "$2"; then
    echo "$1: FAILED (failure reported in $2)"; exit 1
  fi
  if ! grep -aEq "$3" "$2"; then
    echo "$1: FAILED (no PASS verdict in $2)"; exit 1
  fi
}

# ---- FPU against Berkeley TestFloat vectors ---------------------------------
if [[ "$ACTION" == "fpu" ]]; then
  exec bash tests/fpu/run.sh
fi

# ---- RVFI Formal Interface Check -------------------------------------------
if [[ "$ACTION" == "rvfi" ]]; then
  echo "Compiling MIST-FE RVFI testbench..."
  vl_build tb_mist_fe_rvfi -DRISCV_FORMAL \
    $CELLS $CORE tb/tb_mist_fe_rvfi.sv
  "$PYTHON" programs/build_smoke.py >/dev/null 2>&1 || true
  run_sim rvfi sim/tb_mist_fe_rvfi +IMEM=programs/build/smoke.hex
  exit $status
fi

# ---- JTAG DTM & Debug Module Check -----------------------------------------
if [[ "$ACTION" == "debug" ]]; then
  echo "Compiling MIST-FE JTAG Debug Module testbench..."
  vl_build tb_mist_fe_debug \
    $CELLS $CORE tb/tb_mist_fe_debug.sv
  run_sim debug sim/tb_mist_fe_debug
  exit $status
fi

# ---- Compile Core + SoC Testbench ------------------------------------------
echo "Compiling MIST-FE RTL..."
vl_build tb_mist_fe \
    $CELLS $CORE tb/tb_mist_fe.sv

# ---- Self-Checking Smoke Test ----------------------------------------------
if [[ "$ACTION" == "sim" || "$ACTION" == "cosim" ]]; then
  echo "Building smoke test image..."
  "$PYTHON" programs/build_smoke.py
  echo "Running smoke simulation..."
  run_sim smoke sim/tb_mist_fe +IMEM=programs/build/smoke.hex
  if [[ "$ACTION" == "cosim" ]]; then
    echo "Running co-simulation against golden ISA model..."
    "$PYTHON" tools/cosim.py --hex programs/build/smoke.hex --sim sim/tb_mist_fe
  fi
  exit $status
fi

# ---- Directed FP Tests (Baseline) ------------------------------------------
if [[ -z "$GCC" ]]; then
  echo "ERROR: RISC-V GCC not found. Install gcc-riscv64-unknown-elf or set RISCV_TC."
  exit 1
fi

if [[ "$ACTION" == "fptest" || "$ACTION" == "all" ]]; then
  echo "Assembling sw/fp_test.S (rv32imf)..."
  "$GCC" -march=rv32imf_zicsr -mabi=ilp32 -nostdlib -nostartfiles -ffreestanding \
         -Wl,-Ttext=0 sw/fp_test.S -o build/fp_test.elf
  "$OBJCOPY" -O binary -j .text build/fp_test.elf build/fp_test.bin
  "$PYTHON" sw/bin2hex.py build/fp_test.bin build/fp_test.hex
  echo "Running directed FP test on MIST-FE..."
  run_sim fptest sim/tb_mist_fe +IMEM=build/fp_test.hex
fi

if [[ "$ACTION" == "roundtest" || "$ACTION" == "all" ]]; then
  echo "Assembling sw/fp_round_test.S (rv32imf, dynamic rounding + illegal-rm trap)..."
  "$GCC" -march=rv32imf_zicsr -mabi=ilp32 -nostdlib -nostartfiles -ffreestanding \
         -Wl,-Ttext=0 sw/fp_round_test.S -o build/fp_round_test.elf
  "$OBJCOPY" -O binary -j .text build/fp_round_test.elf build/fp_round_test.bin
  "$PYTHON" sw/bin2hex.py build/fp_round_test.bin build/fp_round_test.hex
  echo "Running dynamic-rounding test on MIST-FE..."
  run_sim roundtest sim/tb_mist_fe +IMEM=build/fp_round_test.hex
fi

if [[ "$ACTION" == "privtest" || "$ACTION" == "all" ]]; then
  echo "Assembling sw/priv_test.S (rv32imaf)..."
  "$GCC" -march=rv32imaf_zicsr -mabi=ilp32 -nostdlib -nostartfiles -ffreestanding \
         -Wl,-Ttext=0 sw/priv_test.S -o build/priv_test.elf
  "$OBJCOPY" -O binary -j .text build/priv_test.elf build/priv_test.bin
  "$PYTHON" sw/bin2hex.py build/priv_test.bin build/priv_test.hex
  echo "Running directed privileged test on MIST-FE..."
  run_sim privtest sim/tb_mist_fe +IMEM=build/priv_test.hex
fi

exit $status
