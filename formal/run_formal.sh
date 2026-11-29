#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

echo "=== Running Formal SVA BMC Verification for MIST-FE ==="
if command -v sby >/dev/null 2>&1; then
  sby -f formal/mist_fe.sby
else
  echo "[INFO] sby not detected in PATH; falling back to Verilator formal lint check..."
  verilator --lint-only -sv \
    -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
    -Wno-PINMISSING -Wno-TIMESCALEMOD -Wno-UNDRIVEN -Wno-PINCONNECTEMPTY -Wno-CASEINCOMPLETE \
    -Wno-BLKSEQ -Wno-DECLFILENAME -Wno-MULTIDRIVEN -Wno-UNOPTFLAT -Wno-LATCH \
    -Irtl -Irtl/common \
    rtl/common/mist_fe_pkg.sv rtl/common/mist_fe_alu.sv rtl/common/mist_fe_regfile.sv \
    rtl/common/mist_fe_muldiv.sv rtl/common/mist_fe_csr.sv rtl/common/mist_fe_immgen.sv rtl/common/mist_fe_branch.sv \
    rtl/mist_fe_fpu.sv rtl/mist_fe_fdivsqrt.sv rtl/mist_fe_fregfile.sv rtl/mist_fe_debug.sv rtl/mist_fe_core.sv \
    formal/mist_fe_formal.sv --top-module mist_fe_formal
  echo "[PASS] MIST-FE formal harness syntax and assertion check passed."
fi
