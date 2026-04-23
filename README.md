# Systolic Array — FPGA Matrix Multiplier

Implements **C = A × B** on the **Digilent Basys3** (Artix-7 `xc7a35tcpg236-1`) using an
8×8 output-stationary systolic array.  Matrices are up to 768×768 with INT8 inputs and
INT32 accumulators.  Built with **Vivado 2023.1**.

---

## Module Hierarchy

```
systolic_top                   Top-level integration wrapper
├── controller                 Tiled-multiply FSM
├── skew_buffer                A-lane input alignment
├── systolic_array             8×8 PE mesh
│   └── pe_cell  [i][j]        Single MAC unit  (×64)
├── bram_sdp  (BRAM A)         Activation rows  — 64-bit × 128
├── bram_sdp  (BRAM B)         Weight rows      — 64-bit × 2048 (ping-pong)
└── bram_c                     Result buffer    — 32-bit × 768

axil_regs                      AXI-Lite control/status registers
                               (present in sources_1 but not instantiated
                                in systolic_top — kept for future integration)
```

---

## Module Descriptions

### `pe_cell` — Processing Element
One node of the systolic mesh.  Each clock cycle (when `en` is high):

```
acc   += a_in * b_in    // INT8 × INT8 → INT32 accumulate
a_out  = a_in           // pass A one column to the right (registered)
b_out  = b_in           // pass B one row downward       (registered)
```

`rst` (synchronous, active-high) zeros `acc`, `a_out`, and `b_out`.  Maps to a single
DSP48A1 block on Artix-7.

---

### `systolic_array` — 8×8 PE Mesh
Generates an N×N grid of `pe_cell` instances wired so that:

- **A values** enter from the left (`a_in[i]`) and ripple **rightward** across row `i`.
- **B values** enter from the top (`b_in[j]`) and ripple **downward** through column `j`.

After N enabled clock cycles, `PE[i][j]` holds the partial dot product
`Σ_k A[i][k]·B[k][j]` for the current tile.  Results are exposed as a flat
`N·N·32`-bit bus `acc_out` in row-major order.

---

### `skew_buffer` — A-Lane Input Alignment
A values must meet B values at the right PE at the right time.  Because an A value
entering row `i` takes `j` hops to reach column `j`, and a B value entering column `j`
takes `i` hops to reach row `i`, lane `i` of the A input is delayed by **`i` flip-flop
stages**:

| Lane | Delay |
|------|-------|
| 0    | 0 cycles (wire) |
| 1    | 1 cycle |
| …    | … |
| N−1  | N−1 cycles |

Total flip-flops: N(N−1)/2 = **28 FFs** for N=8.  B is pre-skewed in software before
the DMA transfer, so no hardware skew buffer is needed on the B side.

---

### `controller` — Tiled-Multiply FSM
Breaks the full 768×768 multiply into **9 216 tiles** (96 k-tiles × 96 n-tiles, each
8×8) and drives the array through a 6-state FSM:

```
IDLE ──(start)──► LOAD ──► RUN ──(run_cnt == N-1)──► DRAIN
 ▲                                                        │
 │                                           (drain_cnt == 2N-2)
 │                                                        ▼
 └──────────(all tiles done)─────── DONE ◄── ACCUM ◄─────┘
```

| State | Duration   | Action |
|-------|-----------|--------|
| IDLE  | —          | Wait for `start` pulse |
| LOAD  | 1 cycle    | Assert `clear=1` → zero all PE accumulators; `en=1` loads first data |
| RUN   | N cycles   | `en=1`, `clear=0`; feeds one A column and one B row tile into the array |
| DRAIN | 2N−2 cycles| `en=0`; last values ripple through the N-deep pipeline to PE[N-1][N-1] |
| ACCUM | N² cycles  | Read N² results from `acc_out`, add to existing partial sums in BRAM C, write back |
| DONE  | —          | Assert `done=1`; wait for `done_ack` then return to IDLE |

**BRAM C read-modify-write timing**: `rd_addr_c` is issued one cycle ahead of
`wr_addr_c` to absorb the one-cycle BRAM read latency.  `wr_en_c` is gated by a
one-cycle-delayed `state_d == ACCUM` so the first write lands exactly when `rd_data_c`
is valid.

---

### `bram_sdp` — Generic Simple Dual-Port BRAM
Parameterized SDP BRAM (`DATA_WIDTH`, `DEPTH`; address width auto-computed via
`$clog2`).  Port A is write-only; Port B is read-only with a one-cycle output register.
`(* ram_style = "block" *)` forces Vivado to use physical RAMB18/36 blocks.

Used for both **BRAM A** and **BRAM B** with different parameter sets.

---

### `bram_c` — C-Matrix Result Buffer
Stores 768 INT32 accumulator results with **two independent read ports**:

- **Port 1** (controller): always-active synchronous read + synchronous write — used for
  partial-sum read-modify-write during ACCUM.
- **Port 2** (ARM/host): gated by `arm_rd_en` — allows the host to read results without
  stalling the controller pipeline.

---

### `axil_regs` — AXI-Lite Control Registers *(standalone, not wired into systolic_top)*
Minimal AXI4-Lite slave exposing three 32-bit registers:

