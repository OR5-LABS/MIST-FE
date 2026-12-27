#!/usr/bin/env bash
# riscv-tests.sh <riscv-tests checkout> <work dir on an executable file system>
# Builds the rv32ui, um, ua, uf and mi tests (physical memory, single hart) and runs them on
# the bare core (tests/act/vtop.cpp). Needs a RISC-V GCC as in build.sh (RISCV_TC).
set -uo pipefail
H=$(cd "$(dirname "$0")" && pwd); T=$(cd "$1" && pwd); mkdir -p "$2/rt"; O=$(cd "$2" && pwd)
P="${RISCV_TC:+$RISCV_TC/}riscv-none-elf-"; command -v "${P}gcc" > /dev/null || P="${RISCV_TC:+$RISCV_TC/}riscv64-unknown-elf-"
bash "$H/act/build.sh" "$O" || exit 1
n=0; p=0
for s in rv32ui rv32um rv32ua rv32uf rv32mi; do for f in "$T/isa/$s"/*.S; do
  t=$s-$(basename "$f" .S); n=$((n+1))
  "${P}gcc" -march=rv32imaf_zicsr_zifencei -mabi=ilp32 -static -mcmodel=medany -fvisibility=hidden -nostdlib -nostartfiles \
    -I"$T/env/p" -I"$T/isa/macros/scalar" -T"$T/env/p/link.ld" "$f" -o "$O/rt/$t" || { echo "NOT BUILT $t"; continue; }
  a=$("${P}nm" "$O/rt/$t" | awk '$3=="tohost"{print $1}')
  if o=$("$O/obj/vtop" "$O/rt/$t" "+tohost=$a" +max=300000); then p=$((p+1)); else echo "FAIL $t $(tail -1 <<<"$o")"; fi
done; done
echo "$p of $n passed"; [ "$p" = "$n" ]
