#!/usr/bin/env bash
# Build & run Agni (multi-cycle RV32IMF) under Icarus Verilog.
#   ./build.sh [sim|fptest|clean]
# Reuses gandiva leaf cells + the golden-verified nandaka_fpu.
set -euo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
ACTION="${1:-sim}"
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
  "$VVP" sim/tb_agni_rvfi +IMEM=build/fp_test.hex
  exit 0
fi

if [[ "$ACTION" == "debug" ]]; then
  echo "Building Agni debug (JTAG DM) sim..."
  "$IVL" -g2012 -I "$G" -I rtl -o sim/tb_agni_debug \
    "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
    "$G/gandiva_muldiv.sv" "$G/gandiva_csr.sv" \
    "$G/gandiva_immgen.sv" "$G/gandiva_branch.sv" \
    "$FPU/nandaka_fpu.sv" "$FPU/nandaka_fdivsqrt.sv" "$DBG" \
    rtl/agni_fregfile.sv rtl/agni_core.sv rtl/agni_soc.sv tb/tb_agni_debug.sv
  "$VVP" sim/tb_agni_debug
  exit 0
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
  "$VVP" sim/tb_agni +IMEM=build/fp_test.hex
fi

if [[ "$ACTION" == "roundtest" || "$ACTION" == "sim" ]]; then
  GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
  echo "Assembling sw/fp_round_test.S (rv32imf, dynamic rounding + illegal-rm trap)..."
  "$GCC" -march=rv32imf_zicsr -mabi=ilp32 -nostdlib -nostartfiles -ffreestanding \
         -Wl,-Ttext=0 shared/sw/fp_round_test.S -o build/fp_round_test.elf
  "$OBJCOPY" -O binary -j .text build/fp_round_test.elf build/fp_round_test.bin
  python shared/sw/bin2hex.py build/fp_round_test.bin build/fp_round_test.hex
  echo "Running dynamic-rounding test on Agni..."
  "$VVP" sim/tb_agni +IMEM=build/fp_round_test.hex
fi
