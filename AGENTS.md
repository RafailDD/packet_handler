# AGENTS.md — packet_handler

## Project Overview

`packet_handler` is a Verilog RTL module that receives 32-bit words over an
AXI-stream-like handshake, assembles them into packets (8-byte header +
variable-length payload), parses the header fields (`msgLength`, `streamId`,
`seqNumber`), and emits the payload on a 296-bit output bus. It also tracks
per-stream sequence numbers and pulses `o_packetLost` when a gap is detected.

- **Language**: Verilog / SystemVerilog (RTL)
- **Main RTL**: `packet_handler.v` — single-file module with a 256-deep input
  FIFO, a one-hot 4-state output FSM, and per-stream sequence tracking
- **Repo**: <https://github.com/RafailDD/packet_handler>
- **Primary branch**: `claude-main` (also `main`, `jules-experimenting`)
- **License**: MIT (see `LICENSE`)

## FOSS / Open-Source Tooling Philosophy

This project is built around **free and open-source tools**. Prefer them for
every flow; do not introduce proprietary tools:

| Purpose | Tool |
|---|---|
| Lint / fast sim | **Verilator** (`--lint-only -Wall`, `--binary`) |
| Event-driven sim | **Icarus Verilog** (`iverilog`/`vvp`) |
| Python testbench | **cocotb** 2.x |
| Synthesis | **Yosys** (Sky130 HD standard cells, timing-driven ABC) |
| Static timing analysis | **OpenSTA** |
| Place & route | **OpenROAD** (via SiliconCompiler `asic` flow) |
| UVM simulation | **xezim** 0.11.6 (Rust) and **Verilator** v5.052+ |
| Flow orchestration | **SiliconCompiler** 0.38.10 (`flow/sc_flow.py`) |
| Lint aggregation | **LintCrux** (Verilator, slang, Verible, Yosys, svlint, CDC) |
| Regression runner | **SimCrux** (4 suites, 10 tests) |
| Waveforms | **GTKWave** (`.vcd` / `.fst`) |
| Diagrams | **TerosHDL**, **Sigasi**, **WaveDrom** |
| Additional front-end | **EDACrux** suite (LintCrux / SimCrux / WaveCrux / NetCrux) |

## Repository Layout

```
packet_handler.v              # Main RTL module (DUT) — single file
Makefile                      # Unified entry point for every flow (run `make` for help)
LICENSE                       # MIT
.github/workflows/ci.yml       # GitHub Actions CI (5 jobs: test, verilator-uvm, synthesis, siliconcompiler, asic)
docs/                         # Evaluations and design notes
  flow_manager_evaluation.md  #   SiliconCompiler vs Bender/Edalize/LogikBench
  memory_options.md           #   FIFO memory options (flops vs Sky130 SRAM macro)
  tardigrade_evaluation.md    #   Tardigrade synthesis evaluation
edacrux/                      # EDACrux flows (LintCrux, SimCrux, WaveCrux, NetCrux)
flow/                         # SiliconCompiler flows
  sc_flow.py                  #   one design description, every flow: lint/sim/cocotb/uvm/syn/asic
  tools/                      #   project SC tasks: UVM (Verilator, xezim), Tardigrade
  Dockerfile                  #   packet-handler-eda image: sc_runner + cocotb + z3
macros/
  sky130_sram_model.v         #   simulation model of the Sky130 OpenRAM macro (SRAM=1)
tests/
  tb_smoke.v                  #   legacy Verilog smoke test (visual inspection)
  tb_basic_sv.sv              #   standalone SystemVerilog TB (Icarus-compatible)
  tb_uvm_sv.sv                #   pure SV "UVM-style" OOP TB (Verilator)
  tb_cocotb.py                #   cocotb test suite (8 registered tests, self-checking)
  benchmark.py                #   Python micro-benchmark (not a hardware test)
  README.md                   #   Verification environment guide
  uvm/                        #   standard IEEE 1800.2 UVM environment
    tb_top.sv                 #     self-contained UVM testbench (the only compiled file)
    Makefile                  #     xezim and Verilator UVM flows
    verilator.vlt             #     Verilator lint/coverage waivers
    env/, seq/, tests/, packet_if.sv  # split-out copies (keep in sync with tb_top.sv)
synth/
  synth.tcl                   #   Yosys synthesis script (Sky130 HD, timing-driven ABC)
  packet_handler.sdc          #   timing constraints (clock, I/O delays)
  sta.tcl                     #   OpenSTA script
  scripts/synth_parse.py      #   summarizes synth + STA logs (area, WNS, TNS, Fmax)
wavedrom_diagrams/            # WaveDrom timing diagrams
TerosHDL_diagrams/            # TerosHDL module/FSM docs (STALE — predates the FIFO)
sigasi_diagrams/              # Sigasi block diagram (STALE — predates the FIFO)
```

## Build & Verification Commands

All flows are driven from the root `Makefile`. Run `make` (no arguments) to
print the full target list. Note: with cocotb installed, `make help` is
intercepted by cocotb's own help — use plain `make` instead.

### Simulation

```bash
verilator --lint-only -Wall packet_handler.v   # lint (run by CI)
make cocotb                                    # cocotb suite on Icarus (8 tests)
make icarus [TB=tb_basic_sv|tb_smoke]           # Icarus Verilog flow
make verilator [TB=tb_uvm_sv|tb_basic_sv|tb_smoke]  # Verilator flow
make xezim_uvm                                  # UVM on xezim 0.11.6
make verilator_uvm [UVM_TESTNAME=..] [SEED=..] [COV=0]  # UVM on Verilator v5.052+
make verilator_uvm_all                           # every UVM test
```

