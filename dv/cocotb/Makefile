# dv/cocotb/Makefile — cocotb + Verilator verification for MIST-FE
TOPLEVEL_LANG = verilog
SIM ?= verilator
TOPLEVEL = mist_fe_soc
MODULE = test_mist_fe_cocotb
override VLT_VERSION := 5.049

ROOT := $(abspath ../..)
R := $(ROOT)/rtl
C := $(ROOT)/rtl/common

VERILOG_SOURCES = \
	$(C)/mist_fe_pkg.sv \
	$(C)/mist_fe_alu.sv \
	$(C)/mist_fe_regfile.sv \
	$(C)/mist_fe_muldiv.sv \
	$(C)/mist_fe_csr.sv \
	$(C)/mist_fe_immgen.sv \
	$(C)/mist_fe_branch.sv \
	$(R)/mist_fe_fpu.sv \
	$(R)/mist_fe_fdivsqrt.sv \
	$(R)/mist_fe_fregfile.sv \
	$(R)/mist_fe_debug.sv \
	$(R)/mist_fe_core.sv \
	$(R)/mist_fe_soc.sv

EXTRA_ARGS += -I$(R) -I$(C) \
	--timing --coverage-line \
	-Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINMISSING -Wno-TIMESCALEMOD -Wno-UNDRIVEN -Wno-PINCONNECTEMPTY -Wno-CASEINCOMPLETE -Wno-BLKSEQ -Wno-DECLFILENAME -Wno-MULTIDRIVEN -Wno-UNOPTFLAT -Wno-LATCH

PLUSARGS += +verilator+coverage+file+$(ROOT)/sim/cov_cocotb.dat

include $(shell cocotb-config --makefiles)/Makefile.sim
