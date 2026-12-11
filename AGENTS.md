# AGENTS.md — packet_handler

## Project Overview

`packet_handler` is a Verilog RTL module that receives 32-bit words over an
AXI-stream-like handshake, assembles them into packets (8-byte header +
variable-length payload), parses the header fields (`msgLength`, `streamId`,
`seqNumber`), and emits the payload on a 296-bit output bus. It also tracks
per-stream sequence numbers and pulses `o_packetLost` when a gap is detected.

- **Language**: Verilog / SystemVerilog (RTL)
- **Main RTL**: `packet_handler.v` (single-file module, one-hot 4-state FSM + 256-deep input FIFO)
- **Repo**: <https://github.com/RafailDD/packet_handler>
- **Default branch**: `jules-experimenting`

## FOSS Tooling Philosophy

This project prioritizes **free and open-source software** for all flows.
Use these tools; do not introduce proprietary ones:

| Purpose | Tool |
|---|---|
| Lint / fast sim | **Verilator** |
| Event-driven sim | **Icarus Verilog** (`iverilog`/`vvp`) |
| Python testbench | **cocotb** |
| Synthesis | **Yosys** (targeting Sky130 HD standard cells) |
| UVM simulation | **xezim** (Rust-based, supports IEEE 1800.2 UVM) |
| Waveforms | **GTKWave** (`.vcd` files) |
| Diagram generation | **TerosHDL**, **Wavedrom** |

## Repository Layout

```
packet_handler.v              # Main RTL module (DUT)
Makefile                      # Unified entry point for all flows
.github/workflows/ci.yml       # CI pipeline (lint + all sim flows + xezim UVM)
tests/
  tb_smoke.v                  # Legacy Verilog smoke test
  tb_basic_sv.sv             # Standalone SystemVerilog TB (Icarus-compatible)
  tb_uvm_sv.sv                # Pure SV "UVM-style" OOP TB (Verilator-compatible)
  tb_cocotb.py                # Python/cocotb randomized testbench
  benchmark.py                # Python micro-benchmark for bitwise word combining
  uvm/                        # Full IEEE 1800.2 UVM environment (xezim flow)
    Makefile                  # Downloads UVM lib + runs xezim
    tb_top.sv, env/, seq/, tests/
synth/
  synth.tcl                   # Yosys synthesis script (Sky130 HD)
  scripts/synth_parse.py      # Parses Yosys log into a summary report
TerosHDL_diagrams/            # Auto-generated module/FSM diagrams
sigasi_diagrams/              # Sigasi Visual HDL exports
wavedrom_diagrams/            # WaveDrom timing diagrams
```

## Build & Verification Commands

All flows are driven through the root `Makefile`. Run `make help` for the
full list.

```bash
# Lint only
verilator --lint-only -Wall packet_handler.v

# Cocotb flow (Python testbench, Icarus backend)
make cocotb

# Icarus Verilog flow (default TB=tb_basic_sv)
make icarus [TB=tb_smoke]

# Verilator flow (default TB=tb_uvm_sv)
make verilator [TB=tb_uvm_sv]

# Full UVM via xezim (requires xezim installed, see tests/uvm/README.md)
make xezim_uvm

# Synthesis (Yosys + Sky130 HD)
make synth
make synth_parse    # summarize synthesis log

# Benchmark
make benchmark

# Waveforms: append WAVE=1 for .vcd, GUI=1 to auto-open in GTKWave
make icarus TB=tb_smoke WAVE=1
make verilator GUI=1

# Clean all generated artifacts
make clean
```

Simulation logs are written to `tests/logs/`.

## CI Pipeline

The CI (`.github/workflows/ci.yml`) runs on pushes/PRs to `main` and
`jules-experimenting`. Steps:

1. `verilator --lint-only -Wall packet_handler.v`
2. `make cocotb`
3. `make icarus`
4. `make verilator`
5. Build xezim from source, then `make xezim_uvm`

All steps must pass before merging.

## Coding Conventions

- **RTL style**: Single-file module, one-hot FSM encoding, async-asserted
  active-low reset (`i_rst_n`). Memory arrays are written from reset-free
  always blocks for RAM inference; validity flags are reset explicitly.
- **Lint-clean**: Code must pass `verilator --lint-only -Wall` with no
  errors. Use `/* verilator lint_off ... */` pragmas sparingly for
  intentional constructs (e.g., `TIMESCALEMOD`, `UNUSEDSIGNAL`).
- **Header comments**: Every RTL file starts with a block comment describing
  the module, its interfaces, and synthesis notes.
- **Testbenches**: Prefer adding new tests to the existing flows (cocotb for
  randomized/edge-case, SV TB for directed). Keep testbench files in `tests/`.
- **No proprietary tools**: Stick to the FOSS toolchain listed above.

## Packet Format

| Field | Size | Range | Notes |
|---|---|---|---|
| `msgLength` | 2 bytes | 9–45 | Total packet size (header + data) in bytes |
| `streamId` | 2 bytes | 1–32 | Identifies the stream |
| `seqNumber` | 4 bytes | starts at 1 | Increments per packet per stream |

All fields are **little-endian**. Header is 8 bytes; payload follows.

## Roadmap (from README)

- [ ] Add project file structure docs
- [ ] Explore OSS ASIC flows (OSS Cad Suite, OpenROAD, ProjectF)
- [ ] Installation script for OSS Cad Suite, cocotb, xezim
- [ ] Functional coverage collection
- [ ] FPGA target exploration
- [ ] Synthesis optimization for max clock frequency
