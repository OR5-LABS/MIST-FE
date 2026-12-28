#!/usr/bin/env bash
# run.sh - floating-point units against Berkeley TestFloat.
#
#   tests/fpu/run.sh                 the stored vectors (tests/fpu/vectors.txt.gz)
#   TF=<dir> tests/fpu/run.sh full   level 1 of testfloat_gen, every operation and rounding mode
#   TF=<dir> tests/fpu/run.sh part <operation> <rm>   one part of it, with the bench that is already built
#   TF=<dir> tests/fpu/run.sh store  regenerate the stored vectors
#
# TF is the build directory of TestFloat (https://github.com/ucb-bar/berkeley-testfloat-3, with
# SoftFloat, both built with SPECIALIZE_TYPE=RISCV). STRIDE=n keeps every n-th fused vector in "full".
set -uo pipefail
cd "$(dirname "$0")/../.."
RTL="${RTL:-rtl}"; OBJ="${OBJ:-sim/fpu}"; OBJ=$(mkdir -p "$OBJ" && cd "$OBJ" && pwd); mode="${1:-stored}"
RMS=(near_even minMag min max near_maxMag)
two="f32_add f32_sub f32_mul f32_div f32_sqrt f32_to_i32 f32_to_ui32 i32_to_f32 ui32_to_f32"
fused="f32_fmadd f32_fmsub f32_fnmsub f32_fnmadd"; cmp="f32_eq f32_lt f32_le"

gen() {  # operation rm
  local f=$1 x=; case $f in *_fm*|*_fn*) f=f32_mulAdd;; f32_to_*) x=-exact;; esac
  "$TF/testfloat_gen" -level 1 -seed 1 -tininessafter "-r${RMS[$2]}" $x $f 2>/dev/null
}
if [ "$mode" = part ]; then gen $2 $3 | "$OBJ/tb_fpu" tf $2 $3; exit; fi
if [ "$mode" = store ]; then   # an even sample of level 1, 640 vectors at most for each operation and mode
  for f in $two $fused $cmp; do for r in 0 1 2 3 4; do
    case " $cmp " in *" $f "*) [ $r = 0 ] || continue;; esac
    case " $fused " in *" $f "*) s=9583;; *) s=73;; esac
    case $f in *sqrt|*_to_*) s=1;; esac
    gen $f $r | awk -v s=$s -v p="$f $r" 'NR%s==1||s==1{print p, $0}'
  done; done | gzip -9n > tests/fpu/vectors.txt.gz; ls -l tests/fpu/vectors.txt.gz; exit
fi
"${VERILATOR:-verilator}" --cc --exe --build -j 1 -O3 -Wno-fatal -Wno-lint -Wno-style --top-module fpu_top --Mdir "$OBJ" \
  -CFLAGS -O2 -MAKEFLAGS "OPT_FAST=-O2" "$RTL/mist_fe_fpu.sv" "$RTL/mist_fe_fdivsqrt.sv" tests/fpu/fpu_top.sv "$PWD/tests/fpu/tb_fpu.cpp" \
  -o tb_fpu > "$OBJ/build.log" 2>&1 || { tail -20 "$OBJ/build.log"; echo "FPU: FAIL (build)"; exit 1; }
bad=0
if [ "$mode" = full ]; then
  for f in $two $fused $cmp; do for r in 0 1 2 3 4; do
    case " $cmp " in *" $f "*) [ $r = 0 ] || continue;; esac
    case " $fused " in *" $f "*) s=${STRIDE:-1};; *) s=1;; esac
    if [ $s = 1 ]; then gen $f $r; else gen $f $r | awk -v s=$s 'NR%s==1'; fi | "$OBJ/tb_fpu" tf $f $r || bad=1
  done; done
else
  gzip -dc tests/fpu/vectors.txt.gz | "$OBJ/tb_fpu" vec || bad=1
fi
"$OBJ/tb_fpu" misc 600000 || bad=1
[ $bad = 0 ] && echo "FPU: PASS" || echo "FPU: FAIL"
exit $bad
