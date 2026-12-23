# PROGRESS.md — spec-writer log

## Design-only coverage and SRAM build

- Added numeric merged Verilator reporting for `packet_handler.v` only, plus
  `macros/` in the SRAM build. Line, branch, toggle, and expression totals are
  emitted without source text or hierarchical point names. Uncovered point
  counts and unique line numbers are recorded in `verif/uvm/COVERAGE_HOLES.md`;
  annotated HTML remains a CI artifact and was not opened.
- Current PR run 51363882263 merged 255 numeric coverage files per build.
  Flop DUT-only results: line 28/30 (93.3%), branch 57/60 (95.0%), toggle
  1042/1154 (90.3%), expression 53/53 (100%). SRAM DUT results: line 28/30,
  branch 57/60, toggle 1490/1666 (89.4%), expression 53/53. SRAM `macros/`
  results: line 6/6, branch 8/10 (80.0%), toggle 276/360 (76.7%), expression
  6/8 (75.0%). Uncovered counts and line numbers are in the holes file and
  `SIGNOFF.md`, not inferred from the RTL.
- Added `SRAM=1` to `verif/uvm`, defining `PH_SKY130_SRAM` and compiling the
  macro model without reading it. Separate object directories prevent flop and
  SRAM builds from reusing each other's binaries. Single-test pipelines now
  propagate simulator failures through `tee`.
- Local OSS CAD Suite 2026-12-22 / Verilator 5.055 run with `-j 2`, `-O0`, no
  Docker, and the coverage build left to CI: 51 tests × seeds 1–5 passed
  255/255 with no known-fail or XPASS rows. The exhaustive SRAM closure passed
  18,976 packets, 18,944/18,944 stress-cross bins, and 19,603/19,603 required
  functional bins. No SRAM-only mismatch or BUG-500–BUG-599 report resulted.
- CI job `verif-uvm` is now a flops/SRAM matrix with a 15-minute PR timeout.
  Pushes to `claude-main` run `make coverage-closure check-cov` in both builds
  and fail below 100% required functional coverage. PR #47 run 51363882263
  passed job 158690939757 (flops, 255/255, 8m14s) and job 158690939501 (SRAM,
  255/255, 9m29s). Artifacts 17674629786 and 17675752613 contain the numeric
  reports and annotated coverage; the checked-in holes file matches the SRAM
  artifact. All other required PR jobs passed; `asic` was skipped on the PR.
  The push-only `claude-main` gate has not yet executed. (packet_handler V9)

## Mutation testing session

Measured the seed-1 UVM regression with realistic single mutants in fresh temporary copies outside the repository, covering sequence tracking, wrap-around, buffer full, output stall, reset, length checking, byte placement, latency, and throughput. Progress: **10/10** mutants completed; **10 caught**, **0 missed**. Latest result: **M10 caught**. Only port-level effects and catching tests are recorded in `docs/mutation-report.md`; `packet_handler.v` remains unchanged in the repository. (packet_handler M1)

## Spec-alignment verification session (packet_handler V7)

Verification agent session aligning the UVM test bench with the updated
`docs/spec.md` (SPEC-2.2 buffer rules / decision A, SPEC-3.4 + SPEC-4.2/4.3
37-byte payload placement and low-bit padding positions / decision C).
Derived only from `docs/spec.md` and `docs/vplan.md`; no RTL, old `tests/`,
or design documents were read, and no design files were changed.

- **Reference model**: legal L=37 packets (msgLength=45, n=10) now expect
  `o_data = floor(P/2^24)` per SPEC-4.2; lengths 1–36 keep `P mod 2^296`.
  Out-of-range/inconsistent msgLength packets are illegal input with no
  spec-defined placement, so the model keeps the historical `P mod 2^296`
  expectation for them (no spec-defined check weakened).
- **SVA**: `a_ready_fill_only` now implements SPEC-2.1 as rewritten —
  `o_ready` may also change across an edge where `o_valid` changed.
- **Fill model** (flowctl monitor + coverage collector): rewritten per
  decision A — the presented packet's own words do not count, `o_ready` is
  checked against the words waiting behind it, the value is NOT checked where
  the spec allows 0 or 1 (no packet presented, ≥256 unconsumed), the 268-word
  maximum and the release rule (`o_ready`=1 in the cycle after a consume while
  full) are checked every cycle. Coverage bins updated (`fc_fill`/
  `buffer_fill` 0/1/254/255/256/257–267/268/>268, new `fc_limit_sides`);
  the coverage collector now frees 2 header + n payload words per consumption.
