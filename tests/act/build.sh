#!/usr/bin/env bash
# build.sh <out dir on an executable file system>   the bare core with vtop.sv and vtop.cpp
set -euo pipefail
H=$(cd "$(dirname "$0")" && pwd); O=$(mkdir -p "$1" && cd "$1" && pwd); cd "${ROOT:-$H/../..}"; source rtl/files.sh
"${VERILATOR:-verilator}" --cc --exe --build -j "${J:-1}" -O3 -fno-life -DRISCV_FORMAL -CFLAGS -O2 --top-module vtop -Wno-fatal -Wno-lint -Wno-style -I$K --Mdir "$O/obj" -o vtop \
  $F "$H/vtop.sv" "$H/vtop.cpp" > "$O/build.log" 2>&1 || { grep -m12 rror "$O/build.log"; exit 1; }
