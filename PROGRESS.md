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