| Offset | Write | Read |
|--------|-------|------|
| `0x0`  | bit[0] → one-cycle `start` pulse | bit[0] = `done` |
| `0x4`  | `base_addr_a` (DMA base for A)  | readback |
| `0x8`  | `base_addr_b` (DMA base for B)  | readback |

Handles skewed AW/W arrival correctly using internal staging registers.

Currently **not instantiated** in `systolic_top`.  `systolic_top` exposes `start_in`,
`done_out`, `dma_*`, and `arm_rd_*` as plain ports instead; the expectation is that an
external Vivado AXI wrapper (or a custom top) drives those ports directly.  `axil_regs`
is kept in `sources_1` as a ready-made shim for when AXI-Lite integration is needed.

---

## Dataflow

```
                    ┌─────────────────────────────────────────────────────┐
                    │                   systolic_top                       │
  start_in ────────►│──► controller ◄── done_ack (auto, 1-cycle pulse)    │
  done_out ◄────────│◄── done                                             │
                    │       │ en / clear / rd_addr_a/b/c / wr_* / acc_out │
                    │       ▼          ▼               ▼                  │
                    │   bram_sdp    bram_sdp         bram_c               │
                    │   (BRAM A)    (BRAM B)         (result)             │
                    │      │    ping-pong │            ▲   │ arm port     │
  dma_a_wr ────────►│      │             │    wr_data ─┘   └──────────────┼─► arm_rd_data
  dma_b_wr ────────►│      │             │                                │
  arm_rd_en ────────►│     ▼             ▼                                │
  arm_rd_addr ──────►│  skew_buffer  (b direct)                           │
                    │     │                                               │
                    │     ▼                                               │
                    │  systolic_array (8×8 PE mesh)                       │
                    │     └── acc_out ──► controller                      │
                    └─────────────────────────────────────────────────────┘

  axil_regs  (in sources_1, not connected — placeholder for AXI-Lite wrap)
```

### Step-by-step

1. **Load A** — DMA writes activation matrix rows into BRAM A (64-bit words,
   8 INT8 elements per row, depth 128 covering 96 k-tiles × 8 rows… rounded up).

2. **Load B (ping-pong)** — DMA writes weight matrix rows into the *inactive* BRAM B
   bank (`~ping_pong_sel` as the MSB of `wr_addr`).  The controller reads from the
   *active* bank (`ping_pong_sel` as MSB of `rd_addr`).  `ping_pong_sel` flips on
   `done_tile` so loading and computation overlap.

3. **Tile loop** (controller FSM, 9 216 iterations):
   - **LOAD**: `clear` resets all 64 PE accumulators in one cycle; `en` feeds the first
     data word into the skew buffer.
   - **RUN** (8 cycles): controller increments `rd_addr_a` and `rd_addr_b` each cycle.
     BRAM A delivers one 64-bit row of A; the skew buffer staggers lanes 0–7 by 0–7
     cycles so `A[i][k]` aligns with `B[k][j]` at `PE[i][j]`.  BRAM B delivers the
     corresponding 64-bit B row directly to `b_in`.
   - **DRAIN** (14 cycles): `en` de-asserted; the last data values propagate through the
     7-deep horizontal and vertical pipelines until `PE[7][7]` has its final value.
   - **ACCUM** (64 cycles): the controller reads the flat `acc_out` bus one word at a
     time.  For each of the 64 PEs it issues a BRAM C read one cycle early, then adds
     `acc_out[pe]` to the returned partial sum and writes the result back.  This
     accumulates contributions from successive k-tiles.

4. **DONE** — after all tiles, `done` is asserted.  `axil_regs` reflects this on the
   AXI-Lite status register.

5. **Host reads C** — the host drives `arm_rd_en` / `arm_rd_addr` directly on
   `systolic_top`'s ports, which connect to port 2 of `bram_c`, returning one INT32
   result per cycle.

---

## Parameters

| Parameter | Default | Meaning |
|-----------|---------|---------|
| `N`       | 8       | Systolic array dimension (N×N PEs) |
| `K`       | 768     | Inner dimension of A (columns of A / rows of B) |
| `N_MAT`   | 768     | Outer dimension (columns of B / rows/cols of C) |
| `DW`      | 8       | Input data width (INT8) |
| `AW`      | 32      | Accumulator width (INT32) |

Derived constants: `K_TILES = K/N = 96`, `N_TILES = N_MAT/N = 96`.

---

## Resource Estimates (Basys3 xc7a35t)

| Resource | Used | Available |
|----------|------|-----------|
| DSP48A1  | 64 (one per PE) | 90 |
| BRAM (18Kb equiv.) | ~6 (A + B + C) | 100 |
| Flip-flops (skew) | 28 | 41 600 |

---

## Build

```bash
# Open in Vivado GUI
vivado systolic_array.xpr

# Non-interactive synthesis
vivado -mode batch -source run_synth.tcl

# Inside Vivado Tcl console
launch_runs synth_1
wait_on_run synth_1
launch_runs impl_1 -to_step write_bitstream
wait_on_run impl_1
```

Simulation testbenches are in `sim_1/`; run with XSim via **Flow → Run Simulation** in
the GUI or `launch_simulation` in the Tcl console.
