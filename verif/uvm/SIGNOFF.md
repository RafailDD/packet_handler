# Verification Sign-off — packet_handler V8

Date: 2026-12-23

Status: **functional verification complete; full sign-off is blocked pending
code-coverage collection in CI `verif-uvm`.**

## Specification baseline

- Evaluated `docs/spec.md` at commit `44799c6bcaaac9ab693eb25dd972097932b6934f`
  (`claude-main` with design PR #41 merged).
- PR #41 was checked and was `MERGED` before verification started.
- No RTL, design-derived source, legacy `tests/`, or `docs/spec.md` content was
  changed. Checks were derived from the black-box specification.

## Tests and seeds run

Tooling: OSS CAD Suite 2026-12-22, Verilator 5.055, `-j 2`, C++ `-O0`, no
Docker. Long builds and regressions ran in the background.

- Directed bug reproductions, each with seed 1 and zero UVM errors:
  - `make -C verif/uvm verilator TEST=test_throughput_output_backtoback SEED=1`
  - `make -C verif/uvm verilator TEST=test_payload_len_37 SEED=1`
  - `make -C verif/uvm verilator TEST=test_buffer_full_256 SEED=1`
- Initial clean regression after the design fix: 50 tests × seeds 1–5 =
  250/250 PASS, with no known-fail or XPASS rows.
- Final regression after coverage closure: 51 registered tests × seeds 1–20 =
  **1,020/1,020 PASS**, with no failures, known-failures, or XPASS rows.
  Four background batches were used:

  ```bash
  SKIP_BUILD=1 SKIP_COV_BUILD=1 SEED_START=1  bash scripts/regress.sh 5  300
  SKIP_BUILD=1 SKIP_COV_BUILD=1 SEED_START=6  bash scripts/regress.sh 10 300
  SKIP_BUILD=1 SKIP_COV_BUILD=1 SEED_START=11 bash scripts/regress.sh 15 300
  SKIP_BUILD=1 SKIP_COV_BUILD=1 SEED_START=16 bash scripts/regress.sh 20 300
  ```

- `test_ordering_random` passed separately for every seed 1–20 after its
  output-stall stimulus was made deterministic.
- A final clean rebuild followed by `SKIP_COV_BUILD=1 make -C verif/uvm regress
  SEEDS=1` passed 51/51 runs, confirming the final scripts and binary.
- `make -C verif/uvm coverage-closure` passed `test_stress_cross_exhaustive`
  with seed 1: 18,976 legal packets, including 32 first-packet initializers,
  and all 18,944 L × streamId × seq-delta × ready-pattern combinations.
- `known_failures.txt` contains zero entries.

## Functional coverage

`python3 scripts/check_cov.py reports/cov/coverage_merged.json` reports:

- **19,603/19,603 required bins hit (100%)**.
- All 37 payload lengths, 32 stream IDs, 10 payload-word counts, reset phases,
  flow-control limit/release cases, gap crosses, latency classes, and ordering
  crosses are covered.
- `sys_stress_cross` is **18,944/18,944**.
- The legal 256-cycle `i_valid` gap is included in the `16–256` bin.
- Violation-only and optional bins are explicitly dispositioned in
  `docs/vplan.md`; they are not silently omitted and their checks remain active.

## Code coverage

**NOT VERIFIED locally; no code-coverage percentage is claimed.**

The functional portion of `make -C verif/uvm regress SEEDS=5` passed 255/255
runs, but the Verilator code-coverage build was killed by the sandbox's 4 GiB
cgroup limit with the required `-j 2` build rule. The concrete compiler error
was `g++: fatal error: Killed signal terminated program cc1plus`. Reduced
line/branch and generated-output splitting experiments also exceeded the
limit; Verilator `-O0` additionally produced invalid generated C++ and was
reverted. No `code_*.dat` files or valid code-coverage HTML report were
produced.

CI job `verif-uvm` must collect and upload the code-coverage result on a fresh
GitHub runner. The regression script now fails explicitly on a coverage-build
failure or missing coverage data instead of silently reporting PASS. Full
sign-off remains conditional on reviewing that CI result.

## Bugs found and fixed

- BUG-200 (output throughput): `verified fixed`; GitHub issue #35 closed.
- BUG-400 (L=37 payload placement): `verified fixed`; GitHub issue #39 closed.
- BUG-401 (ready release after consume-while-full): `verified fixed`; GitHub
  issue #40 closed.
- BUG-300 remains `resolved: spec clarified` and has no known-failure entries.
- No new DUT mismatch was found, so no BUG-500 through BUG-599 file was opened.
- Testbench-only corrections included the 256-cycle gap bin boundary, reset
  coverage selectors, random-ready-at-full stimulus, partial-packet stall
  accounting, and deterministic ordering-stall stimulus. No check was weakened.

## What was NOT verified

- Code coverage, as detailed above; CI evidence is still required.
- The best-effort xezim flow was not run. Legacy `tests/`, cocotb, and Icarus
  flows were not part of this UVM sign-off and were not inspected.
- SPEC-7.2, SPEC-7.3, and SPEC-7.4 inputs are illegal and explicitly out of
  contract, so no behaviour is claimed for them.
- Optional and violation-only bins listed in `docs/vplan.md` were not forced
  as stimulus goals; their assertions and diagnostic counters remain enabled.
- The exhaustive stress cross ran with seed 1 only; the other registered tests
  ran with seeds 1–20.
- This is simulation-based verification, not a formal proof. Hardware,
  synthesis, timing, metastability, and the external reset-synchronizer
  assumption were not verified.

## Sign-off decision

Functional sign-off is supported for the specification baseline above:
1,020/1,020 final regression runs passed, the exhaustive cross passed, required
functional coverage is 100%, and no known failures remain. **Overall sign-off
is withheld until CI `verif-uvm` supplies a valid code-coverage report.**
