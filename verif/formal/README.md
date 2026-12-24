# Formal checks of the packet_handler port rules

Black-box formal verification of `packet_handler` against `docs/spec.md`,
using SymbiYosys (sby) from OSS CAD Suite. The wrapper connects to the DUT
exclusively through the top-level ports of SPEC-1.1; the RTL is passed to
the tools by path and is never inspected.

## How to run

Requires OSS CAD Suite (Yosys + SymbiYosys) on `PATH`:

```bash
curl -sL -o /tmp/occs.tgz https://github.com/YosysHQ/oss-cad-suite-build/releases/download/2026-12-23/oss-cad-suite-linux-x64-20261223.tgz
sudo tar xzf /tmp/occs.tgz -C /opt --strip-components=1
export PATH=/opt/oss-cad-suite/bin:$PATH

cd verif/formal
./run_formal.sh quick   # bounded 20-cycle BMC (3 configs) + cover reachability at 40 cycles; this is what CI runs (< 20 min)
./run_formal.sh deep    # 40-cycle and 150-cycle BMC + unbounded PDR attempt (weekly / manual CI)
make quick               # same via make
```

Individual jobs: `sby legal_bmc20.sby` etc. Each job writes a `<name>/`
directory with `status` and logs.

## Files

| File | Purpose |
|---|---|
| `ph_wrapper.sv` | Wrapper: DUT instance + all assumptions (one place, SPEC-numbered) + assertions + covers. Macros: `PH_LEGAL` (config A, legal packets), none (config B, any input), `PH_SMALL` (small universal rules for the unbounded attempt). |
| `legal_bmc20.sby` / `legal_bmc40.sby` / `legal_bmc150.sby` | Config A BMC at depth 20 / 40 / 150 |
| `any_bmc20.sby` / `any_bmc40.sby` / `any_bmc150.sby` | Config B BMC at depth 20 / 40 / 150 |
| `small_bmc20.sby` / `small_bmc40.sby` | Small rules BMC |
| `small_pdr.sby` | Unbounded proof attempt (abc pdr) of the small rules |
| `legal_cover40.sby` | Cover reachability at depth 40 (all covers must be reached) |
| `run_formal.sh`, `Makefile` | Runners (`quick` / `deep`) |
| `selfcheck.sh` | Mutation self-check: breaks each assertion in a temp copy and confirms the tool reports FAIL |
| `session.log` | Session log of this verification run |

## Configurations

- **Config A (`-DPH_LEGAL`, "legal packets")**: assumptions are exactly what the
  spec demands of a legal transmitter — clean reset at start, offered words held
  while `o_ready=0` (SPEC-2.2/7.6), and the SPEC-3 packet format: no `i_last`
  on header words (SPEC-7.4 boundary), `msgLength` 9–45 (SPEC-3.3), word count
  `n = ceil((msgLength-8)/4)` (SPEC-3.4), all packets on one freely chosen
  stream (`i_watch_stream`, legal subset of SPEC-3.3) so the SPEC-5 model
  covers the whole `o_packetLost` output. Plus all universal rules.
- **Config B (no macro, "any input")**: only the contract-boundary assumptions
  (clean reset, hold-while-stalled, no `i_last` on header words, ≤ 10 payload
  words per `i_last`-framed packet — the SPEC-7.2/7.4 illegal-input
  boundaries). `msgLength`, `streamId`, `seqNumber` are unconstrained. Checks
  the rules that must hold for any in-contract input.
- **Small (`-DPH_SMALL`)**: only the small universal rules (reset values,
  stall stability, bubble, one-cycle pulses, ordering counts, `o_ready` rules,
  latency ≥ 4 / = 4 when never stalled, `o_msgLengthError` rule) — the set the
  unbounded PDR attempt runs on.

## Results

Tool: OSS CAD Suite 2026-12-23 (Yosys 0.72+113, SBY 0.72, boolector / z3 / abc).
DUT: `packet_handler.v` on `claude-main` @ 18b6d7b. See `session.log`.

Status per SPEC section (PROVEN = unbounded by abc pdr; BOUNDED n = BMC
completed to step n with no failure; covers are proven reachable at depth 40
by `legal_cover40` — PASS):

