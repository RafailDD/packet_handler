# verif/uvm — UVM verification environment (packet_handler)

Open-source UVM environment for the `packet_handler` DUT, built **only** from
`docs/spec.md` (black-box specification) and `docs/vplan.md`. The DUT is
compiled as a black box (`../../packet_handler.v`) and connected in
`tb_top.sv` **only through its top-level ports** — no hierarchical
references anywhere under `verif/` (enforced by the CI `spec-guards` job).

## Tooling (FOSS only, per AGENTS.md)

| Purpose | Tool |
|---|---|
| UVM library | Accellera **UVM 1800.2-2020** (`uvm-core` tag `2020.3.1`, commit pinned in the Makefile) |
| Simulator | **Verilator v5.052+** (`--binary --timing --coverage`) and **xezim 0.11.6** (`make xezim`, best-effort) |
| Code coverage report | `verilator_coverage --annotate` → `reports/cov_html/index.html`; numeric DUT-only totals → `reports/design_coverage.json` and `COVERAGE_HOLES.md` |
| Functional coverage | explicit-bin coverage subscriber → `coverage.json` per run, merged by `scripts/merge_cov.py` |

`make cov-probe` probes whether the pinned simulator supports SystemVerilog
covergroups. Result: the pinned **Verilator v5.052 DOES support covergroups**
(older 5.032 does not), so the Verilator flow compiles tool-native covergroups
(`+define+PH_COVERGROUPS` in `env/cov_collector.sv`). xezim and older
Verilator fall back to the portable coverage subscriber with explicit bins
writing `coverage.json` (merged across seeds by the regression script).

`make xezim XEZIM=/path/to/xezim` runs one test on xezim 0.11.6 (best-effort;
needs enough RAM to build xezim, as CI does).

## Layout

```
tb_top.sv            top: clock/reset gen, DUT instance (top ports only),
                     port_sva instance, run_test()
packet_if.sv         interface carrying only the DUT top-level ports
sva/port_sva.sv      port-level SVA: handshake rules of the spec, bound to
                     the top-level ports only (SPEC-1.2, 2.1, 4.4, 5.1, 7.1)
env/tx_agent.sv      transmitter agent: active driver (i_data/i_valid/i_last,
                     configurable i_valid gaps, SPEC-2.3) + input monitor
env/rx_agent.sv      receiver agent: active i_ready patterns (hold1/hold0/
                     toggle/random) + passive output monitor (o_valid/o_data)
env/status_monitor.sv  passive monitor for o_packetLost / o_msgLengthError
env/refmodel.sv      reference model, written from docs/spec.md only
env/scoreboard.sv   checks EVERY o_data/o_valid transaction and every
                     o_packetLost/o_msgLengthError pulse against the refmodel
env/cov_collector.sv functional coverage subscriber (explicit bins -> coverage.json)
env/ph_env.sv       environment wiring
seq/ph_seqs.sv       base / smoke / random sequences
tests/ph_tests.sv    base_test, smoke_test, random_test
scripts/regress.sh   regression driver (make regress SEEDS=N)
scripts/merge_cov.py merge coverage.json across seeds
scripts/cov_html.py  fallback HTML report from Verilator coverage .dat
scripts/design_cov.py numeric packet_handler.v-only coverage and uncovered line numbers
scripts/cov_probe.sv covergroup support probe
known_failures.txt   tests failing due to known open bugs (BUG-NNN); reported
                     as "known-fail" and do not block CI
```

## Usage

```bash
make -C verif/uvm deps                          # fetch pinned UVM 1800.2
make -C verif/uvm verilator TEST=smoke_test SEED=1
make -C verif/uvm regress SEEDS=5               # full regression + reports
make -C verif/uvm regress SEEDS=5 SRAM=1         # full regression with the SRAM model
make -C verif/uvm coverage-closure              # exhaustive stress cross, seed 1 + merge
make -C verif/uvm check-cov                     # check the merged coverage goal
make -C verif/uvm coverage-closure check-cov SRAM=1  # close and enforce all required bins
make -C verif/uvm cov-probe                     # covergroup support probe
make -C verif/uvm xezim XEZIM=/path/to/xezim TEST=base_test   # xezim, if supported
```

