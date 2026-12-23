# packet_handler — Verification Plan

This plan is derived **only** from [docs/spec.md](docs/spec.md) (the black-box
specification, single source of truth). It contains no implementation details
and no RTL-derived knowledge. Every check below cites the spec section it
verifies.

Scope of this document: plan only. No testbench code and no bug reports are
produced here. Anything whose expected behaviour the spec does not define is
listed under "Blocked on spec" and gets no tests.

Tooling is FOSS-only per AGENTS.md: cocotb 2.x on Icarus Verilog, Verilator
(`--binary`, `--coverage`), GTKWave for waves. All testbench code lives under
`verif/` and touches the DUT exclusively through its top-level ports (CI
`spec-guards` job enforces this).

---

## 1. Testbench architecture

```
verif/
  tb_top.sv            # top: DUT instance + port-level SVA checkers + clock/reset gen
  sva/                 # SystemVerilog assertions sampling ONLY top-level ports
  cocotb/              # cocotb 2.x tests (Python), run on Icarus and Verilator
    refmodel.py        #   reference model, written from docs/spec.md only
    scoreboard.py      #   compares DUT outputs against the reference model
    agents.py          #   input driver agent + output receiver agent (Python)
    tests_*.py         #   one cocotb test per VP row (directed + random)
  Makefile             # regression entry point (seed sweep), mirrors root Makefile style
```

- **Input driver agent** — drives `i_data`, `i_valid`, `i_last`; honours the
  acceptance rule (SPEC-2.1): a word is offered until accepted (`i_valid` &
  `o_ready`), held stable while `o_ready` = 0 (SPEC-2.2/7.6), with programmable
  `i_valid` gaps (SPEC-2.3). Random or directed stimulus per test.
- **Output receiver agent** — drives `i_ready` with programmable patterns
  (held-1, held-0, toggling, random) and samples `o_valid`/`o_data` at every
  rising edge; records consumed words (consumed iff `o_valid` & `i_ready`,
  SPEC-4.4).
- **Input monitor** — records every accepted input word (cycle number, word,
  `i_last`), plus cycles where `o_packetLost` / `o_msgLengthError` are high.
- **Reference model** (Python, spec-derived) — reassembles accepted words into
  packets framed solely by `i_last` (SPEC-7.1); computes expected `o_data`
  per SPEC-4.2 — `o_data = P mod 2^296` with word `wj` at
  `o_data[32(n-1-j)+31 : 32(n-1-j)]` for 1 ≤ L ≤ 36, and
  `o_data = floor(P / 2^24)` for L = 37 (all 37 payload bytes packed
  MSB-first, first byte at `o_data[295:288]`, last at `o_data[7:0]`, final-word
  padding dropped) — tracks per-stream last `seqNumber` and computes expected
  `o_packetLost` pulses with input-side timing (SPEC-5); computes expected
  `o_msgLengthError` pulses (SPEC-7.1); models the SPEC-2.2 unconsumed-word
  count (accepted words whose packet is not yet consumed; a consumption frees
  2 header + n payload words) to predict `o_ready` — 1 whenever fewer than 256
  words are unconsumed, and while a packet is presented (`o_valid` = 1) its
  own words do not count so `o_ready` = 0 exactly when 256 further words wait
  behind it; with no packet presented and 256 or more unconsumed `o_ready` may
  be 0 or 1 (value not checked) but the total never exceeds 268 — and minimum
  latency N+4 (SPEC-6.2).
- **Scoreboard** — cycle-accurate comparison of `o_data`/`o_valid`/`o_ready`/
  `o_packetLost`/`o_msgLengthError` against the reference model; flags any
  mismatch with cycle number and port values (input for `bugs/BUG-NNN.md`,
  never weakening a check).
- **Port-level SVA** (in `tb_top.sv` / `sva/`, sampling only top-level ports):
  reset output values (SPEC-1.2); `o_packetLost` and `o_msgLengthError` are
  one-cycle pulses (SPEC-5.1, 7.1); `o_valid`/`o_data` stable while `i_ready`=0
  (SPEC-4.4); at least one `o_valid`=0 cycle between output packets (SPEC-4.4);
  `o_ready` independent of `i_valid`/`i_data`/`i_last` — it may change only
  across an edge with an acceptance, a consumption, or an `o_valid` change
  (SPEC-2.1/2.2); no back-to-back accepted words while `o_ready`=0 (SPEC-2.2).
