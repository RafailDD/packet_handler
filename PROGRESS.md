# PROGRESS.md — spec-writer log

Work log for the black-box specification task on branch `claude-main`
(work branch `vibe/spec-blackbox-915fd1`, PR "[spec] Black-box specification,
AGENTS.md roles, CI guards").

## 2025-XX-XX — spec writer session

Decisions taken while writing `docs/spec.md` from the RTL (read-only):

1. **Framing is by `i_last`, not `msgLength`.** The RTL captures `msgLength`
   but never uses it; packet boundaries on the output side come only from
   `i_last`. Kept out of the spec as guaranteed behaviour → `[OPEN]` OQ-1
   (recommendation: keep `i_last` framing, treat `msgLength` as informational).
2. **Payload packing:** payload word `wj` lands at
   `o_data[32(n-1-j)+31 : 32(n-1-j)]` (first word in the highest used slot,
   last word at `[31:0]`); `o_data = P mod 2^296`. For the maximum legal
   payload (37 bytes = 10 words = 320 bits) the top 24 bits are lost, i.e. the
   first 3 payload bytes do not appear — matches the (currently undecorated)
   max-length cocotb test's expectation. Padding bytes of a final partial word
   pass through unmasked → documented as `[CONFIRMED]` (SPEC-4.3).
3. **`streamId` out of range aliases mod 32** (index = low 5 bits − 1, so 0 ≡
   32, 33 ≡ 1). Marked `[OPEN]` OQ-3.
4. **`i_last` on a header word desynchronizes framing** until reset. Marked
   `[OPEN]` OQ-4 (illegal input; recommend documenting + reset recovery).
5. **Payload > 37 bytes silently truncated** to the low 296 bits. Marked
   `[OPEN]` OQ-2.
6. **`o_packetLost` timing:** 1-cycle pulse, high in the cycle after the
   packet's `seqNumber` word is accepted on the input side; not aligned with
   `o_valid`; documented in README, so `[CONFIRMED]` (SPEC-5.4). First packet
   per stream after reset never pulses; wrap at 2^32 is continuous —
   `[CONFIRMED]` (SPEC-5.2/5.3/5.5).
7. **Latency/throughput:** sustained 1 word/clock both sides; minimum latency
   from acceptance of a packet's final word to `o_valid` = 4 cycles (output
   side free, `i_ready` = 1); `o_data` valid in the same cycle as `o_valid`;
   ≥ 1 cycle of `o_valid` = 0 between output packets; no timeouts anywhere —
   `[CONFIRMED]` (SPEC-6). Buffering capacity exactly 256 words, `o_ready` = 0
   iff 256 words buffered (SPEC-2.2).
8. **Reset:** active-low, asynchronous assert *and* deassert; after reset
   `o_ready`=1, `o_valid`=0, `o_data`=0, `o_packetLost`=0; all buffered words
   and per-stream history discarded (SPEC-1.2, SPEC-7.5) — `[CONFIRMED]`.
9. **AGENTS.md split:** all implementation details (FIFO/prefetch structure,
   FSM encoding/states, tracker arrays, SRAM macro define, lint pragmas,
   known testbench limitations, stale-diagram notes) moved to
   `docs/design-notes.md`; `AGENTS.md` rewritten as the shared rulebook with
   the Roles and boundaries section (verification agents: spec/docs/bugs/
   verif/ only; design agents: no verif//tests/; only owner changes
   docs/spec.md via `[spec]` PRs; bug file format).
10. **CI guards** added as the `spec-guards` job in `.github/workflows/ci.yml`
    (design+verif/bugs same-PR ban; no hierarchical DUT references under
    `verif/`; `docs/spec.md` requires a `[spec]` PR title). New
    `.github/workflows/bugs-to-issues.yml` opens issues for new
    `bugs/BUG-*.md` on pushes to `claude-main` and writes the issue number
    back.

