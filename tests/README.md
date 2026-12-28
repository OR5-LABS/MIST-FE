# Tests of MIST-FE against reference models

`./run_tests.sh` in the main directory runs the regression. The set-ups here compare the core with TestFloat, the Sail reference
model and Spike. They are directed and random tests, not a proof. Results are in `results/`, with the commit they belong to.

| Path | Purpose |
| :--- | :--- |
| `fpu/` | The two arithmetic units against Berkeley TestFloat vectors |
| `act/` | The core with a 16 MB RAM and test devices, for the RISC-V Architectural Certification Tests; `mkconfig.py` lists the architectural choices |
| `riscv-tests.sh` | The upstream `riscv-tests` |
| `spike/` | Random programs with FP instructions and interrupts on the core and on Spike, compared after every instruction, with and without wait states |
| `spike/bugs.py` | Plants bugs in copies of the RTL, one at a time, and checks that the tests find them |

`$W` is a work directory on a file system that can execute files.

**TestFloat** (Release 3e, with SoftFloat, both built with `SPECIALIZE_TYPE=RISCV`), `$TF` is its build directory:

```bash
TF=$TF tests/fpu/run.sh full
```

**Architecture tests**: riscv-arch-test `ff048d2af0f435591255c37d2cd07a2f4b2b7c26` (`$ACT`) with its Python packages, Sail RISC-V model 0.17.1, GCC 15:

```bash
tests/act/build.sh $W/vt
python3 tests/act/mkconfig.py $ACT $W/cfg <gcc prefix> <sail_riscv_sim>
(cd $ACT && CONFIG_FILES=$W/cfg/test_config.yaml WORKDIR=$W/actwork make)
tests/act/run.sh $W/vt/obj/vtop $W/actwork/mist-fe/elfs $W/results
```

**Spike** (`7d673bdd2582a39e39d128167c80d0e068124f5d`, built as static libraries): first seed, number of seeds, instructions for each seed.

```bash
tests/spike/run.sh $SPIKE $SPIKE/build $W/spike 1 1000 8000
tests/spike/bugs.py $SPIKE $SPIKE/build $W/bugs
```

The bench compares the address, the register result, all f registers, `fcsr`, the memory writes and the trap state. `mhpmcounter3` to `6` and
their event registers, which read as zero in Spike, are compared with a small model. Differences that the specification allows are counted and
printed by name.