- **Coverage model** — SystemVerilog covergroups in the testbench plus cocotb
  coverage; coverpoints/bins/crosses per VP row in the table below.
- **Regression** — every test runnable with a `SEED` parameter; regression =
  full directed suite + random suite across a seed list (default 20 seeds,
  overridable via `SEEDS=`), executed on both Icarus and Verilator; waves
  dumped on failure only.
- **Coverage goals** — functional coverage 100% of all P1 and P2 bins in the
  table below before sign-off; code coverage (Verilator `--coverage`) collected
  and reported per regression run.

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
| VP-05 | SPEC-2.3, 7.6 | `i_valid` gaps of any length at any point incl. mid-packet; no timeout; `i_valid` while `o_ready`=0 never partially consumed | D+R | both | cp: gap length; bins: 0 (back-to-back), 1, 2, 3, 4–15, 16–255, >256; cross: gap position (header/payload/between packets) | test_valid_gaps, test_valid_gap_mid_packet, test_valid_while_not_ready | P1 |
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
| VP-21 | SPEC-2.2, 4.4, 5.4, 6.2 | Combined stress: random payload lengths, all streams, random seq deltas, random `i_valid` gaps, random fill levels up to the SPEC-2.2 full point (256 words behind the presented packet) and beyond, random `i_ready`; checks VP-03…VP-20 properties simultaneously | R (seeded) | both | all coverpoints above hit from random traffic; cross: L × streamId × seq-delta × i_ready pattern | test_random_stress (seed sweep, default 20 seeds) | P2 |

### V3 feature-group status

| Item | Status | Implementation / evidence |
|---|---|---|
| VP-06 | Verified; 5-seed regression PASS | `fmt_lengths_seq`, `fmt_packetlost_seq`; raw header-field bins and scoreboard checks |
| VP-07 | Verified; 5-seed regression PASS | Lengths 1–37 exercise word counts 1–10 and randomized padding |
| VP-08 | Verified; 5-seed regression PASS | `fmt_lengths_test` checks every legal length with distinct payload patterns |
| VP-09 | Verified; 5-seed regression PASS | Every `L mod 4` bin is exercised at input and output |
| VP-12 | Verified; 5-seed regression PASS | `fmt_packetlost_test` and `fmt_packetlost_stall_test` check cycle-exact pulses with `i_ready` high and low |
| VP-13 | Verified; 5-seed regression PASS | Continuous wrap, wrap gap and wrap duplicate are directed in `fmt_packetlost_seq` |
| VP-14 | Verified; 5-seed regression PASS | `fmt_streams_test` covers all stream IDs, interleaving, first/subsequent packets and post-reset history |
| SPEC-7.2 | Blocked on spec — no tests | Payload longer than 37 bytes is illegal and out of contract |
| SPEC-7.3 | Blocked on spec — no tests | `streamId` outside 1–32 is illegal and out of contract |
| SPEC-7.4 | Blocked on spec — no tests | `i_last` on a header word is illegal and out of contract |

SPEC-8 contains no `[OPEN]` items. VP-18 (`o_msgLengthError`) is outside the
V3 packet-format/sequence feature group. The combined V3+V5 functional
regression passed 115 runs and recorded five pre-existing V5 BUG-300
known-failures; all V3 `fmt_` bins are covered. The combined code-coverage
rebuild exceeded the local command timeout and remains for CI job `verif-uvm`.

### Blocked on spec (no tests until the owner specifies expected behaviour)

| Spec section | Item | Reason |
|---|---|---|
| SPEC-7.2 | Payload longer than 37 bytes (>10 payload words before `i_last`) | Illegal input; DUT behaviour explicitly out of contract — "blocked on spec" |
| SPEC-7.3 | `streamId` outside 1–32 | Illegal input; out of contract — "blocked on spec" |
| SPEC-7.4 | `i_last` asserted on a header word | Illegal input; out of contract (documented recovery is reset, SPEC-7.5, which **is** tested in VP-02) — "blocked on spec" |

SPEC-8 confirms no `[OPEN]` items remain, so nothing else is blocked.

### Implementation status — packet_handler V7b

