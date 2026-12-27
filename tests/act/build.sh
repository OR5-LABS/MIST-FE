#!/usr/bin/env bash
# build.sh <out dir on an executable file system>   the bare core with vtop.sv and vtop.cpp
set -euo pipefail
H=$(cd "$(dirname "$0")" && pwd); R=${RTL:-$H/../../rtl}; C=$R/common; O=$1; mkdir -p "$O"
"${VERILATOR:-verilator}" --cc --exe --build -j "${J:-1}" -O3 -CFLAGS -O2 --top-module vtop -Wno-fatal -Wno-lint -Wno-style -I$C --Mdir "$O/obj" -o vtop \
  $C/mist_fe_{pkg,alu,regfile,muldiv,csr,immgen,branch}.sv $R/mist_fe_{fpu,fdivsqrt,fregfile,core}.sv "$H/vtop.sv" "$H/vtop.cpp" > "$O/build.log" 2>&1 \
  || { grep -m12 rror "$O/build.log"; exit 1; }
