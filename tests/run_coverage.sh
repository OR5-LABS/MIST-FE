#!/usr/bin/env bash
# ============================================================================
# tests/run_coverage.sh — Comprehensive physical RTL line coverage regression
# harness for MIST-FE (RV32IMF + Zicsr).
# ============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

COVDIR="sim/cov"
mkdir -p "$COVDIR/dats" build/isa programs/build

CELLS=(
  rtl/common/mist_fe_pkg.sv
  rtl/common/mist_fe_alu.sv
  rtl/common/mist_fe_regfile.sv
  rtl/common/mist_fe_muldiv.sv
  rtl/common/mist_fe_csr.sv
  rtl/common/mist_fe_immgen.sv
  rtl/common/mist_fe_branch.sv
  rtl/mist_fe_fpu.sv
  rtl/mist_fe_fdivsqrt.sv
  rtl/mist_fe_fregfile.sv
  rtl/mist_fe_debug.sv
  rtl/mist_fe_core.sv
  rtl/mist_fe_soc.sv
)

VFLAGS="-Wno-fatal -Wno-PINMISSING -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-TIMESCALEMOD -Wno-CASEINCOMPLETE -Wno-DECLFILENAME -Irtl -Irtl/common --binary --coverage-line -j 0"

# Toolchain detection
GCC=""
OBJCOPY=""
if [ -x "/home/shubhi/bin/riscv64-unknown-elf-gcc" ]; then
  GCC="/home/shubhi/bin/riscv64-unknown-elf-gcc"
  OBJCOPY="/home/shubhi/bin/riscv64-unknown-elf-objcopy"
elif command -v riscv64-unknown-elf-gcc &>/dev/null; then
  GCC=$(command -v riscv64-unknown-elf-gcc)
  OBJCOPY=$(command -v riscv64-unknown-elf-objcopy)
elif command -v riscv32-unknown-elf-gcc &>/dev/null; then
  GCC=$(command -v riscv32-unknown-elf-gcc)
  OBJCOPY=$(command -v riscv32-unknown-elf-objcopy)
fi

echo "[COV-BUILD] Compiling coverage simulators..."
verilator $VFLAGS "${CELLS[@]}" tb/tb_mist_fe.sv \
  --top-module tb_mist_fe -Mdir "$COVDIR/obj_soc" -o "../tb_soc" > /dev/null

verilator $VFLAGS "${CELLS[@]}" tb/tb_mist_fe_debug.sv \
  --top-module tb_mist_fe_debug -Mdir "$COVDIR/obj_dbg" -o "../tb_dbg" > /dev/null

verilator $VFLAGS rtl/common/mist_fe_pkg.sv rtl/common/mist_fe_alu.sv tb/tb_mist_fe_alu.sv \
  --top-module tb_mist_fe_alu -Mdir "$COVDIR/obj_alu" -o "../tb_alu" > /dev/null

verilator $VFLAGS rtl/mist_fe_fdivsqrt.sv tb/tb_mist_fe_fdivsqrt.sv \
  --top-module tb_mist_fe_fdivsqrt -Mdir "$COVDIR/obj_fds" -o "../tb_fds" > /dev/null

verilator $VFLAGS rtl/common/mist_fe_pkg.sv rtl/common/mist_fe_csr.sv tb/tb_mist_fe_csr.sv \
  --top-module tb_mist_fe_csr -Mdir "$COVDIR/obj_csr" -o "../tb_csr" > /dev/null

echo "[COV-BUILD] Compiling test software..."
python3 programs/build_smoke.py > /dev/null

# Compile mist_fe_cov.S
"$GCC" -march=rv32imf_zicsr -mabi=ilp32 -nostdlib -nostartfiles -ffreestanding \
  -Wl,-Ttext=0 programs/mist_fe_cov.S -o build/mist_fe_cov.elf
"$OBJCOPY" -O binary -j .text -j .data build/mist_fe_cov.elf build/mist_fe_cov.bin
python3 sw/bin2hex.py build/mist_fe_cov.bin build/mist_fe_cov.hex > /dev/null

# Compile sw fp tests
"$GCC" -march=rv32imf_zicsr -mabi=ilp32 -nostdlib -nostartfiles -ffreestanding \
  -Wl,-Ttext=0 sw/fp_test.S -o build/fp_test.elf
"$OBJCOPY" -O binary -j .text build/fp_test.elf build/fp_test.bin
python3 sw/bin2hex.py build/fp_test.bin build/fp_test.hex > /dev/null

"$GCC" -march=rv32imf_zicsr -mabi=ilp32 -nostdlib -nostartfiles -ffreestanding \
  -Wl,-Ttext=0 sw/fp_round_test.S -o build/fp_round_test.elf