VP-16 now implements the clarified SPEC-6.2 without changing RTL or the spec.
`test_latency_full_rate` drives twelve back-to-back one-payload-word packets
with `i_ready` held at 1 and checks first-valid and consume latency exactly 4
for every packet, including the eleven accepted while an earlier packet was
pending. `test_latency_queued` holds the output stalled, queues seven packets,
releases the output, and checks that all six packets behind the stalled head
have latency greater than 4. `test_latency_min_n4` and
`test_latency_stalled` are unchanged.

The system monitor distinguishes ordinary pending packets from a backlog
caused by an output stall. Consequently, full-rate packets accepted behind an
earlier pending packet no longer populate `gt4_queued`; that bin is reserved
for packets behind an earlier-stall backlog. Unexplained latency greater than
4 populates `gt4_other`, while `lt4` remains a violation diagnostic.

Local verification used OSS CAD Suite 2026-12-22 (Verilator 5.055), `-j 2`,
`-O0`, and no Docker. For seeds 1–5, all fifteen `test_latency_min_n4`,
`test_latency_queued`, and `test_latency_stalled` runs passed. Each queued run
recorded `gt4_queued=6` and `gt4_stalled=1`. The five full-rate runs failed
only on the expected BUG-200 exact-latency checks (22 errors per seed), with
`eq4=1`, `gt4_other=11`, and `gt4_queued=0`; all five are listed under BUG-200
in `known_failures.txt`. The full regression remains for CI job `verif-uvm`.

### Implementation status — packet_handler V7

Alignment of the test bench with the updated spec (SPEC-2.2 decision A,
SPEC-3.4/4.2/4.3 decision C). No RTL, spec, or new feature groups changed.

- **Reference model** (`env/refmodel.sv`): legal L=37 packets (msgLength = 45
  with 10 payload words) now expect `o_data = floor(P / 2^24)` per SPEC-4.2;
  lengths 1–36 keep `P mod 2^296`. Packets with an out-of-range or
  inconsistent msgLength are illegal input for which SPEC-4.2 defines no
  placement, so the model keeps the historical `P mod 2^296` expectation for
  them (no spec-defined check is weakened).
- **SVA** (`sva/port_sva.sv`): `a_ready_fill_only` now implements SPEC-2.1 as
  rewritten — `o_ready` may also change across an edge where `o_valid`
  changed (presentation state is an input to `o_ready` per SPEC-2.1/2.2).
- **Fill model** (`tests/flowctl/flowctl_mon.sv`): rewritten per SPEC-2.2
  decision A. While a packet is presented (`o_valid`=1) its own words do not
  count: `o_ready` is checked against the words waiting *behind* it (1 below
  256, 0 from the cycle after the 256th behind-word is accepted). With no
  packet presented, `o_ready`=1 is checked only below 256 unconsumed; at 256
  or more the value is NOT checked (spec allows 0 or 1) but the 268-word
  maximum IS checked every cycle, as is the release rule (`o_ready`=1 in the
  cycle after a consume while full). The environment-core coverage collector
  now frees 2 header + n payload words per consumption and both coverage
  models use the new bins (`fc_fill`/`buffer_fill`: 0, 1, 254, 255, 256,
  257–267, 268, >268; new `fc_limit_sides`: 255-behind-with-`o_ready`=1 and
  ≥256-behind-with-`o_ready`=0).
- **Buffer-full tests reworked** to reach "full" as SPEC-2.2 defines it
  (`plan_fill_first`: a known-size first packet is presented while the buffer
  fills): `test_buffer_fill_255` checks the below side (255 words behind a
  12-word presented packet, 267 unconsumed, `o_ready`=1, no stall),
  `test_buffer_full_256` the at side (256 behind, 268 unconsumed — the spec
  maximum — `o_ready`=0, held offer, release), `test_buffer_full_hold` repeats
  the at side with a 4-word presented packet (full at 260 unconsumed),
  `test_buffer_release_after_consume`, `test_full_buffer_plus_stall`,
  `test_accept_rule`, `test_ready_independence`, `test_output_backpressure`,
  `test_valid_while_not_ready` and the `system_fill_seq` stress fill phase were
  updated to the same definition.
