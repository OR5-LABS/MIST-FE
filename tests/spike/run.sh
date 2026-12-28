#!/usr/bin/env bash
# run.sh <spike source> <spike build> <work dir> <first seed> <seeds> <instructions per seed> [wait states: "0 1"]
# MIST-FE against Spike (linked as a library) with random programs, floating point and interrupts included.
set -uo pipefail
S=$(realpath "$1") B=$(realpath "$2") W=$(mkdir -p "$3" && realpath "$3") a=$4 n=$5 N=$6; H=$(cd "$(dirname "$0")" && pwd); export OBJCACHE=; cd "${ROOT:-$H/../..}"; source rtl/files.sh
for w in ${7:-0 1}; do [ -x "$W/wait$w/sim" ] && [ -n "${KEEP:-}" ] || bash "$H/build.sh" "$S" "$B" "$W/wait$w" "$H" "-fno-life -GSTALL=$w -I$K $F" || exit 1; echo "== wait$w"; "$W/wait$w/sim" $a $n $N || exit 1; done
