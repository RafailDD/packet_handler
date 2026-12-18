# AGENTS.md — packet_handler

## Project Overview

`packet_handler` is a Verilog RTL module that receives 32-bit words over an
AXI-stream-like handshake, assembles them into packets (8-byte header +
variable-length payload of 1–37 bytes), and emits the payload on a 296-bit
output bus. It also tracks per-stream sequence numbers and pulses
`o_packetLost` when a gap is detected.

- **Language**: Verilog / SystemVerilog (RTL)
- **Main RTL**: `packet_handler.v` — single-file module (DUT)
- **Repo**: <https://github.com/RafailDD/packet_handler>
- **Primary branch**: `claude-main` (also `main`, `jules-experimenting`)
- **License**: MIT (see `LICENSE`)

## Design specification

The **black-box specification** of the DUT is [docs/spec.md](docs/spec.md).
It is the single source of truth for everything observable at the top-level
ports: ports, reset, input/output handshakes, packet format, exact `o_data`
placement for every legal payload length, `o_packetLost` semantics, latency
and throughput bounds, and the behaviour for illegal input. Items still
awaiting an owner decision are tagged `[OPEN]` there and listed in its
"Open questions for the owner" section. Implementation details live in
[docs/design-notes.md](docs/design-notes.md) (design agents only).

## Roles and boundaries

- **VERIFICATION AGENTS** may read only `AGENTS.md`, `docs/spec.md`,
  `docs/vplan.md`, `bugs/`, `verif/` (plus the root `Makefile` and CI
  workflow for tool setup). They never open the RTL or anything derived
  from it: `packet_handler.v`, `macros/`, `synth/`, `flow/`, `edacrux/`,
  `docs/design-notes.md` and other design docs, any diagrams, and the old
  `tests/`. They never change design files. When the DUT disagrees with the
  spec they write `bugs/BUG-NNN.md` and never weaken a check.
- **DESIGN AGENTS** may read `AGENTS.md`, `docs/spec.md`, `docs/vplan.md`,
  `docs/design-notes.md`, `bugs/`, GitHub issues and the design files. They
  never open `verif/` or `tests/`. They fix the RTL to match the spec; when
  spec and bug report disagree they mark the bug "needs spec decision" and
  stop.
- Only the owner changes `docs/spec.md` (pull requests titled "`[spec]` …").
  Pull request titles start with `[spec]`, `[verif]` or `[design]`.
- Bug file format (`bugs/BUG-NNN.md`): first line
  `# BUG-NNN: <feature>: <symptom>`; then Status (open / needs spec decision
  / fixed / verified fixed); Spec section violated; vplan item; How to
  reproduce (exact make command, test, seed); Expected (per spec) vs
  Observed (port-level values and cycle numbers); Minimal stimulus described
  in words; Severity. Never paste testbench code into a bug file, never
  guess about RTL internals.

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
AGENTS.md                     # This rulebook
PROGRESS.md                   # Agent work log / decisions
docs/
  spec.md                     # Black-box specification (single source of truth)
  design-notes.md             # Implementation details (design agents only)
  flow_manager_evaluation.md  #   SiliconCompiler vs Bender/Edalize/LogikBench
  memory_options.md           #   FIFO memory options (flops vs Sky130 SRAM macro)
  tardigrade_evaluation.md    #   Tardigrade synthesis evaluation
.github/workflows/
  ci.yml                      # GitHub Actions CI
  bugs-to-issues.yml          # opens a GitHub issue for each new bugs/BUG-*.md
bugs/                         # verification bug reports (BUG-NNN.md)
verif/                        # verification environment (black-box only)
edacrux/                      # EDACrux flows (LintCrux, SimCrux, WaveCrux, NetCrux)
flow/                         # SiliconCompiler flows
macros/
  sky130_sram_model.v         # simulation model of the Sky130 OpenRAM macro (SRAM=1)
tests/                        # legacy testbenches (design-side, not for verif agents)
synth/                        # Yosys synthesis + OpenSTA flow
wavedrom_diagrams/            # WaveDrom timing diagrams
TerosHDL_diagrams/            # TerosHDL module/FSM docs
sigasi_diagrams/              # Sigasi block diagram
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
| `SRAM=1` | use Sky130 SRAM macro for the input buffering (defines `PH_SKY130_SRAM`) |
| `CLK_PERIOD_NS=<ns>` | synthesis clock target (default 10) |
| `make clean` | remove generated sim/synth/UVM/EDACrux outputs |

Simulation logs go to `tests/logs/` (kept by `make clean`).

## CI Pipeline

`.github/workflows/ci.yml` runs on pushes/PRs to `main`, `jules-experimenting`,
`claude-main` (and `claude-experimenting` only with `[run ci]` in the commit
message), plus manual dispatch. Jobs:

| Job | What it runs |
|---|---|
| `test` | RTL lint, `make cocotb`, `make icarus`, `make verilator`, SRAM=1 variants, xezim 0.11.6 build + `make xezim_uvm`, UVM-on-xezim via SiliconCompiler |
| `verilator-uvm` | `make -C tests/uvm verilator` in `verilator/verilator:v5.052` container, uploads logs + coverage |
| `synthesis` | `make synth` + `make synth_parse` (flops and SRAM=1), uploads reports |
| `siliconcompiler` | lint, sim, cocotb, UVM, syn via `make sc` in the `packet-handler-eda` image |
| `asic` | RTL-to-GDS via `make sc ARGS="asic [--sram]"` (manual dispatch + pushes to `main`/`claude-main` only, ~80 min flops / ~11 min sram) |
| `spec-guards` | PR guards: design/verif separation, no hierarchical DUT references in `verif/`, `[spec]` PR title for `docs/spec.md` changes |

`.github/workflows/bugs-to-issues.yml` runs on pushes to `claude-main` and
opens a GitHub issue (labels `bug`, `verification`) for every new
`bugs/BUG-*.md` that has no `issue:` line, then writes the issue number back
into the file.

All jobs must pass before merging.

## Coding Conventions

- **RTL style** and lint rules are design-side: see
  [docs/design-notes.md](docs/design-notes.md).
- **No proprietary tools**: stick to the FOSS toolchain listed above.
- **Verification agents**: add self-checking tests under `verif/` against
  `docs/spec.md` only; report DUT mismatches in `bugs/`.

## Roadmap (from README)

- [ ] Installation script for OSS Cad Suite, cocotb, and xezim
- [ ] Functional coverage (code coverage exists via `make verilator_uvm`)
- [ ] Receiver-side UVM monitor + reference-model scoreboard (check `o_data`, `o_packetLost`)
- [ ] Explore FPGA targets
- [ ] Synthesis optimization for max clock frequency (SDC + OpenSTA already added; SRAM macro option in `docs/memory_options.md`)