Out of scope per the task: no testbench, no verification plan, no RTL
changes.

## Owner decisions on the open questions (applied to docs/spec.md)

The owner answered the four open questions; the spec was updated in this same
`[spec]` PR and SPEC-8 now records them as resolved:

1. **OQ-1 → Alternative B**: `msgLength` is cross-checked at packet completion
   (range 9–45 and `ceil((msgLength-8)/4)` == received payload word count);
   a mismatch pulses the new one-cycle output `o_msgLengthError` (cycle after
   the final word is accepted; packet still framed by `i_last` and emitted
   normally). Mechanism choice (dedicated pulse port rather than reusing
   `o_packetLost`) made by the spec writer under B; owner may override.
2. **OQ-2 → Alternative A**: payload > 37 bytes declared illegal input,
   out of contract (SPEC-7.2).
3. **OQ-3 → Alternative A**: `streamId` outside 1–32 declared illegal input,
   out of contract (SPEC-7.3).
4. **OQ-4 → Alternative A**: `i_last` on a header word declared illegal input;
   reset is the documented recovery (SPEC-7.4).

RTL impact: only OQ-1B needs a design change (`o_msgLengthError` port + check) —
left for a design agent in a separate `[design]` PR, per the roles in
AGENTS.md. This session made no RTL changes.

## UVM verification environment session (packet_handler V2)

Built the open-source UVM environment under `verif/uvm/` from scratch,
derived only from `docs/spec.md` / `docs/vplan.md` (black-box; no RTL read):

- IEEE 1800.2 UVM (Accellera uvm-core 2020.3.1, pinned tag+commit in
  `verif/uvm/Makefile`) running on Verilator (v5.052 container in CI, same as
  the existing UVM flow) plus a best-effort `make xezim` target for xezim
  0.11.6. Covergroup probe (`make cov-probe`): the pinned Verilator v5.052
  DOES support covergroups, so the Verilator flow uses tool-native
  covergroups (`+define+PH_COVERGROUPS`); a portable coverage subscriber
  with explicit bins writing `coverage.json` per run covers xezim/older
  simulators and feeds the merged regression summary. Code coverage via
  Verilator `--coverage` merged across seeds into an HTML report.
- Agents: active transmitter (configurable i_valid gaps and packet mix),
  active receiver (i_ready patterns hold1/hold0/toggle/random + passive
  output monitor), passive status monitor for o_packetLost/o_msgLengthError.
- Reference model written from docs/spec.md only; scoreboard checks every
  o_data/o_valid transaction and every o_packetLost/o_msgLengthError pulse
  against it, cycle-exact (incl. SPEC-4.2 placement, SPEC-5/7.1 pulse timing,
  SPEC-6.2 min latency N+4).
- Port-level SVA in `sva/port_sva.sv` bound to the top-level ports only
  (reset values incl. async deassert, one-cycle pulses, output stability
  under stall, bubble between packets, o_ready fill-only changes).
- Tests: base_test, smoke_test, random_test; `make -C verif/uvm regress
  SEEDS=N` produces reports/summary.md (pass/fail/known-fail per test+seed),
  merged functional coverage and code-coverage HTML. CI job `verif-uvm`
  runs the regression on every PR with fixed seeds and uploads the reports.
- DUT connected only through top-level ports in tb_top; spec-guards check (b)
  refined to flag dotted paths through the DUT instance (`dut.<non-port>`)
  instead of banning all member access (which made any UVM code under
  verif/ impossible); the internal-name blacklist is unchanged.
- No RTL changes. No known failures so far (known_failures.txt empty).
  (packet_handler V2)

## Flow-control verification session — packet_handler V4 (unfinished)

Verification agent session for the flow-control feature group (vplan VP-03,
VP-04, VP-05, VP-10, VP-15, VP-19, VP-20: input/output back-pressure, buffer
full, i_valid gaps, back-to-back packets, throughput), derived only from
docs/spec.md / docs/vplan.md (black-box; no RTL read, no tests/ read).

