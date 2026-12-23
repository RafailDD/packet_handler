# packet_handler — Verification Plan

This plan is derived **only** from [docs/spec.md](docs/spec.md) (the black-box
specification, single source of truth). It contains no implementation details
and no RTL-derived knowledge. Every check below cites the spec section it
verifies.

Scope of this document: verification plan and current status. Testbench code
and bug reports live in their own directories. Anything whose expected
behaviour the spec does not define is listed under "Blocked on spec" and gets
no tests. All testbench code touches the DUT exclusively through top-level
ports (the CI `spec-guards` job enforces this).

---

## 1. Testbench architecture

The implemented environment is a black-box UVM test bench under `verif/uvm`.
It uses only `docs/spec.md` and this plan as behavioural sources and connects
the DUT exclusively through its top-level ports.

Tooling is FOSS-only per AGENTS.md: Accellera UVM 1800.2-2020 (pinned in
`verif/uvm/Makefile`), Verilator 5.052+ (`--binary --timing --coverage`), and
Python 3 for coverage merging and reporting. `make xezim` is a best-effort
single-test flow with xezim 0.11.6; the regression uses Verilator.

```
verif/uvm/
  tb_top.sv              # clock/reset and top-level-port DUT connection
  packet_if.sv           # top-level ports only
  sva/port_sva.sv        # port-level assertions
  env/                   # UVM agents, reference model, scoreboard, coverage
  seq/                   # base, reset/illegal, format, flowctl and system sequences
  tests/                 # directed and random tests plus port coverage monitors
  scripts/regress.sh     # seeded regression driver
  scripts/merge_cov.py   # functional-coverage merger
  scripts/check_cov.py   # required-bin goal checker
  scripts/cov_html.py    # code-coverage HTML summary
  Makefile               # build, single-test, regression and coverage targets
  known_failures.txt     # empty when no open DUT bug is being tracked
```

- **Input stimulus** — UVM transmit agents and the scripted flow-control driver
  hold `i_data`/`i_last` stable until acceptance and insert directed or seeded
  `i_valid` gaps (SPEC-2.1/2.3/7.6).
- **Output stimulus and monitoring** — the receive agent applies held-1,
  held-0, toggling and random `i_ready` patterns; port monitors record every
  presentation and consumption (SPEC-4.4).
- **Reference model and scoreboard** — `env/refmodel.sv` and
  `env/scoreboard.sv` check payload placement, ordering, status pulses and
  minimum latency from the spec. The flow-control and system monitors
  independently check `o_ready`, fill, release, throughput and stall/backlog
  behaviour. No checker is relaxed to match the DUT.
- **Port-level SVA** — `sva/port_sva.sv` checks reset values, pulse shape,
  output stability, the mandatory output bubble and legal `o_ready` changes.
- **Functional coverage** — explicit port-derived bins write JSON on every
  run; tool-native covergroups are also enabled where supported. The merger
  combines all runs, and `check_cov.py` checks every required bin except the
  explicitly documented non-goal bins in section 3.
- **Regression** — every registered test accepts `SEED`. The default regression
  runs seeds 1–5 on Verilator; `SEED_START` and `SEEDS` select bounded batches,
  and the sign-off sweep covers seeds 1–20. Waves are optional, not required
  for passing runs.

---

## 2. Feature table

Checking method: **SB** = scoreboard via reference model, **SVA** = port-level
assertions, **both** = SB + SVA. Stimulus: **D** = directed, **R** = random.