- **New directed test** `test_payload_len_37` (VP-08/VP-09): one legal L=37
  packet with all 37 payload bytes distinct (byte k = k+1) and recognisable
  0xA5 padding; checks every payload byte position on `o_data` and that no
  padding byte appears.
- **Regression script**: a test listed in `known_failures.txt` that passes is
  now reported as "XPASS (fixed?)" and does not fail CI.
- **Seeds 1–5** (OSS CAD Suite 2026-12-22, Verilator 5.055, `-j 2`, `-O0`, no
  Docker; `SKIP_BUILD=1 SKIP_COV_BUILD=1`, code coverage remains for CI job
  `verif-uvm`): 245 runs (49 tests × 5 seeds) — 135 PASS, 110 known-fail, no
  unexpected failure once the new known-failure lines are listed. Two new DUT
  bugs filed:
  **BUG-400** (L=37 payload emitted as `P mod 2^296` instead of
  `floor(P/2^24)`; first 3 payload bytes dropped, padding leaked) and
  **BUG-401** (`o_ready` returns to 1 one cycle late after a consume while
  full, violating the SPEC-2.2 release rule and SPEC-2.1). **BUG-300 is
  resolved: spec clarified** — its symptom (`o_ready`=1 at 256 unconsumed
  words with a packet presented) is legal under decision A; reruns show zero
  `o_ready` value mismatches (the DUT reads 0 exactly when 256 words wait
  behind the presented packet — verified with 12-word and 4-word presented
  packets — and never exceeds 268 unconsumed). **BUG-200 stays open**
  (throughput intervals unchanged by the spec update). Stress seeds 6–20 were
  rerun and fail only with the BUG-400/BUG-401 signatures. Coverage note:
  tests that reach the SPEC-2.2 full point abort at the `a_ready_fill_only`
  SVA on BUG-401 before `report_phase`, so their coverage JSONs are not
  written — `fc_limit_sides.behind256_or0`, `fc_ready_after_full.*`,
  `fc_full_offered` and `fc_fill.f268` therefore read zero in the merged
  report while BUG-401 is open (the below-side bin `behind255_or1` is hit by
  the non-aborting `test_buffer_fill_255`); they populate once BUG-401 is
  fixed. No check was weakened: the monitor still checks `o_ready` every
  cycle where the spec pins its value, the 268-word maximum every cycle, and
  the release rule every cycle.

### Implementation status — packet_handler V6

| Item | Status | Evidence |
|---|---|---|
| VP-11 | Implemented; passing | `test_ordering_random` passes seeds 1–5 with 48 uniquely tagged packets per seed, exactly one ordered output per input, and all four `sys_ordering_x_stall` bins hit. |
| VP-16 | Implemented; passing | `test_latency_min_n4`, `test_latency_queued`, and `test_latency_stalled` pass seeds 1–5. Free-output latency is exactly N+4; queued and stalled consumption latency is >4. `sys_latency` is 4/5; only diagnostic `lt4` is zero because no short-latency violation occurred. |
| VP-17 | Implemented; passing | `test_no_timeout_input` and `test_no_timeout_output` pass seeds 1–5 with 10-, 100-, and 1200-cycle stalls on each side. `sys_stall_duration` is 3/3 and `sys_stall_cross` is 6/6. |
| VP-21 | Implemented; 20-seed sweep has known BUG-300 failures | `test_random_stress` ran seeds 1–20 with randomized lengths, streams, sequence deltas, payloads/padding, input gaps, ready patterns, and a 256-word fill phase. All 37 length, 32 stream, five sequence-delta, and four ready bins are hit. `sys_stress_cross` is 1279/18944. Every seed is listed under BUG-300 in `known_failures.txt`; no independent data, ordering, or pulse mismatch was reported. |
| Diagnostic zero bins | Expected zero | `sys_ordering_count.mismatch` and `sys_latency.lt4` remain zero because no ordering mismatch or shorter-than-four-cycle latency was observed. These are violation diagnostics, not stimulus goals. |

The complete seeds 1–5 functional regression ran 240 runs: 190 passed and 50
were allowed known-failures (45 pre-existing and five V6), with no unexpected
failure. The 30 new directed runs passed and the five V6 stress runs were
known-fail. Stress seeds 6–20 also showed only BUG-300 symptoms. Seed 8 aborted
on the same late `o_ready` release assertion after over-full acceptance, so 19
stress coverage reports were available for the 20-seed merge.