| SPEC | Rule | Config | Result |
|---|---|---|---|
| SPEC-1.2 | reset output values | A/B/small | BOUNDED 20 (A,B,small PASS); 19 small-rule outputs PROVEN unbounded by pdr (pdr TIMEOUT at 28 min, 19/23 outputs proved, rest not concluded) |
| SPEC-1.2 | reset values until new input | A/B/small | BOUNDED 20 (same runs) |
| SPEC-2.1 | `o_ready` independence of `i_valid/i_data/i_last` | — | NOT CHECKED formally (needs a dedicated abstraction; the UVM env checks it) |
| SPEC-2.2 | `o_ready=1` when < 256 unconsumed; presented-packet exclusion; full→release | A/B/small | BOUNDED 20; BOUNDED ~23 (A, 40-cycle job timed out at step 23); BOUNDED 24 (small, 40-cycle job timed out at step 24). The 256-full corner itself needs ≥ 256 buffered words, i.e. depth ≥ ~260 — out of reach, see below |
| SPEC-2.2 | ≤ 268 unconsumed (legal packets) | A | BOUNDED 20 |
| SPEC-2.3/7.6 | hold offered word while `o_ready=0` (assumption) + no partial consume | A/B | assumption; BOUNDED 20 |
| SPEC-3.2/3.3/3.4 | header encoding / ranges / word count (assumptions in A; model in B) | A/B | BOUNDED 20 |
| SPEC-4.1/4.2 | exact `o_data` placement, incl. L = 37 (`floor(P/2^24)`) | A | BOUNDED 20; covers L=1/36/37 PROVEN reachable at 40 |
| SPEC-4.3 | padding pass-through (≤ 36) / dropped (37) | A | same as SPEC-4.2 (same model) |
| SPEC-4.4 | `o_valid`/`o_data` stable while stalled; `o_data` holds while `o_valid=0`; `o_valid=0` after consume | A/B/small | BOUNDED 20; pdr: part of the 19 proved outputs |
| SPEC-4.5 | one output per input, in order, none lost/repeated | A/B | BOUNDED 20 (counts + followed-packet data + drain cover) |
| SPEC-5.1 | `o_packetLost` one-cycle pulse | A/B/small | BOUNDED 20 |
| SPEC-5.2/5.4 | pulse exactly on gap, cycle after seq word | A | BOUNDED 20 |
| SPEC-5.3 | wrap-around mod 2^32 | A | BOUNDED 20; wrap cover reached at depth 40 |
| SPEC-5.5 | reset clears stream history | A | via ASM-RST clean reset + model; BOUNDED 20 |
| SPEC-6.2 | latency ≥ 4; exactly 4 when never stalled | A/B/small | BOUNDED 20 |
| SPEC-7.1 | `o_msgLengthError` rule + one-cycle pulse | A/B | BOUNDED 20 (pulse shape checked in B where errors occur) |
| SPEC-6.1 | throughput 2+n | — | NOT CHECKED (needs sustained steady state; covered by UVM) |

Covers (all PROVEN reachable at depth 40, `legal_cover40` PASS): L = 1, L = 36,
L = 37 followed-and-checked packets, sequence gap pulse, wrap 0xFFFFFFFF→0,
one-cycle and multi-cycle output stall, back-to-back packets, full drain.

## Self-check of the checks

`selfcheck.sh` (plus the follow-up mutations recorded in `session.log`) breaks
each assertion once in a temporary copy of the wrapper — never touching the
RTL — and confirms sby reports FAIL: 20/20 mutations detected (the
buffer-full `o_ready` mutations and the latency bound were re-checked with
early-detectable mutations because the 256-word corner is beyond depth 20).

## What is NOT covered

- **The full 256-word buffer is out of reach**: reaching the `o_ready=0`
  full corner needs ≥ 256 buffered words, i.e. BMC depth ≥ ~260; each step past
  ~20 already costs minutes on the 256×32 buffer, so depth 260+ does not fit in
  the 30-minute per-task budget (measured: depth-40 jobs time out at step
  21–24). The SPEC-2.2 full-buffer rules are therefore asserted but only
  exercised up to the depth reached; the ≤ 268 bound and the full→release
  rule are checked only on the reachable side. This is a known limitation, not
  a pass.
- Unbounded proofs: abc pdr on the small rules proved 19/23 outputs in 28
  min and then hit the timeout (TIMEOUT, not FAIL — no counterexample found).
  The remaining outputs (incl. the latency and full-buffer rules) are NOT
  unbounded-proven. The 150-cycle BMC jobs are configured for the weekly CI
  job but did not complete in this sandbox.
- SPEC-2.1 `o_ready` independence, SPEC-6.1 throughput: not checked here.
- Reset *mid-run* (SPEC-7.5) is not exercised: the configs hold a clean reset at
  the start only, per the task.

## Bugs

No DUT bug was found: every assertion that completed held. No `bugs/BUG-600+`
file was needed.