| ID | Spec section(s) | Description | Stimulus | Checking | Functional coverage (coverpoints / bins / crosses) | Test name(s) | Priority |
|---|---|---|---|---|---|---|---|
| VP-01 | SPEC-1.1, 1.2 | Reset output values: while `i_rst_n`=0 and until new input, `o_ready`=1, `o_valid`=0, `o_data`=0, `o_packetLost`=0, `o_msgLengthError`=0; asynchronous assert **and** deassert | D | both | cp: reset asserted at cycle 0 / after traffic / mid-packet; bins: each output value during reset | test_reset_outputs, test_reset_async_deassert | P1 |
| VP-02 | SPEC-1.2, 5.5, 7.5 | Reset discards all buffered words incl. partial packet (no error, no indication), clears per-stream history; reset at **every phase** of a packet: during header word 0, during seqNumber word, mid-payload, in the cycle after `i_last` accepted, and immediately after reset release (1-cycle vs multi-cycle reset) | D | both | cp: reset phase; bins: hdr_w0 / hdr_w1 / payload / post_last / post_reset_release × pulse outputs all 0 | test_reset_mid_header_w0, test_reset_mid_seq, test_reset_mid_payload, test_reset_after_last, test_reset_right_after_release | P1 |
| VP-03 | SPEC-2.1 | Acceptance rule: word accepted iff `i_valid`&`o_ready` at rising edge; `o_ready` independent of `i_valid`/`i_data`/`i_last` | D+R | both | cp: i_valid × o_ready per cycle; bins: 00/01/10/11; cross with i_data/i_last values to prove o_ready independence | test_accept_rule, test_ready_independence | P1 |
| VP-04 | SPEC-2.2 | Buffer capacity (decision A): unconsumed words = accepted words whose packet is not yet consumed; `o_ready`=1 whenever fewer than 256 are unconsumed; while a packet is presented (`o_valid`=1) its own words do not count and `o_ready`=0 exactly when 256 further words wait behind it (from the cycle after the 256th is accepted); with no packet presented and ≥256 unconsumed `o_ready` may be 0 or 1 (value not checked) but the total never exceeds 268; `o_ready`=0 because full returns to 1 in the cycle after a consumption; words offered while full are not accepted and must be held | D (fill to both sides of the limit — 255 vs 256 words behind a presented packet — with the output stalled, presented-packet sizes 4 and 12 words) + R | both | cp: unconsumed fill level; bins: 0, 1, 254, 255, 256, 257–267, 268, >268; cp: words behind the presented packet at the limit; bins: 255 behind with `o_ready`=1 (below side), ≥256 behind with `o_ready`=0 (at side); cp: `o_ready` after full; bins: 0 while full, 1 in the cycle after a consume while full | test_buffer_fill_255, test_buffer_full_256, test_buffer_full_hold, test_buffer_release_after_consume, test_backpressure_random | P1 |
| VP-05 | SPEC-2.3, 7.6 | `i_valid` gaps of any length at any point incl. mid-packet; no timeout; `i_valid` while `o_ready`=0 never partially consumed | D+R | both | cp: gap length; bins: 0 (back-to-back), 1, 2, 3, 4–15, 16–256, >256; cross: gap position (header/payload/between packets) | test_valid_gaps, test_valid_gap_mid_packet, test_valid_gaps_flowctl, test_valid_while_not_ready | P1 |
| VP-06 | SPEC-3.1, 3.2 | Header encoding: MSB-first bytes in word; `msgLength` LE at word0 `[31:16]`, `streamId` LE at `[15:0]`, `seqNumber` LE across word1 `[31:24]`=LSB … `[7:0]`=MSB | D (known-answer headers) | SB | cp: msgLength, streamId, seqNumber fields; bins: boundary values 9/45, 1/32, 0/1/0xFFFFFFFF | test_header_encoding | P1 |
| VP-07 | SPEC-3.3, 3.4 | Payload word count `n = ceil((msgLength-8)/4)`; padding bytes of final word unconstrained by DUT | D+R | SB | cp: n; bins: 1..10; cross: n × padding value | test_word_count, test_padding_unconstrained | P2 |
| VP-08 | SPEC-4.1, 4.2 | **Exact `o_data` placement for every legal payload length L = 1…37**: for 1 ≤ L ≤ 36 `o_data = P mod 2^296 = P`, word `wj` at `o_data[32(n-1-j)+31 : 32(n-1-j)]`, bits above `32n` = 0; for L = 37 `o_data = floor(P / 2^24)` — all 37 payload bytes packed MSB-first across `o_data[295:0]` (byte k at `o_data[295-8k -: 8]`, first at `[295:288]`, last at `[7:0]`) and the final word's 3 padding bytes do not appear; header never appears on `o_data` | D — one test per length, distinct payload patterns per word, plus a directed L=37 test with all-distinct payload bytes and recognisable padding | SB | cp: L; bins: 1..37 (each hit exactly once) × n=ceil(L/4); cross: L × random payload | test_payload_len_01 … test_payload_len_37, test_payload_len_37 (directed) | P1 |
| VP-09 | SPEC-4.3 | Padding (decision C): bytes are MSB-first, so the unused **low** bytes of the final word are padding; for 1 ≤ L ≤ 36 the final word is output whole and padding passes through unchanged at the low-bit positions of SPEC-4.2 (never masked/zeroed); for L = 37 the 3 padding bytes do not appear on `o_data` | D+R (random and fixed recognisable padding) | SB | cp: L mod 4; bins: 1,2,3,0; cross: padding value random/fixed | test_padding_passthrough (subset of VP-08 lengths 1,2,3,5,6,7,…), test_payload_len_37 | P1 |
| VP-10 | SPEC-4.4 | Output handshake: `o_data` valid same cycle as `o_valid`; consumed iff `o_valid`&`i_ready`; `o_valid`/`o_data` stable while `i_ready`=0; ≥1 cycle `o_valid`=0 between packets; `o_data` retains last payload while `o_valid`=0 | D+R | both | cp: i_ready pattern; bins: held-1, held-0, alternating, random; cp: o_valid gap; bins: exactly 1, 2, >2; SVA: stability under stall | test_output_handshake, test_output_stall_hold, test_output_valid_gap | P1 |
| VP-11 | SPEC-4.5 | Ordering: exactly one output packet per input packet, same order; never merged/split/duplicated/dropped | R (multi-packet bursts, random lengths/streams) | SB | cp: packet count in vs out; bins: equal; cross: interleaving with stalls | test_ordering_random | P1 |
| VP-12 | SPEC-5.1, 5.2, 5.4 | `o_packetLost`: one-cycle pulse per gapped packet; per-stream rule — first packet never pulses, subsequent pulses iff seq ≠ prev+1 mod 2³² (gaps, duplicates, reordering); timing = cycle immediately after the seqNumber word is accepted; independent of `i_ready`, can occur while output stalled; pulses in input order | D (scripted sequences: in-order, +2 gap, duplicate, backward, burst of gapped buffered packets) + R | both | cp: seq delta per stream; bins: +1 (no pulse), >+1 gap, 0 (duplicate), <0 reorder; cp: pulse width; bin: exactly 1 cycle; cross: pulse vs i_ready=0/1 | test_packetlost_in_order, test_packetlost_gap, test_packetlost_duplicate, test_packetlost_reorder, test_packetlost_timing, test_packetlost_burst_input_order | P1 |
| VP-13 | SPEC-5.3 | Wrap-around: seq 0xFFFFFFFF → 0 is continuous (no pulse); wrap with a gap pulses | D | SB+SVA | cp: seq near wrap; bins: …0xFFFFFFFE→0xFFFFFFFF→0 (continuous), 0xFFFFFFFF→2 (pulse), 0xFFFFFFFF→0xFFFFFFFF (duplicate pulse) | test_seq_wraparound_continuous, test_seq_wraparound_gap | P1 |
| VP-14 | SPEC-3.3, 5.2, 5.5 | All stream IDs 1–32 (incl. boundaries 1 and 32), first packet per stream never pulses, interleaved streams tracked independently; after reset each stream is "first" again | D+R | SB | cp: streamId; bins: 1..32 each ≥1 first-packet + subsequent; cross: streamId × seq behaviour; cp: post-reset first packet | test_all_streams_first_packet, test_stream_boundaries, test_interleaved_streams, test_stream_history_after_reset | P1 |
| VP-15 | SPEC-6.1 | Throughput: input sustains 1 word/clock while `o_ready`=1; output sustains one packet per `2+n` clocks for back-to-back packets with `i_ready`=1 | D (saturated input, i_ready=1) | both | cp: cycles between consumed outputs for back-to-back packets; bins: 2+n for n=1..10 | test_throughput_input, test_throughput_output_backtoback | P2 |
| VP-16 | SPEC-6.2 | Exact latency: final word accepted in cycle N → `o_valid`=1 in cycle N+4 whenever no output stall or earlier-stall backlog applies; at full input rate with `i_ready`=1 every packet has latency exactly 4, including packets accepted while an earlier packet is pending; latency is longer only during an output stall or behind its backlog, and never shorter | D | SB | cp: latency; bins: exactly 4, >4 behind an earlier-stall backlog (`gt4_queued`), >4 during an output stall (`gt4_stalled`); diagnostic violation bins: >4 without stall/backlog (`gt4_other`), <4 (`lt4`) | test_latency_min_n4, test_latency_full_rate, test_latency_queued, test_latency_stalled | P1 |
| VP-17 | SPEC-6.3 | No timeouts anywhere: missing `i_last`, deasserted `i_valid`, deasserted `i_ready` stall indefinitely without error/loss/spurious output | D+R (long stalls, 1000+ cycles) | both | cp: stall duration; bins: short / long / very long; cross: stall on input side × output side | test_no_timeout_input, test_no_timeout_output | P2 |
| VP-18 | SPEC-7.1 | `o_msgLengthError`: framing solely by `i_last`; at final-word acceptance checks 9≤`msgLength`≤45 **and** n = ceil((msgLength−8)/4); on failure one-cycle pulse in the cycle after the final word accepted; no effect on `o_data`/`o_valid`/`o_packetLost`; stays 0 when checks pass; flagged packet still emitted normally | D (msgLength = 0, 8, 9, 45, 46, 0xFFFF; consistent vs inconsistent n) + R | both | cp: msgLength check; bins: pass, range-low fail, range-high fail, count-mismatch fail; cp: pulse width = 1 cycle; cross: error pulse × packet still emitted | test_msglength_valid, test_msglength_range_low, test_msglength_range_high, test_msglength_count_mismatch, test_msglength_error_timing, test_msglength_error_packet_still_emitted | P1 |
| VP-19 | SPEC-2.2, 4.4 | Output back-pressure: `i_ready` patterns (held 0 long, single-cycle pulses, random) combined with input back-pressure (buffer full while output stalled) — no loss, no spurious output, correct resume | R + D | both | cp: i_ready pattern × fill level; bins: (ready held 0, full), (ready held 0, not full), (toggling, full), (random, any) | test_output_backpressure, test_full_buffer_plus_stall, test_stall_resume | P1 |
| VP-20 | SPEC-2.1, 2.3, 4.4, 6.1 | Back-to-back packets: `i_last` on consecutive words, next packet starting the very next cycle; back-to-back accepted words; output-side back-to-back with the mandated ≥1 bubble cycle | D | both | cp: inter-packet input gap; bins: 0 (back-to-back), 1, >1; cross with output bubble ≥1 | test_backtoback_packets, test_backtoback_words | P1 |
| VP-21 | SPEC-2.2, 4.4, 5.4, 6.2 | Combined stress: random payload lengths, all streams, random seq deltas, random `i_valid` gaps, random fill levels up to the SPEC-2.2 full point (256 words behind the presented packet) and beyond, random `i_ready`; checks VP-03…VP-20 properties simultaneously | R (seeded) | both | all coverpoints above hit from random traffic; cross: L × streamId × seq-delta × i_ready pattern sampled at final-word acceptance | test_random_stress (seed sweep), test_stress_cross_exhaustive (separate coverage-closure run) | P2 |