- **Buffer-full tests reworked** to reach "full" as SPEC-2.2 defines it
  (`plan_fill_first`, presented-packet sizes 12 and 4 words), checking both
  sides of the limit (255 behind → `o_ready`=1; 256 behind → `o_ready`=0);
  `test_valid_while_not_ready`, `test_accept_rule`, `test_ready_independence`,
  `test_output_backpressure`, `test_full_buffer_plus_stall`,
  `test_buffer_release_after_consume` and the stress fill phase updated to the
  same definition. The ordering test's unique tag moved to the first payload
  word so it survives the new L=37 placement.
- **New directed test** `test_payload_len_37`: all 37 payload bytes distinct
  (byte k = k+1), recognisable 0xA5 padding; checks every byte position and
  that no padding appears on `o_data`.
- **regress.sh**: a listed-but-passing test is reported as "XPASS (fixed?)"
  and does not fail CI (verified empirically).
- **Seeds 1–5** (OSS CAD Suite 2026-12-22, Verilator 5.055, `-j 2`, `-O0`, no
  Docker; `SKIP_BUILD=1 SKIP_COV_BUILD=1`; code coverage remains for CI job
  `verif-uvm`): 245 runs (49 tests × 5 seeds), 135 PASS and 110 known-fail
  with no unexpected failure. Two new bug files: **BUG-400** (L=37 payload emitted as
  `P mod 2^296` instead of `floor(P/2^24)` — first 3 payload bytes dropped,
  padding leaked; directed-test evidence with distinct bytes and 0xA5 padding)
  and **BUG-401** (`o_ready` returns to 1 one cycle late after a consume while
  full — SPEC-2.2 release rule + SPEC-2.1; cycle-exact trace evidence).
  **BUG-300 set to "resolved: spec clarified"**: its symptom is legal under
  decision A; reruns show zero `o_ready` value mismatches (the DUT reads 0
  exactly when 256 words wait behind the presented packet — verified with
  12-word and 4-word presented packets, full at 268 and 260 unconsumed — and
  never exceeds 268). **BUG-200 stays open.** Stress seeds 6–20 rerun: same
  BUG-400/BUG-401 signatures only. All affected tests listed in
  `known_failures.txt` under the causing bug; BUG-300 lines removed.
  (packet_handler V7)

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

## Flow-control verification session — packet_handler V4

Verification agent session for VP-03, VP-04, VP-05, VP-10, VP-15, VP-19 and
VP-20, derived only from docs/spec.md and docs/vplan.md. No RTL, old tests/,
or design documents were read, and no design or environment-core files were
changed.

- Added the scripted flow-control driver, sequences, port-only fill/coverage
  monitor and 17 tests under `verif/uvm/`; registered their sources, tests and
  `FC_COV_FILE` arguments in the Makefile and regression script.
- Merged `origin/claude-main` without rebasing. Kept all V3/V5 tests, `-j 2`
  and `-CFLAGS -O0`; dropped `--output-split` and `-j 0`. Removed the three
  duplicate VP-05 tests because V5 covers the same bins, and removed the
  branch-added vplan Status column in favour of the separate V4 table.
- Fixed testbench script timing by making accept triggers cumulative, added a
  bounded error for a full-wait that never occurs, made gap-cross JSON bins
  numeric for the merger, and based ready×fill coverage on the SPEC-2.2 fill
  model rather than on the DUT's `o_ready`. No check was weakened or removed.

Verification used OSS CAD Suite 2026-12-22 (Verilator 5.055), without Docker,
swap, clang or ccache. Lint completed with warnings only and the full two-job
`-O0` build succeeded. The fill model was checked against SPEC-2.2 only and
was not changed to match the DUT.

Seeds 1–5 gave 45 passing flow-control runs and 40 confirmed known-failure
runs. The nine tests passing every seed are `test_buffer_fill_255`,
`test_backpressure_random`, `test_output_handshake`, `test_output_stall_hold`,
`test_output_valid_gap`, `test_throughput_input`, `test_stall_resume`,
`test_backtoback_packets` and `test_backtoback_words`. The seven BUG-300 known
failures are `test_accept_rule`, `test_ready_independence`,
`test_buffer_full_256`, `test_buffer_full_hold`,
`test_buffer_release_after_consume`, `test_output_backpressure` and
`test_full_buffer_plus_stall`; every seed showed the specified 256-word
`o_ready` symptom and no independent data-path mismatch. No duplicate BUG-300
reports were filed.

