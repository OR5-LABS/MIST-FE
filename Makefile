# Makefile -- top-level entry point for MIST-FE workflows

.PHONY: all sim cosim fptest roundtest privtest fpu rvfi debug test clean help

all: sim

sim:
	./build.sh sim

cosim:
	./build.sh cosim

fptest:
	./build.sh fptest

roundtest:
	./build.sh roundtest

privtest:
	./build.sh privtest

fpu:
	./build.sh fpu

rvfi:
	./build.sh rvfi

debug:
	./build.sh debug

test:
	./run_tests.sh

clean:
	./build.sh clean
	rm -rf sim/

help:
	@echo "MIST-FE Build & Test Targets:"
	@echo "  make              compile RTL & run self-checking smoke test"
	@echo "  make cosim        run lockstep co-simulation against golden ISA model"
	@echo "  make fptest       run directed floating-point instruction suite"
	@echo "  make roundtest    run directed dynamic-rounding & FCSR trap suite"
	@echo "  make privtest     run directed privileged-architecture suite"
	@echo "  make fpu          check the FPU against stored TestFloat vectors"
	@echo "  make rvfi         validate RISC-V Formal Interface trace"
	@echo "  make debug        test JTAG DTM & Debug Module"
	@echo "  make test         run full regression battery against tests/expected.txt"
	@echo "  make clean        clean simulation and build artifacts"
