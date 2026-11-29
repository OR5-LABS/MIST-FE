# Makefile -- top-level entry point for MIST-FE workflows

.PHONY: all sim cosim fptest roundtest rvfi debug dhrystone coremark bench isa test clean help formal cocotb rand-cosim coverage

formal:
	bash formal/run_formal.sh

cocotb:
	$(MAKE) -C dv/cocotb

rand-cosim:
	python3 dv/riscv_dv/gen_and_cosim.py --seeds 5

coverage:
	bash tests/run_coverage.sh

all: sim

sim:
	./build.sh sim

cosim:
	./build.sh cosim

fptest:
	./build.sh fptest

roundtest:
	./build.sh roundtest

rvfi:
	./build.sh rvfi

debug:
	./build.sh debug

dhrystone:
	./build.sh dhrystone

coremark:
	./build.sh coremark

bench:
	$(MAKE) -C bench all

isa:
	./run_isa.sh

test:
	./run_tests.sh

clean:
	./build.sh clean
	$(MAKE) -C bench clean
	rm -rf sim/ build/isa/

help:
	@echo "MIST-FE Build & Test Targets:"
	@echo "  make              compile RTL & run self-checking smoke test"
	@echo "  make cosim        run lockstep co-simulation against golden ISA model"
	@echo "  make fptest       run directed floating-point instruction suite"
	@echo "  make roundtest    run directed dynamic-rounding & FCSR trap suite"
	@echo "  make rvfi         validate RISC-V Formal Interface trace"
	@echo "  make debug        test JTAG DTM & Debug Module"
	@echo "  make dhrystone    run Dhrystone 2.1 benchmark (cycle-accurate Verilator)"
	@echo "  make coremark     run EEMBC CoreMark benchmark (cycle-accurate Verilator)"
	@echo "  make bench        build all Verilator benchmark binaries"
	@echo "  make isa          run official riscv-tests ISA suite"
	@echo "  make test         run full regression battery against tests/expected.txt"
	@echo "  make clean        clean simulation and build artifacts"