Unhit coverage is limited to the following groups:

- `sys_stress_cross`: 17,665 of 18,944 L×streamId×seq-delta×ready combinations
  were not observed. The short 80-packet random phase plus fill phase cannot
  enumerate the full Cartesian product, and seed 8 contributed no report.
  Every individual L, streamId, seq-delta, and ready bin is covered.
- BUG-300 blocks stress-only `fc_full_offered.cycles`,
  `fc_ready_after_full.full0`, `fc_iv_x_or.{00,10}`, and
  `fc_x_ready_fill.{toggle_full,random_full}` because the DUT does not apply
  the specified back-pressure at 256 words. BUG-200 blocks stress-only
  `fc_interval_eq_2pn.n1` through `n10`; diagnostic `fc_interval_lt_2pn.*`
  remains zero because no shorter interval occurred.
- The stress gap limits are at most seven cycles, so stress-only
  `fc_gap_len.gt256` and
  `fc_gap_cross.{header_g16_255,header_gt256,payload_g16_255,payload_gt256,between_gt256}`
  are unhit; directed VP-05 covers the long-gap bins. Stress-only
  `sys_stall_duration.very_long` and
  `sys_stall_cross.{input_long,input_very_long,output_very_long}` are likewise
  covered by directed VP-17 rather than random stress.
- Stress-only `fc_bubble.{eq1,eq2}` and
  `fc_x_inter_bubble.{g0_b1,g0_b2,g1_b1,g1_b2,gt1_b1,gt1_b2}` remain unhit
  because only greater-than-two-cycle bubbles were observed. These are the
  same local gaps already recorded for V4; no check was weakened.

Local verification used OSS CAD Suite 2026-12-22 (Verilator 5.055), lint first,
then a background two-job `-O0` build. The functional regression used
`SKIP_BUILD=1 SKIP_COV_BUILD=1 STRESS_PACKETS=80 bash scripts/regress.sh 5 300`.
The code-coverage rebuild remains for CI job `verif-uvm`.

### Implementation status — packet_handler V5

| Item | Status | Evidence |
|---|---|---|
| VP-01 | Implemented; passing | `test_reset_outputs` and `test_reset_async_deassert` pass for seeds 1–5. `ri_reset_async` is 2/2 and the reset-phase/output-value crosses are 5/5. |
| VP-02 | Implemented; passing | All five directed reset-phase tests pass for seeds 1–5. `ri_reset_phase` and `ri_reset_phase_x_outputs_reset` are each 5/5. |
| VP-05 | Gap tests passing; back-pressure test blocked by BUG-300 | `test_valid_gaps` and `test_valid_gap_mid_packet` pass for seeds 1–5; `ri_i_valid_gap_x_position` is 21/21. `test_valid_while_not_ready` is a known failure for seeds 1–5 because the DUT keeps `o_ready=1` after 256 unconsumed words (BUG-300). Its three coverage bins are reachable per SPEC-2.2/7.6 but remain 0/3 while that DUT bug is open. |
| VP-18 | Implemented; passing | All six `msgLength` tests pass for seeds 1–5. `ri_msg_length_check` is 4/4, `ri_msg_error_timing` is 1/1, and `ri_msg_error_x_packet_emitted` is 2/2. |
| SPEC-7.2, SPEC-7.3, SPEC-7.4 | **Blocked on spec** | Out-of-contract inputs; no tests added, as listed above. |

Local functional regression used Verilator 5.055 with a two-job `-O0` build,
then `SKIP_BUILD=1 SKIP_COV_BUILD=1 bash scripts/regress.sh 5 300`: 90 runs
passed and five deterministic BUG-300 runs were reported as known-fail. The
code-coverage rebuild and run were not performed locally; CI job `verif-uvm`
runs the default regression on the pull request.

### Implementation status — packet_handler V4