"$OBJCOPY" -O binary -j .text build/fp_round_test.elf build/fp_round_test.bin
python3 sw/bin2hex.py build/fp_round_test.bin build/fp_round_test.hex > /dev/null

# Compile Berkeley ISA suites
RT="third_party/riscv-tests"
INC="-I$RT/env -I$RT/isa/macros/scalar"
CFLAGS="-march=rv32imf_zicsr_zifencei -mabi=ilp32 -static -mcmodel=medany -fvisibility=hidden -nostdlib -nostartfiles"

for suite in rv32ui rv32um rv32uf rv32mi; do
  for src in "$RT/isa/$suite/"*.S; do
    [ -f "$src" ] || continue
    tname=$(basename "$src" .S)
    # Skip unsupported tests
    if [ "$suite/$tname" = "rv32mi/csr" ] || [ "$suite/$tname" = "rv32mi/pmpaddr" ]; then
      continue
    fi
    out="build/isa/${suite}-${tname}"
    "$GCC" $CFLAGS $INC -Ttools/link.ld "$src" -o "${out}.elf" 2>/dev/null || continue
    "$OBJCOPY" -O binary -j .text -j .data "${out}.elf" "${out}.bin"
    python3 sw/bin2hex.py "${out}.bin" "${out}.hex" > /dev/null
  done
done

echo "[COV-RUN] Running unit testbenches..."
./"$COVDIR"/tb_alu +verilator+coverage+file+"$COVDIR"/dats/alu.dat > /dev/null
./"$COVDIR"/tb_fds +verilator+coverage+file+"$COVDIR"/dats/fds.dat > /dev/null
./"$COVDIR"/tb_dbg +verilator+coverage+file+"$COVDIR"/dats/dbg.dat > /dev/null
./"$COVDIR"/tb_csr +verilator+coverage+file+"$COVDIR"/dats/csr.dat > /dev/null

echo "[COV-RUN] Running directed software tests..."
./"$COVDIR"/tb_soc "+IMEM=programs/build/smoke.hex" +verilator+coverage+file+"$COVDIR"/dats/smoke.dat > /dev/null 2>&1 || true
./"$COVDIR"/tb_soc "+IMEM=build/mist_fe_cov.hex" +verilator+coverage+file+"$COVDIR"/dats/mist_fe_cov.dat > /dev/null 2>&1 || true
./"$COVDIR"/tb_soc "+IMEM=build/fp_test.hex" +verilator+coverage+file+"$COVDIR"/dats/fp_test.dat > /dev/null 2>&1 || true
./"$COVDIR"/tb_soc "+IMEM=build/fp_round_test.hex" +verilator+coverage+file+"$COVDIR"/dats/fp_round_test.dat > /dev/null 2>&1 || true

echo "[COV-RUN] Running Berkeley ISA suites..."
for hex in build/isa/*.hex; do
  [ -f "$hex" ] || continue
  tname=$(basename "$hex" .hex)
  ./"$COVDIR"/tb_soc "+IMEM=$hex" +verilator+coverage+file+"$COVDIR/dats/isa_${tname}.dat" > /dev/null 2>&1 || true
done

echo "[COV-REPORT] Generating annotated coverage report..."
rm -rf "$COVDIR/ann_all"
mkdir -p "$COVDIR/ann_all"
verilator_coverage --annotate "$COVDIR/ann_all" --annotate-min 1 --annotate-all "$COVDIR"/dats/*.dat > /dev/null

python3 - << 'PY'
import os, re, glob

cov_re = re.compile(r'^\s*(\d+|%000000)\s')
core_hit = 0
core_total = 0
mod_stats = {}

ann_dir = "sim/cov/ann_all"
for f in glob.glob(f"{ann_dir}/*.sv") + glob.glob(f"{ann_dir}/*/*.sv") + glob.glob(f"{ann_dir}/*/*/*.sv"):
    bn = os.path.basename(f)
    if "tb_" in bn: continue
    hit = 0
    total = 0
    with open(f, 'r', errors='ignore') as fp:
        for line in fp:
            if "verilator_coverage:" in line: continue
            m = cov_re.match(line)
            if m:
                token = m.group(1).strip()
                total += 1
                if not token.startswith("%"):
                    hit += 1
    if total > 0:
        mod_stats[bn] = (hit, total, (hit/total)*100)
        core_hit += hit
        core_total += total

print(f"\n=================================================================")
print(f"       MIST-FE AGGREGATE RTL LINE COVERAGE: {core_hit/core_total*100:.2f}% ({core_hit}/{core_total})")
print(f"=================================================================\n")
for m, (h, t, p) in sorted(mod_stats.items(), key=lambda x: x[1][2], reverse=True):
    print(f"{m:28s}: {h:4d} / {t:4d} ({p:6.2f}%)")
print("-" * 55)
PY