Written (all under verif/uvm/seq/flowctl/ and verif/uvm/tests/flowctl/,
registered in verif/uvm/scripts/regress.sh and verif/uvm/Makefile):

- seq/flowctl/flowctl_item.sv — scripted stimulus item: word stream
  (i_data/i_last with exact per-word i_valid gaps, SPEC-2.1/2.3) plus an
  independent i_ready script triggered by cycle counts or observed port
  events (full / consume / o_valid / accept-count triggers).
- seq/flowctl/flowctl_driver.sv — driver + sequencer executing the word
  stream (hold-until-accepted per SPEC-2.1/2.2) and the i_ready script
  (race-free pattern pokes of the environment's ready driver).
- seq/flowctl/flowctl_seqs.sv — SPEC-3 packet encoding helpers, exact
  buffer-fill planning (plan_fill), per-word gap scripts, random traffic.
- tests/flowctl/flowctl_mon.sv — monitor sampling only top-level ports: a
  SPEC-2.2 buffer fill model with a cycle-accurate o_ready check
  (o_ready = 1 iff < 256 buffered words, reflected from the following
  cycle; a consumption frees the whole packet), plus the group's functional
  coverage bins (i_valid×o_ready, fill levels 0/1/254/255/256, offered
  while full, o_ready after full, gap length/position crosses, i_ready
  patterns, o_valid bubbles, inter-packet gaps, consume intervals vs 2+n,
  pattern×fill crosses) writing flowctl coverage JSON per run.
- tests/flowctl/flowctl_tests.sv — 20 tests, one per vplan test name of the
  group: test_accept_rule, test_ready_independence (VP-03); test_buffer_fill_255,
  test_buffer_full_256, test_buffer_full_hold, test_buffer_release_after_consume,
  test_backpressure_random (VP-04); test_valid_gaps, test_valid_gap_mid_packet,
  test_valid_while_not_ready (VP-05); test_output_handshake,
  test_output_stall_hold, test_output_valid_gap (VP-10); test_throughput_input,
  test_throughput_output_backtoback (VP-15); test_output_backpressure,
  test_full_buffer_plus_stall, test_stall_resume (VP-19);
  test_backtoback_packets, test_backtoback_words (VP-20).
- docs/vplan.md — added the Status column; the group's rows are marked
  "Tests written … not yet run".

Run so far: only the pre-existing environment tests were executed before
these changes (base_test, smoke_test, random_test — all TEST PASS, seed 1,
Verilator 5.052 built from source to match CI). None of the 20 new tests has
run yet: the first run hit a testbench null dereference (the env ready-driver
handle was assigned in the test's build_phase, but UVM build_phase is
top-down so env.m_rx did not exist yet); the fix (assign in connect_phase,
which runs bottom-up) is in the committed source but has not been rebuilt
and re-run.

Build note (sandbox only, no repo impact): this sandbox has a ~4 GB cgroup
memory limit, so the UVM unity TU OOMs g++ at -Os; local builds used a
two-step generate (`verilator --cc --exe --main`) + `make OPT_FAST=-O0
OPT_SLOW=-O0 OPT_GLOBAL=-O0 OBJCACHE=ccache` workaround. The repo Makefile
and regress.sh only gained --output-split flags (smaller generated TUs);
CI's verilator v5.052 container is unaffected.

Left to do: rebuild with the connect_phase fix; run all 20 tests; probe and
validate the SPEC-2.2 fill model against the DUT (o_ready behaviour at 256
buffered words and on consume-while-full); fix testbench bugs if the model
misreads the spec, or file bugs/BUG-2xx (range 200-299) for genuine DUT/spec
mismatches and list them in verif/uvm/known_failures.txt; run the regression
with many seeds until the group's coverage bins are hit (or document
unreachable bins in docs/vplan.md); finalize the vplan Status column; open
the PR "[verif] Tests: flow control (packet_handler V4)".
(packet_handler V4)
## 2026-12-22 — reset and illegal-input verification