| Item | Status | Evidence |
|---|---|---|
| VP-03 | Blocked by BUG-300 | `test_accept_rule` and `test_ready_independence` are known failures for seeds 1–5. The `fc_iv_x_or` 00 and 10 bins are unhit because the DUT does not assert back-pressure at the specified fill level. |
| VP-04 | Partially verified; BUG-300 | `test_buffer_fill_255` and `test_backpressure_random` pass for seeds 1–5; the other three tests are known failures. `fc_fill` is 6/6, but `fc_full_offered.cycles` and both `fc_ready_after_full` bins are blocked by BUG-300. |
| VP-05 | Gap coverage verified by V5; not-ready coverage blocked by BUG-300 | Duplicate flowctl tests were removed after the merge. V5's `ri_i_valid_gap_x_position` is 21/21. `test_valid_while_not_ready` and all three `ri_valid_while_not_ready` bins remain blocked by BUG-300. |
| VP-10 | Implemented; passing with bubble-coverage gaps | All three tests pass for seeds 1–5 and `fc_ready_pattern` is 4/4. Only `fc_bubble.gt2` is hit; `eq1` and `eq2` remain unhit. |
| VP-15 | Input passing; output blocked by BUG-200 | `test_throughput_input` passes for seeds 1–5. `test_throughput_output_backtoback` is a known failure for seeds 1–5: all ten `fc_interval_eq_2pn` bins are unhit and all ten `fc_interval_gt_2pn` bins are hit. |
| VP-19 | Partially verified; BUG-300 | `test_stall_resume` passes for seeds 1–5; `test_output_backpressure` and `test_full_buffer_plus_stall` are known failures. `fc_x_ready_fill` is 6/8; `toggle_full` and `random_full` are blocked by BUG-300. |
| VP-20 | Implemented; passing with cross-coverage gaps | Both tests pass for seeds 1–5 and `fc_inter_pkt_gap` is 3/3. Only three of nine `fc_x_inter_bubble` bins are hit; the six eq1/eq2 crosses remain unhit. |

The V4 functional regression ran 85 flow-control runs: 45 passed and 40 were
confirmed known failures (35 BUG-300 and five BUG-200). The combined V3+V4+V5
regression ran 205 runs: 160 passed and 45 were known failures, with no
unexpected failure. BUG-300 blocks `fc_iv_x_or.{00,10}`,
`fc_full_offered.cycles`, `fc_ready_after_full.{full0,release1}`,
`fc_x_ready_fill.{toggle_full,random_full}`, and V5's
`ri_valid_while_not_ready.{offered,held_stable,accepted_after_hold}`. BUG-200
blocks `fc_interval_eq_2pn.n1` through `n10`. The diagnostic
`fc_interval_lt_2pn` bins remain 0/10, meaning no shorter-than-spec interval
was observed.

Other flowctl-local zero bins are `fc_bubble.{eq1,eq2}` and
`fc_x_inter_bubble.{g0_b1,g0_b2,g1_b1,g1_b2,gt1_b1,gt1_b2}`. The duplicate
VP-05 local bins `fc_gap_len.g16_255` and
`fc_gap_cross.{header_g16_255,header_gt256,payload_g16_255,payload_gt256,between_g16_255}`
also remain unhit, but their V5 counterparts are covered 21/21; no VP-05 gap
coverage is missing overall. No additional DUT mismatch was observed in these
runs. Local verification used Verilator 5.055 with a two-job `-O0` build and
`SKIP_BUILD=1 SKIP_COV_BUILD=1 bash scripts/regress.sh 5 300`; the code-coverage
rebuild remains for CI job `verif-uvm`.

---

## 3. Regression and coverage goals

- **Regression**: `make -C verif` (or `make verif` from the root once wired in)
  runs the full directed suite plus `test_random_stress` over `SEEDS`
  (default 20 seeds) on Icarus Verilog, and repeats on Verilator
  (`--binary`). Any failure dumps waves (`WAVE=1`) and stops the run.
- **Functional coverage goal**: 100% of all P1 and P2 coverpoint bins and
  crosses listed in the feature table (in particular every payload length
  1–37, every streamId 1–32, all seq-delta bins, the SPEC-2.2 limit sides
  (255 vs 256 words behind a presented packet) and unconsumed fill levels
  255/256/268, and all reset phases) before verification sign-off.
- **Code coverage**: collected with Verilator `--coverage` on the regression
  run and reported alongside functional coverage (reported, not gated).
- **Pass criteria**: zero scoreboard mismatches, zero SVA failures, coverage
  goal met, all seeds green on both simulators.