For bounded background batches, run from `verif/uvm` with an existing build:

```bash
SKIP_BUILD=1 SKIP_COV_BUILD=1 SEED_START=1  bash scripts/regress.sh 5  300
SKIP_BUILD=1 SKIP_COV_BUILD=1 SEED_START=6  bash scripts/regress.sh 10 300
SKIP_BUILD=1 SKIP_COV_BUILD=1 SEED_START=11 bash scripts/regress.sh 15 300
SKIP_BUILD=1 SKIP_COV_BUILD=1 SEED_START=16 bash scripts/regress.sh 20 300
python3 scripts/merge_cov.py reports/cov reports/cov/coverage_merged.json
python3 scripts/check_cov.py reports/cov/coverage_merged.json
```

`make regress SEEDS=N` runs every directed and random test registered in
`scripts/regress.sh` for seeds `1..N` and writes:

- `reports/summary.md` — pass/fail/known-fail per test and seed, functional
  coverage summary, code-coverage pointer;
- `reports/cov/coverage_merged.json` — functional coverage merged across seeds;
- `reports/cov_html/index.html` — code coverage (Verilator `--coverage`)
  merged across seeds, with annotated sources retained as CI artifacts;
- `reports/design_coverage.json` — merged line, branch, toggle, and expression
  counts for `packet_handler.v` only, plus `macros/` when `SRAM=1`;
- `COVERAGE_HOLES.md` — uncovered point counts and unique line numbers, without
  annotated source or hierarchical point names;
- `reports/runs/*.log` — per-run simulation logs.

`SRAM=1` defines `PH_SKY130_SRAM`, compiles the model under `macros/`, and uses
`obj_dir_sram`; the flop build uses `obj_dir`. The specification, tests,
and expected port behavior are unchanged between the two builds.

A run that fails because of a known open DUT bug must be listed in
`known_failures.txt` as `<test> <seed> <BUG-NNN>` (bug report in
`bugs/BUG-NNN.md`); it is reported as "known-fail" and does not fail the
regression. A listed test that passes is reported as "XPASS (fixed?)" and
fails the regression so the stale entry is removed. Any other failure also
fails the regression.

## Checks implemented (spec sections)

- Scoreboard vs reference model: every `o_data`/`o_valid` transaction
  (content per SPEC-4.2 — `P mod 2^296` for lengths 1–36 and `floor(P/2^24)`
  for legal L=37 packets — order per SPEC-4.5, minimum latency N+4 per
  SPEC-6.2) and every `o_packetLost` (SPEC-5) / `o_msgLengthError` (SPEC-7.1)
  pulse, cycle-exact.
- SVA at the ports: reset output values incl. async deassert (SPEC-1.2),
  one-cycle pulses (SPEC-5.1/7.1), output stability under `i_ready=0` and the
  mandatory bubble cycle (SPEC-4.4), `o_data` changes only with `o_valid`
  (SPEC-4.4), `o_ready` changes only on unconsumed-count or presentation
  changes (SPEC-2.1/2.2).
- Flow-control monitor fill model per SPEC-2.2 (decision A): unconsumed words
  with the presented packet's own words excluded; `o_ready` checked against
  the words behind the presented packet, the 268-word maximum checked every
  cycle, and the release rule (`o_ready`=1 in the cycle after a consume while
  full) checked every cycle; where the spec allows `o_ready` to be 0 or 1
  (no packet presented, ≥256 unconsumed) its value is not checked.
- Functional coverage bins: payload length 1..37, n=1..10, L mod 4, streamId
  1..32, seq delta (+1/gap/duplicate/backward), msgLength check
  (pass/range/count), pulse counts, i_valid gap lengths, i_ready pattern,
  unconsumed fill 0/1/254/255/256/257–267/268/>268, SPEC-2.2 limit sides
  (255 vs ≥256 words behind a presented packet), output latency ==4/>4, reset
  phase.