### Current status — packet_handler V8

Spec baseline: commit `44799c6` (`claude-main` with design PR #41 merged).
Final functional regression: 51 registered tests × seeds 1–20 = 1,020/1,020
PASS, with no known-fail or XPASS rows. The separate exhaustive run passed
18,976 packets and hit all 18,944 stress-cross bins. Required functional
coverage is 19,603/19,603 bins. `known_failures.txt` is empty.

| Item | Status | Final evidence |
|---|---|---|
| VP-01 | Verified | Reset values and asynchronous assertion/deassertion pass; `ri_reset_async` 2/2. |
| VP-02 | Verified | All five reset phases and reset-output crosses are 5/5. |
| VP-03 | Verified | Acceptance and ready independence pass; `fc_iv_x_or` 4/4. |
| VP-04 | Verified | Required fill bins 7/7, limit sides 2/2 and full/release bins 2/2; `fgt268` is a violation diagnostic. |
| VP-05 | Verified | Gap lengths 7/7, positions 3/3 and both gap-cross models 21/21; not-ready bins 3/3. The legal 256-cycle boundary is included in `16–256`. |
| VP-06 | Verified | Header msgLength bins 3/3, seqNumber bins 4/4 and streamId bins 32/32. |
| VP-07 | Verified | Input and output payload-word bins are each 10/10. |
| VP-08 | Verified | Input and output length bins are each 37/37, including directed L=37 placement. |
| VP-09 | Verified | Input and output padding bins are each 4/4. |
| VP-10 | Verified | Ready patterns 4/4 and required bubble bins 2/2; handshake SVA passes. `eq1` is explicitly non-goal in section 3. |
| VP-11 | Verified | Ordered-input/output counts match and `sys_ordering_x_stall` is 4/4; every seed has directed input and output stalls. |
| VP-12 | Verified | Sequence behaviour and pulse-timing bins are each 8/8; pulse/ready bins 4/4. |
| VP-13 | Verified | Continuous wrap, wrap gap and wrap duplicate are covered within the 8/8 sequence bins. |
| VP-14 | Verified | First, in-order, gap, duplicate and post-reset-first stream bins are each 32/32. |
| VP-15 | Verified | Input throughput passes and all ten `2+n` output-interval bins are hit; interval diagnostics are dispositioned in section 3. |
| VP-16 | Verified | Required latency bins `eq4`, `gt4_queued` and `gt4_stalled` are 3/3; `lt4` and `gt4_other` are zero. |
| VP-17 | Verified | Stall-duration bins 3/3 and input/output stall crosses 6/6. |
| VP-18 | Verified | msgLength checks 4/4, error timing 1/1 and error/packet-emitted crosses 2/2. |
| VP-19 | Verified | Ready-pattern × fill crosses are 8/8, including random-at-full; offered-while-full and release checks pass. |
| VP-20 | Verified | Inter-packet gaps 3/3 and required input-gap × bubble crosses 6/6; `*_b1` is explicitly non-goal. |
| VP-21 | Verified | All individual stress bins pass; random stress passes seeds 1–20 and the separate exhaustive cross is 18,944/18,944. |

#### Out of contract (no tests required)

| Spec section | Item | Reason |
|---|---|---|
| SPEC-7.2 | Payload longer than 37 bytes | Illegal input; behaviour is explicitly out of contract. |
| SPEC-7.3 | `streamId` outside 1–32 | Illegal input; behaviour is explicitly out of contract. |
| SPEC-7.4 | `i_last` asserted on a header word | Illegal input; behaviour is out of contract and reset is the documented recovery, tested by VP-02. |

SPEC-8 has no open owner questions. BUG-200, BUG-400 and BUG-401 are
`verified fixed` and their GitHub issues are closed. BUG-300 remains
`resolved: spec clarified`; it has no known-failure entries.

---

## 3. Regression and coverage goals

### Commands

```bash
make -C verif/uvm verilator TEST=test_payload_len_37 SEED=1
make -C verif/uvm regress SEEDS=5
make -C verif/uvm coverage-closure
make -C verif/uvm check-cov
```

`coverage-closure` runs `test_stress_cross_exhaustive` once with seed 1 and
covers all 18,944 legal L × streamId × seq-delta × ready-pattern combinations.
The ready pattern is sampled when each packet's final input word is accepted,
so a packet accepted while `i_ready` is held 0 can legally be drained later.

For bounded local batches, run from `verif/uvm` after building once:

```bash
SKIP_BUILD=1 SKIP_COV_BUILD=1 SEED_START=1  bash scripts/regress.sh 5  300
SKIP_BUILD=1 SKIP_COV_BUILD=1 SEED_START=6  bash scripts/regress.sh 10 300
SKIP_BUILD=1 SKIP_COV_BUILD=1 SEED_START=11 bash scripts/regress.sh 15 300
SKIP_BUILD=1 SKIP_COV_BUILD=1 SEED_START=16 bash scripts/regress.sh 20 300
python3 scripts/merge_cov.py reports/cov reports/cov/coverage_merged.json
python3 scripts/check_cov.py reports/cov/coverage_merged.json
```

The CI `verif-uvm` job runs `make -C verif/uvm regress SEEDS=5` in the pinned
Verilator container and uploads the reports. Local builds use OSS CAD Suite,
`-j 2`, `-O0`, and no Docker.

### Pass criteria

- Zero scoreboard mismatches, zero SVA failures and zero unexpected regression
  failures for every run.
- `known_failures.txt` has no entries and the summary has no `XPASS (fixed?)`
  rows. A listed test that passes now fails the regression so stale entries
  cannot be ignored.
- Functional coverage is 100% of required P1/P2 bins and crosses after the
  directed closure run and the 20-seed sweep, excluding only the explicit
  non-goal bins below.
- Verilator code coverage is collected and reported; it is not used to weaken
  or replace any functional check.

### Non-goal diagnostic and optional bins

These bins remain in the JSON and their associated checks remain active, but
they are not stimulus goals. None is silently omitted from the coverage report.

| Bin(s) | Spec-based disposition |
|---|---|
| `buffer_fill.fgt268`, `fc_fill.fgt268` | SPEC-2.2 says legal packets never exceed 268 unconsumed words. A hit is a violation diagnostic, not legal stimulus. |
| `fc_interval_lt_2pn.*` | SPEC-6.1 specifies `2+n` clocks per packet in the ready-high back-to-back steady state. A shorter required interval is a violation diagnostic. |
| `fc_interval_gt_2pn.*` | VP-15 requires the `2+n` bins. Longer intervals can be legal during output stalls or their backlog (SPEC-6.2), so the greater-than bins are diagnostics rather than additional stimulus goals. |
| `fc_bubble.eq1`, `fc_x_inter_bubble.{g0_b1,g1_b1,gt1_b1}` | For legal `n≥1`, SPEC-6.1's ready-high steady-state interval `2+n` is at least 3 cycles; with SPEC-4.4's mandatory low cycle, a one-low-cycle presentation bin would imply an illegal 2-cycle interval for `n=1`. Outside that steady state SPEC-4.4 permits but does not require exactly one low cycle, so these optional timing bins are not required spec coverage. The SVA still enforces at least one bubble. |
| `sys_ordering_count.mismatch` | SPEC-4.5 requires exactly one ordered output per input; a mismatch is a violation diagnostic. |
| `sys_latency.lt4`, `sys_latency.gt4_other` | SPEC-6.2 forbids latency below 4 and permits latency above 4 only during an output stall or its earlier-stall backlog. Both are violation diagnostics; `gt4_other` also raises `uvm_error`. |
