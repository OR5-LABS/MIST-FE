#!/usr/bin/env bash
# Build & run Agni (multi-cycle RV32IMF) under Icarus Verilog.
#   ./build.sh [sim|fptest|roundtest|rvfi|debug|clean]
# Reuses gandiva leaf cells + the golden-verified nandaka_fpu.
# The testbenches end with $finish, so vvp exits 0 whatever the result: every
# run goes through run_sim(), which fails the script unless the testbench
# printed a pass verdict and no failure line.
set -euo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
ACTION="${1:-sim}"
status=0

# run_sim <label> <vvp args...> - run a simulation, keep its log in build/ and
# check the verdict: a FAIL / TIMEOUT / MISMATCH / FATAL / ERROR line, a nonzero
# error count, a simulator error exit, or no PASS verdict at all all fail.
run_sim() {
  local label="$1"; shift
  local log="build/${label}.log" rc
  set +e
  "$VVP" "$@" 2>&1 | tee "$log"; rc=${PIPESTATUS[0]}
  set -e
  if [ "$rc" -ne 0 ]; then
    echo "[CHECK] $label: simulator exited $rc"; status=1
  elif grep -qaE '\[TB\] FAIL|\[DBG\] FAIL|RVFI: FAIL|DEBUG: FAIL|TIMEOUT|MISMATCH|FATAL|ERROR|errors=[1-9]' "$log"; then
    echo "[CHECK] $label: the testbench reported a failure (see $log)"; status=1
  elif ! grep -qaE '\[TB\] PASS|RVFI: PASS|DEBUG: PASS' "$log"; then
    echo "[CHECK] $label: no pass verdict from the testbench (see $log)"; status=1
  fi
}

G=shared/gandiva/rtl
FPU=shared/fpu/rtl
DBG=shared/kavacha/rtl/kavacha_debug.sv     # core-agnostic JTAG DTM + Debug Module
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"

if [[ "$ACTION" == "clean" ]]; then rm -rf sim *.vcd build; echo Cleaned; exit 0; fi
mkdir -p sim build

if [[ "$ACTION" == "rvfi" ]]; then
  GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
  "$GCC" -march=rv32imf_zicsr -mabi=ilp32 -nostdlib -nostartfiles -ffreestanding \
         -Wl,-Ttext=0 shared/sw/fp_test.S -o build/fp_test.elf
  "$OBJCOPY" -O binary -j .text build/fp_test.elf build/fp_test.bin
  python shared/sw/bin2hex.py build/fp_test.bin build/fp_test.hex
  echo "Building Agni RVFI sim..."
  "$IVL" -g2012 -DRISCV_FORMAL -I "$G" -I rtl -o sim/tb_agni_rvfi \
    "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
    "$G/gandiva_muldiv.sv" "$G/gandiva_csr.sv" \
    "$G/gandiva_immgen.sv" "$G/gandiva_branch.sv" \
    "$FPU/nandaka_fpu.sv" "$FPU/nandaka_fdivsqrt.sv" "$DBG" \
    rtl/agni_fregfile.sv rtl/agni_core.sv rtl/agni_soc.sv tb/tb_agni_rvfi.sv
  run_sim rvfi sim/tb_agni_rvfi +IMEM=build/fp_test.hex
  exit $status
fi

if [[ "$ACTION" == "debug" ]]; then
  echo "Building Agni debug (JTAG DM) sim..."
  "$IVL" -g2012 -I "$G" -I rtl -o sim/tb_agni_debug \
    "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
    "$G/gandiva_muldiv.sv" "$G/gandiva_csr.sv" \
    "$G/gandiva_immgen.sv" "$G/gandiva_branch.sv" \
    "$FPU/nandaka_fpu.sv" "$FPU/nandaka_fdivsqrt.sv" "$DBG" \
    rtl/agni_fregfile.sv rtl/agni_core.sv rtl/agni_soc.sv tb/tb_agni_debug.sv
  run_sim debug sim/tb_agni_debug
  exit $status
fi

echo "Compiling RTL..."
"$IVL" -g2012 -I "$G" -I rtl -o sim/tb_agni \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_csr.sv" \
  "$G/gandiva_immgen.sv" "$G/gandiva_branch.sv" \
  "$FPU/nandaka_fpu.sv" "$FPU/nandaka_fdivsqrt.sv" "$DBG" \
  rtl/agni_fregfile.sv rtl/agni_core.sv rtl/agni_soc.sv tb/tb_agni.sv

if [[ "$ACTION" == "fptest" || "$ACTION" == "sim" ]]; then
  GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
  echo "Assembling sw/fp_test.S (rv32imf)..."
  "$GCC" -march=rv32imf_zicsr -mabi=ilp32 -nostdlib -nostartfiles -ffreestanding \
         -Wl,-Ttext=0 shared/sw/fp_test.S -o build/fp_test.elf
  "$OBJCOPY" -O binary -j .text build/fp_test.elf build/fp_test.bin
  python shared/sw/bin2hex.py build/fp_test.bin build/fp_test.hex
  echo "Running directed FP test on Agni..."
  run_sim fptest sim/tb_agni +IMEM=build/fp_test.hex
fi

if [[ "$ACTION" == "roundtest" || "$ACTION" == "sim" ]]; then
  GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
  echo "Assembling sw/fp_round_test.S (rv32imf, dynamic rounding + illegal-rm trap)..."
  "$GCC" -march=rv32imf_zicsr -mabi=ilp32 -nostdlib -nostartfiles -ffreestanding \
         -Wl,-Ttext=0 shared/sw/fp_round_test.S -o build/fp_round_test.elf
  "$OBJCOPY" -O binary -j .text build/fp_round_test.elf build/fp_round_test.bin
  python shared/sw/bin2hex.py build/fp_round_test.bin build/fp_round_test.hex
  echo "Running dynamic-rounding test on Agni..."
  run_sim roundtest sim/tb_agni +IMEM=build/fp_round_test.hex
fi

exit $status