### Synthesis & STA

```bash
make synth [CLK_PERIOD_NS=10] [SRAM=1]   # Yosys + OpenSTA, Sky130 HD
make sta                                 # OpenSTA on existing netlist
make synth_parse                         # area / WNS / TNS / Fmax summary
```

### SiliconCompiler flows (Docker-based)

```bash
make sc_image                                          # build toolchain image once
make sc ARGS="lint"
make sc ARGS="sim --tool icarus --tb tb_smoke"
make sc ARGS="cocotb --tool verilator"
make sc ARGS="uvm --tool verilator"                    # or --tool xezim
make sc ARGS="syn --clk 8"                             # Yosys + OpenSTA, all corners
make sc ARGS="asic --sram"                             # full RTL-to-GDS on Sky130
```

### EDACrux flows

```bash
make lintcrux [SRAM=1] [LINT_GATE=1]   # 6-engine lint report (SARIF + HTML)
make simcrux [SIMCRUX_FILTER=..]        # regression: 4 suites, 10 tests
make wavecrux                         # open waveforms
make netcrux                          # open schematic
```

### Common options

| Option | Effect |
|---|---|
| `WAVE=1` | dump waveforms (`.vcd` / `.fst`) |
| `GUI=1` | implies `WAVE=1`, opens GTKWave after run |
| `TB=<name>` | select testbench for `icarus` / `verilator` |
| `SRAM=1` | use Sky130 SRAM macro for FIFO (defines `PH_SKY130_SRAM`) |
| `CLK_PERIOD_NS=<ns>` | synthesis clock target (default 10) |
| `make clean` | remove generated sim/synth/UVM/EDACrux outputs |

Simulation logs go to `tests/logs/` (kept by `make clean`).

## CI Pipeline

`.github/workflows/ci.yml` runs on pushes/PRs to `main`, `jules-experimenting`,
`claude-main` (and `claude-experimenting` only with `[run ci]` in the commit
message), plus manual dispatch. Five jobs:

| Job | What it runs |
|---|---|
| `test` | RTL lint, `make cocotb`, `make icarus`, `make verilator`, SRAM=1 variants, xezim 0.11.6 build + `make xezim_uvm`, UVM-on-xezim via SiliconCompiler |
| `verilator-uvm` | `make -C tests/uvm verilator` in `verilator/verilator:v5.052` container, uploads logs + coverage |
| `synthesis` | `make synth` + `make synth_parse` (flops and SRAM=1), uploads reports |
| `siliconcompiler` | lint, sim, cocotb, UVM, syn via `make sc` in the `packet-handler-eda` image |
| `asic` | RTL-to-GDS via `make sc ARGS="asic [--sram]"` (manual dispatch + pushes to `main`/`claude-main` only, ~80 min flops / ~11 min sram) |

All jobs must pass before merging.

## Coding Conventions

- **RTL style**: Single-file module (`packet_handler.v`), one-hot FSM encoding,
  async-asserted active-low reset (`i_rst_n`). Memory arrays are written from
  reset-free always blocks for RAM inference; validity flags (`tracker_valid`)
  are reset explicitly.
- **Lint-clean**: Must pass `verilator --lint-only -Wall` with zero errors.
  Use `/* verilator lint_off ... */` pragmas sparingly for intentional
  constructs (e.g., `TIMESCALEMOD`, `UNUSEDSIGNAL`).
- **Header comments**: RTL files start with a block comment describing the
  module, interfaces, and synthesis notes.
- **FIFO memory**: Default is a behavioral model; `PH_SKY130_SRAM` define
  swaps in the Sky130 OpenRAM macro. The RTL never changes between builds —
  only `ph_fifo_mem`'s body does.
- **Testbenches**: Add new tests to the cocotb suite (`tests/tb_cocotb.py`) for
  self-checking randomized/edge-case tests. Keep `tests/uvm/tb_top.sv` and its
  split-out copies in `env/`, `seq/`, `tests/` in sync.
- **No proprietary tools**: Stick to the FOSS toolchain listed above.
- **Docs**: The TerosHDL/Sigasi diagrams are stale (pre-FIFO); regenerate them
  from current RTL before relying on them.

## Packet Format

| Field | Size | Range | Notes |
|---|---|---|---|
| `msgLength` | 2 bytes | 9–45 | Total packet size (header + data) in bytes |
| `streamId` | 2 bytes | 1–32 | Identifies the stream |
| `seqNumber` | 4 bytes | starts at 1 | Increments per packet per stream |

All fields are **little-endian**. Header is 8 bytes; payload follows.
Bytes are sent MSB-first on the 32-bit `i_data` word.

## Known Testbench Limitations

- `tb_basic_sv` and `tb_uvm_sv` print PASSED unconditionally (no output comparison).
- Only the **cocotb suite** checks `o_data` correctness.
- The UVM scoreboard only checks input-side header fields (not DUT outputs).
- `test_fifo_full_backpressure` and `test_max_length_packet` in `tb_cocotb.py`
  are missing the `@cocotb.test()` decorator and are not run.

## Roadmap (from README)

- [ ] Installation script for OSS Cad Suite, cocotb, and xezim
- [ ] Functional coverage (code coverage exists via `make verilator_uvm`)
- [ ] Receiver-side UVM monitor + reference-model scoreboard (check `o_data`, `o_packetLost`)
- [ ] Explore FPGA targets
- [ ] Synthesis optimization for max clock frequency (SDC + OpenSTA already added; SRAM macro option in `docs/memory_options.md`)