Filed BUG-200 for `test_throughput_output_backtoback`: legal back-to-back
packets have observed consume intervals of `3+n` rather than SPEC-6.1's `2+n`
for every n=1…10, with no accompanying data or pulse mismatch. It is a known
failure for seeds 1–5. The combined V3+V4+V5 regression completed with 160
passes and 45 allowed known failures in 205 runs, and no unexpected failure.

The separate vplan V4 table records all unhit bins. BUG-300 blocks the
not-ready/full-offered/release bins and the toggle-full/random-full crosses;
BUG-200 blocks all ten expected `2+n` interval bins. Remaining local bubble
and duplicate VP-05 bin gaps are listed there; V5's corresponding VP-05 gap
cross coverage is 21/21. The code-coverage rebuild was not run locally and
remains for CI job `verif-uvm`.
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

## System ordering, latency, timeout, and stress verification

Implemented VP-11, VP-16, VP-17, and VP-21 in new system-local sequence, test,
and monitor files, registered in the UVM Makefile and regression script. The
existing agents, scripted driver, reference model, scoreboard, SVA, and flow
control monitor are reused; no environment-core or RTL file was changed.

- VP-11 checks 48 unique packet tags per seed for exactly one output per input
  in input order, including input and output stalls.
- VP-16 checks exact N+4 first-valid/consume latency with a free output and
  strictly greater consume latency for queued and stalled packets.
- VP-17 checks 10-, 100-, and 1200-cycle input and output stalls with no
  timeout, spurious output, status pulse, data change, loss, or duplication.
- VP-21 randomizes payload lengths and bytes, padding, all streams, sequence
  deltas, message-length consistency, input gaps, and ready patterns together,
  then exercises a bounded 256-word fill and release phase. The random phase
  defaults to 80 packets to bound CI runtime.

Verification used OSS CAD Suite 2026-12-22 (Verilator 5.055) without Docker.
Full-testbench lint completed with warnings only, and the background two-job
`-O0` build succeeded. The complete seeds 1–5 functional regression completed
240 runs: 190 PASS and 50 allowed known-failures, with no unexpected failure.
All 30 new directed runs passed. Stress seeds 1–20 were run locally; every seed
showed the known BUG-300 back-pressure symptom and is listed in
`known_failures.txt`. Seed 8 also hit the same late-release SVA after over-full
acceptance and aborted before writing coverage. No independent data, ordering,
or pulse mismatch was observed, so no new bug file was opened.

All individual V6 length, stream, sequence-delta, ready, ordering-stall, and
stall-duration bins are covered. Diagnostic ordering-mismatch and short-latency
bins remain zero as expected. The full stress cross hit 1279/18944 bins; the
17,665 unobserved combinations and the BUG-200/BUG-300-blocked and short-sweep
flow-control gaps are itemized in the V6 table in `docs/vplan.md`. The local
run skipped the code-coverage rebuild; CI job `verif-uvm` remains responsible
for it. (packet_handler V6)

## Design session: fix open bugs BUG-200 / BUG-400 / BUG-401 (packet_handler D1)

Design-agent session on `claude-main` fixing every open bug in `bugs/` so that
`packet_handler.v` matches `docs/spec.md`:

- **BUG-200 (SPEC-6.1 throughput)**: the output FSM loop was
  `DONE -> IDLE -> HEADER -> DATA` (n+3 clocks per packet). In `DONE` with
  `i_ready` = 1 the next packet's word 0 is now popped and captured, and the
  FSM transitions `DONE -> HEADER` (or `IDLE` when empty), making the loop
  `HEADER -> DATA -> DONE` = 2+n clocks.
- **BUG-401 (SPEC-2.2 release rule)**: fixed by the same pop — it frees one
  FIFO slot at the consume edge, so `fifo_count` drops below 256 and `o_ready`
  is 1 in the cycle after a consume while full. An explicit release flag
  without the pop would have admitted a 257th word into the 256-deep memory.
- **BUG-400 (SPEC-4.2 L=37)**: `o_data` on the last payload word is now
  `floor(P/2^24)` when the FSM's payload-word counter shows n = 10
  (`{shiftReg[287:0], fifo_data[31:24]}`), keeping all 37 payload bytes and
  dropping the 3 padding bytes; lengths 1–36 keep `P` with padding
  pass-through. The branch requires both `msgLength == 45` and the FSM word
  counter `data_cnt == 9` (illegal/flagged packets with n = 10 keep the
  historical `P mod 2^296`), and is written as if/else rather than a ternary so
  an X header word under the SRAM macro model cannot propagate X into `o_data`
  (caught by the SRAM=1 cocotb variant in CI).