- Added the 16 directed VP-01/VP-02/VP-05/VP-18 tests, with direct port
  stimulus for reset, gap and back-pressure phases and normal sequencer
  stimulus for `msgLength` cases. SPEC-7.2/7.3/7.4 remain blocked on spec.
- Added test-local `ri_` functional coverage and registered all sources and
  tests in the UVM Makefile and regression script; local builds use at most
  two jobs. Fixed the reset SVA active-region sampling race with a 1 ps delay
  without changing any expected output value.
- Verilator 5.055 functional regression over seeds 1–5: 90 runs passed and
  five deterministic back-pressure runs were recorded as known-fail. All new
  coverage bins are hit except the three `ri_valid_while_not_ready` bins.
- Filed BUG-300: after 256 accepted words with `i_ready=0`, cycle 262 has
  `o_ready=1` although SPEC-2.2 requires 0. The affected test is listed in
  `known_failures.txt`; no check was weakened and no RTL was changed.
- The local run used an `-O0` binary and skipped the code-coverage rebuild;
  the default regression and code coverage remain for CI job `verif-uvm`.
  (packet_handler V5)

## UVM packet format and sequence verification session

Feature-group mapping recorded before implementation:

| vplan item | V3 disposition | Spec coverage |
|---|---|---|
| VP-06 | In scope | Header word encoding and boundary field values (SPEC-3.1/3.2) |
| VP-07 | In scope | Payload word counts 1–10 and unconstrained final-word padding (SPEC-3.3/3.4) |
| VP-08 | In scope | Exact `o_data` placement for every legal payload length 1–37 (SPEC-4.1/4.2) |
| VP-09 | In scope | Padding pass-through for every non-word-aligned length (SPEC-4.3) |
| VP-12 | In scope | In-order, gap, duplicate, reorder, burst and cycle-exact `o_packetLost` timing (SPEC-5.1/5.2/5.4) |
| VP-13 | In scope | Continuous wrap, wrap with gap, and duplicate at wrap (SPEC-5.3) |
| VP-14 | In scope | Every stream ID 1–32, first/subsequent packets, interleaving and post-reset history (SPEC-3.3/5.2/5.5) |
| VP-18 | Out of scope | `o_msgLengthError` belongs to the separate message-length-error feature group; no directed V3 tests |

Blocked on spec (no tests): SPEC-7.2 payload longer than 37 bytes, SPEC-7.3
`streamId` outside 1–32, and SPEC-7.4 `i_last` on a header word are illegal,
out-of-contract inputs. SPEC-8 has no `[OPEN]` items.

Implementation is restricted to `verif/uvm/seq/format/` and
`verif/uvm/tests/format/`, plus test/source registration, this log and vplan
status updates. A format-local port sampler adds `fmt_` coverage bins for the
cases not represented in the environment-core coverage model.

Verification used OSS CAD Suite 2026-12-22 (Verilator 5.055) without Docker.
Before the rebase, `make regress SEEDS=5 NUM_PACKETS=300` passed all 40 runs,
collected code coverage, and hit every V3 `fmt_` bin (100%). After rebasing onto
V5, `SKIP_BUILD=1 SKIP_COV_BUILD=1 bash scripts/regress.sh 5 300` passed 115
runs and recorded five pre-existing V5 BUG-300 known-failures; every V3 bin
remained covered. The combined code-coverage rebuild exceeded the local command
timeout and remains for CI job `verif-uvm`. No V3 DUT mismatches were found, so
no V3 bug files or known-failure entries were added. The rebased V5 base already
contained the reset SVA active-region fix; the duplicate local SVA edit was
dropped, leaving no environment-core change in this PR. No RTL changes were
made. (packet_handler V3)
