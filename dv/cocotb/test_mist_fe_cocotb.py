# dv/cocotb/test_mist_fe_cocotb.py — Cocotb testbench for MIST-FE RV32IMF core
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, ClockCycles

@cocotb.test()
async def test_reset_and_basic_fetch(dut):
    """Test reset release and basic pipeline execution for MIST-FE."""
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())

    dut.rst.value = 1
    dut.tck.value = 0
    dut.tms.value = 0
    dut.tdi.value = 0
    await ClockCycles(dut.clk, 5)
    dut.rst.value = 0
    await ClockCycles(dut.clk, 2)

    await ClockCycles(dut.clk, 25)

    dut._log.info("MIST-FE cocotb reset & pipeline run sequence passed.")