Verification (throwaway Icarus testbenches outside the repo, not committed):
back-to-back consume intervals 3/4/5 clocks for n=1/2/3, 4-cycle minimum
latency, `o_valid` = 0 in the cycle after a consume, `o_ready` = 1 in the cycle
after a consume-while-full, `o_data` matching the SPEC-4.2 formula for every
legal L = 1..37, output stability under `i_ready` = 0, reset output values,
and one `o_packetLost` pulse for a sequence gap.
`verilator --lint-only -Wall packet_handler.v` is clean.

Synthesis (`make synth`, CLK_PERIOD_NS=10, Sky130 HD + OpenSTA, worst max-path
slack / top chip area): flops 0.541 ns / 447001.2 um^2 before → 0.541 ns /
449967.8 um^2 after; SRAM=1 0.368 ns / 377616.5 um^2 before → 0.368 ns /
380578.1 um^2 after. Timing is unchanged; area grows ~0.7% (o_data mux, DONE
header capture, shiftReg clear, data_cnt). (packet_handler D1)
## Clarified SPEC-6.2 latency verification

Aligned VP-16 with the owner's clarified SPEC-6.2. Added
`test_latency_full_rate` to check exactly four cycles of first-valid and
consume latency for twelve back-to-back packets with the output never stalled,
including eleven packets accepted while an earlier packet was pending.
Reworked `test_latency_queued` to stall the output, queue seven packets,
release it, and check the six packets behind the stalled head for latency
greater than 4. Kept `test_latency_min_n4` and `test_latency_stalled`
byte-for-byte unchanged. Updated `system_mon.sv` so `gt4_queued` counts only
an earlier-stall backlog, not ordinary full-rate pending traffic, and updated
the VP-16 bins and plan. No RTL, spec, bug, or other test files changed.

Local verification used OSS CAD Suite 2026-12-22 (Verilator 5.055), `-j 2`,
`-O0`, and no Docker. All fifteen minimum/queued/stalled runs passed for seeds
1–5; every queued run hit `gt4_queued=6` and `gt4_stalled=1`. The five
full-rate runs produced only the expected BUG-200 exact-latency failures (22
errors per seed), with `eq4=1`, `gt4_other=11`, and `gt4_queued=0`, and are
listed under BUG-200 in `known_failures.txt`. No check was weakened. Only the
VP-16 latency tests were run locally; the full regression remains for CI job
`verif-uvm`. (packet_handler V7b)

## Verification confirmation and coverage sign-off session

Confirmed PR #41 was merged before starting. BUG-200, BUG-400 and BUG-401
passed their directed reproductions and are `verified fixed`; issues #35, #39
and #40 are closed. `known_failures.txt` is empty, and XPASS now fails the
regression so stale entries cannot be ignored.

Closed the remaining functional-coverage gaps with directed gap/full stimulus,
an exhaustive stress-cross test, corrected reset selectors, and port-derived
partial-packet latency accounting. The ordering sequence now guarantees an
output-stall case. Final result: 51 tests × seeds 1–20 = 1,020/1,020 PASS;
the separate exhaustive run hit 18,944/18,944 stress-cross bins; required
functional coverage is 19,603/19,603 bins. Consolidated `docs/vplan.md` to one
current status table and wrote `verif/uvm/SIGNOFF.md`.

Local code coverage is **not verified**: the required `-j 2` coverage build
was OOM-killed by the 4 GiB sandbox, so no percentage is claimed. Missing
coverage data now fails the regression explicitly. Full sign-off is withheld
pending CI job `verif-uvm`. No RTL, design files, legacy tests, or spec files
were changed. (packet_handler V8)

## CI code-coverage review and sign-off

Reviewed merged PR #44 CI `verif-uvm` run `51322685033`, job `158549606558`,
and artifact `verif-uvm-reports` (ID `17658952897`). The CI regression passed
255/255 runs with seeds 1–5 and supplied valid merged code-coverage data.
Aggregate Verilator totals are 32.2% line (5,089/15,804), 91.4% toggle
(1,208/1,322), 16.0% branch (3,238/20,201), and 29.2% expression (841/2,882).
These cover all annotated simulation sources, not the DUT alone; no
code-coverage threshold was specified. Updated `verif/uvm/SIGNOFF.md` to record
functional sign-off while leaving uncovered points explicitly unverified. The
CI regression-only functional merge excludes the separate exhaustive closure
test; the final local merge including it remains 19,603/19,603 required bins.
No RTL, design files, legacy tests, or spec files were changed. (packet_handler V8)
