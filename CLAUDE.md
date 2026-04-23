# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

This is a Xilinx Vivado FPGA project implementing a systolic array, targeting the **Digilent Zybo Z7-10** development board (Zynq-7000: `xc7z010clg400-1`). The project was created with Vivado 2023.1.

## Vivado Workflow

All build, synthesis, and implementation steps are performed through Vivado GUI or Tcl commands.

**Open project in GUI:**
```
vivado systolic_array.xpr
```

**Run synthesis via Tcl (non-interactive):**
```
vivado -mode batch -source run_synth.tcl
```

**Common Tcl commands inside Vivado:**
```tcl
# Synthesize
launch_runs synth_1
wait_on_run synth_1

# Implement
launch_runs impl_1 -to_step write_bitstream
wait_on_run impl_1

# Run simulation
launch_simulation
```

**Simulation:** XSim is the active simulator. Testbenches go in the `sim_1` fileset.

## Project Structure

Source files belong in these Vivado filesets (add via Vivado GUI or `add_files` Tcl command):
- **RTL design sources** (`.v`, `.sv`, `.vhd`) → `sources_1` fileset
- **Pin/timing constraints** (`.xdc`) → `constrs_1` fileset
- **Simulation testbenches** → `sim_1` fileset

## Architecture Notes

A systolic array is a pipelined array of processing elements (PEs) that pass data between neighbors. For an N×M matrix multiply systolic array:
- Each PE computes a multiply-accumulate (MAC): `acc += a * b`
- Data flows: A values propagate right across rows, B values propagate down columns
- Results accumulate locally in each PE then output when computation is complete
- The design is highly regular and maps well to FPGA DSP48 primitives on Zynq-7000

The Zybo Z7-10 (xc7z010) has: 17.6K LUTs, 80 DSP48E1 blocks, 2.1Mb BRAM — size the array accordingly.
