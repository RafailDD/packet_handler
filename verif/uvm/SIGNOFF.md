# Verification Sign-off — packet_handler V9

Date: 2026-12-23

Status: **local functional verification and PR run 51363882263 CI passed.
Design-only code coverage is reported separately; complete code coverage is not
claimed. The `claude-main` push-only closure gate is configured but has not run.**

## Specification baseline and boundaries

- Started from `claude-main` commit `879c5fe625587e0aac833cbadaad432097cc5c89`.
- Checks remain derived from the black-box specification. No RTL, macro source,
  design-derived source, legacy `tests/`, or `docs/spec.md` content was opened
  or changed.
- Annotated coverage HTML was not opened. Only numeric Verilator coverage data
  was processed; reports contain counts and line numbers, not source text or
  hierarchical point names.

## Local SRAM regression and closure

Tooling: OSS CAD Suite 2026-12-22, Verilator 5.055, `-j 2`, C++ `-O0`, no
Docker. The memory-heavy code-coverage build was left to CI. Builds and runs
were backgrounded and monitored with short commands.

- `SKIP_COV_BUILD=1 make -C verif/uvm regress SEEDS=5 SRAM=1` passed all 51
  registered tests for seeds 1–5: **255/255 PASS**, with zero known-fail,
  XPASS, or unexpected-failure rows.
- `make -C verif/uvm coverage-closure check-cov SRAM=1` passed
  `test_stress_cross_exhaustive` with seed 1: **18,976 legal packets** and
  **18,944/18,944** L × streamId × seq-delta × ready-pattern combinations.
- The closed SRAM merge reports **19,603/19,603 required functional bins hit
  (100%)**. Every test and expected port behavior remained unchanged.
- `known_failures.txt` contains zero entries. No SRAM-only mismatch was found,
  so no BUG-500 through BUG-599 file was opened.
- The earlier flop-build result remains **1,020/1,020 PASS** over seeds 1–20,
  with the same 19,603/19,603 closed required-bin total.

## Design-only code coverage

`verif/uvm/scripts/design_cov.py` merges the numeric Verilator points by their
coverage identity, filters them by source path, and reports line, branch,
toggle, and expression totals. The flop build reports `packet_handler.v` only;
the SRAM build additionally reports `macros/`.

Current PR artifacts each merge 255 numeric `code_*.dat` files. The flop build
reports these `packet_handler.v` totals:

- **Line: 28/30 (93.3%)**; 2 uncovered points at lines 260, 391.
- **Branch: 57/60 (95.0%)**; 3 uncovered points at lines 155, 245, 256.
- **Toggle: 1,042/1,154 (90.3%)**; 112 uncovered points at unique lines 82,
  94, 183, 185, 186, 203, 205, 206, 279, 280.
- **Expression: 53/53 (100.0%)**; no uncovered points.

The SRAM build reports these `packet_handler.v` totals:

- **Line: 28/30 (93.3%)**; 2 uncovered points at lines 260, 391.
- **Branch: 57/60 (95.0%)**; 3 uncovered points at lines 155, 245, 256.
- **Toggle: 1,490/1,666 (89.4%)**; 176 uncovered points at unique lines 82,
  94, 183, 185, 186, 203, 205, 206, 279, 280, 440.
- **Expression: 53/53 (100.0%)**; no uncovered points.

The same SRAM artifact reports these `macros/` totals:

- **Line: 6/6 (100.0%)**; no uncovered points.
- **Branch: 8/10 (80.0%)**; 2 uncovered points at lines 82, 85.
- **Toggle: 276/360 (76.7%)**; 84 uncovered points at unique lines 36, 37, 38,
  40, 44, 51, 52, 53, 56.
- **Expression: 6/8 (75.0%)**; 2 uncovered points at lines 80, 85.

The checked-in `verif/uvm/COVERAGE_HOLES.md` was generated from the current
SRAM CI artifact and matches it byte-for-byte. These are design-only totals,
not the former 32.2% aggregate across the UVM library and test bench.
Uncovered points remain unverified and are listed by count and line number for
owner or design-agent review. Annotated HTML remains in the CI artifacts for
the owner and was not opened.

## CI configuration and runs

PR [#47](https://github.com/RafailDD/packet_handler/pull/47) run
[51363882263](https://github.com/RafailDD/packet_handler/actions/runs/51363882263)
has two passing `verif-uvm` matrix jobs on Verilator 5.052:

- [flops job 158690939757](https://github.com/RafailDD/packet_handler/actions/runs/51363882263/job/158690939757):
  **255/255 PASS**, 8 minutes 14 seconds; [artifact 17674629786](https://github.com/RafailDD/packet_handler/actions/runs/51363882263/artifacts/17674629786).
- [SRAM job 158690939501](https://github.com/RafailDD/packet_handler/actions/runs/51363882263/job/158690939501):
  **255/255 PASS**, 9 minutes 29 seconds; [artifact 17675752613](https://github.com/RafailDD/packet_handler/actions/runs/51363882263/artifacts/17675752613).

Both are below the 15-minute pull-request timeout. The run's `test`,
`siliconcompiler`, `synthesis`, `verilator-uvm`, and `spec-guards` jobs also
passed; `asic` was skipped because this was a pull request. Each artifact
contains the regression reports, numeric design-only JSON and log,
`COVERAGE_HOLES.md`, and annotated coverage files for the owner.

On pushes to `claude-main`, each matrix job additionally runs
`make -C verif/uvm coverage-closure check-cov SRAM=<0|1>`. The exhaustive test
is merged before `check_cov.py`, so the job fails if any required functional
bin is below 100%. That push-only gate has not yet executed; no claim is made
that a `claude-main` push has passed it.

## Bugs and exclusions

- BUG-200, BUG-400, and BUG-401 remain verified fixed; BUG-300 remains
  resolved by the specification clarification. No new bug was found.
- Unexercised design-only points listed in `COVERAGE_HOLES.md` are not verified.
- The best-effort xezim flow was not run. Legacy `tests/`, cocotb, Icarus,
  formal, synthesis, timing, and hardware behavior were not part of this UVM
  sign-off and were not inspected.
- SPEC-7.2, SPEC-7.3, and SPEC-7.4 inputs are illegal and out of contract.
- Optional and violation-only bins remain dispositioned in `docs/vplan.md`;
  their assertions and diagnostic counters remain enabled.
- This is simulation-based verification, not a formal proof.

## Sign-off decision

Functional sign-off is supported for both memory builds: the flop 1,020/1,020
local result is retained, each PR matrix build passed 255/255 runs, and the
local SRAM exhaustive closure reached 100% of required functional bins.
**Sign-off is limited to the exercised behavior and the exclusions above; it is
not a claim of complete code coverage or an executed `claude-main` push gate.**
