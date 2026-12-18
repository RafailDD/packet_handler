# packet_handler — Black-Box Specification

This document is the single source of truth for the **observable behaviour** of
the `packet_handler` module. It describes only what can be seen at the
top-level ports; it contains no implementation details. A verification team
must be able to check every statement in this document against the DUT without
reading the RTL.

Status tags:

- **[CONFIRMED]** — intended, well-defined behaviour.
- **[OPEN]** — the RTL does something surprising, lossy, or intent-ambiguous
  here. The item is **not** guaranteed; see SPEC-9 "Open questions for the
  owner" for the current behaviour, alternatives, and a recommendation.

Cycle convention: all sequential behaviour is sampled on the rising edge of
`i_clk`. "Cycle N" is the interval ending at the N-th rising edge; a signal
"during cycle N" is the value present just before that edge. A transfer
"accepted in cycle N" happens at the N-th rising edge.

---

## SPEC-1 Ports

### SPEC-1.1 Port list [CONFIRMED]

| Port | Direction | Width | Meaning |
|---|---|---|---|
| `i_clk` | input | 1 | Clock. All sequential logic triggers on its rising edge. |
| `i_rst_n` | input | 1 | Active-low reset (see SPEC-1.2). |
| `i_data` | input | 32 | Transmitter data word (see SPEC-3). |
| `i_valid` | input | 1 | Transmitter handshake: a word is offered when `i_valid` = 1. |
| `i_last` | input | 1 | Marks the last word of the current packet. |
| `o_ready` | output | 1 | DUT handshake: the offered word is accepted iff `o_ready` = 1. |
| `o_data` | output | 296 | Receiver data: the payload of one packet (see SPEC-4). |
| `o_valid` | output | 1 | DUT handshake: `o_data` holds a complete payload when `o_valid` = 1. |
| `i_ready` | input | 1 | Receiver handshake: the output word is consumed iff `i_ready` = 1. |
| `o_packetLost` | output | 1 | One-cycle pulse signalling a sequence-number gap (see SPEC-5). |

### SPEC-1.2 Clock and reset [CONFIRMED]

- The design is fully synchronous to `i_clk` except for reset.
- `i_rst_n` is **active-low and asynchronous in both assertion and
  deassertion**: driving it low takes effect immediately, without waiting for
  a clock edge, and releasing it also takes effect immediately. The design
  assumes the surrounding system supplies an externally synchronized reset.
- While reset is asserted, and from the moment it is released until new input
  arrives, the observable outputs are:
  - `o_ready` = 1 (the input buffer is empty),
  - `o_valid` = 0,
  - `o_data` = 0,
  - `o_packetLost` = 0.
- Reset discards **all** buffered words, including a partially received
  packet, and clears all per-stream sequence history (see SPEC-5.5 and
  SPEC-6.5). No error or indication is raised for the discarded data.

---

## SPEC-2 Input protocol (transmitter side)

### SPEC-2.1 Acceptance rule [CONFIRMED]

A word is accepted at the rising edge of a cycle in which **both** `i_valid` = 1
and `o_ready` = 1. `o_ready` never depends on `i_valid`, `i_data` or `i_last`;
it depends only on the internal buffer fill level. When a word is accepted, the
transmitter may present the next word in the next cycle.

### SPEC-2.2 Back-pressure and buffering capacity [CONFIRMED]

- The DUT buffers up to **256 accepted words** that have not yet been emitted
  on the output side.
- `o_ready` = 1 whenever fewer than 256 words are buffered; `o_ready` = 0
  exactly when 256 words are buffered. After the 256th word is accepted,
  `o_ready` reads 0 from the following cycle.
- While `o_ready` = 0, words offered with `i_valid` = 1 are **not** accepted;
  the transmitter must hold `i_valid`, `i_data` and `i_last` stable until
  `o_ready` returns to 1. When a buffered word is consumed on the output side,
  `o_ready` returns to 1 in the following cycle (if the buffer was full).

### SPEC-2.3 Gaps [CONFIRMED]

`i_valid` may deassert between words for any number of cycles, at any point
(including mid-packet). There is no timeout: a partially received packet waits
indefinitely. Back-to-back words (one per cycle) are accepted whenever
`o_ready` = 1.

---

## SPEC-3 Packet format on `i_data`

### SPEC-3.1 Byte order on the 32-bit word [CONFIRMED]

Bytes are sent MSB-first inside each 32-bit word: the first byte of a group of
four occupies `i_data[31:24]`, the next `i_data[23:16]`, then `i_data[15:8]`,
then `i_data[7:0]`. Multi-byte header fields are **little-endian** in the packet
byte stream (least significant byte first).

### SPEC-3.2 Packet layout [CONFIRMED]

A packet is an 8-byte header followed by a payload of 1–37 bytes, carried as
whole 32-bit words. The last word of the packet is marked with `i_last` = 1.

| Word | Packet bytes | Field | Size | Encoding on `i_data` |
|---|---|---|---|---|
| 0 | 0–1 | `msgLength` | 16 bit, LE | LSB at `i_data[31:24]`, MSB at `i_data[23:16]` |
| 0 | 2–3 | `streamId` | 16 bit, LE | LSB at `i_data[15:8]`, MSB at `i_data[7:0]` |
| 1 | 4–7 | `seqNumber` | 32 bit, LE | byte 0 (LSB) at `i_data[31:24]` … byte 3 (MSB) at `i_data[7:0]` |
| 2… | 8… | payload | `msgLength` − 8 bytes | whole words; the final word carries `i_last` = 1 |

### SPEC-3.3 Field ranges [CONFIRMED]

- `msgLength`: total packet size in bytes (header + payload), legal range
  **9–45**, i.e. payload length **1–37 bytes**.
- `streamId`: identifies the stream, legal range **1–32**.
- `seqNumber`: 32-bit, starts at 1, expected to increment by exactly 1 per
  packet of the same stream (modulo 2³², see SPEC-5.3).

### SPEC-3.4 Payload word count and padding [CONFIRMED]

The payload occupies `n = ceil((msgLength − 8) / 4)` words. When the payload
length is not a multiple of 4, the unused high bytes of the final word are
padding; the DUT does not inspect or constrain their values (see SPEC-4.3).

---

## SPEC-4 Output data path (receiver side)

### SPEC-4.1 What `o_data` contains [CONFIRMED]

`o_data` carries **only the payload** of one packet. The three header fields
are consumed and do not appear anywhere on `o_data` or any other output.

### SPEC-4.2 Exact placement for every legal payload length [CONFIRMED]

Let the payload words be `w0 … w(n−1)` in arrival order (`w(n−1)` is the word
with `i_last` = 1), and let

    P = w0·2^(32(n−1)) + w1·2^(32(n−2)) + … + w(n−1)      (first word most significant)

Then, for every legal payload length L = msgLength − 8 (1 ≤ L ≤ 37):

    o_data = P mod 2^296

Equivalently, at word level: payload word `wj` appears bit-identical at
`o_data[32(n−1−j)+31 : 32(n−1−j)]` (the first payload word in the highest used
slot, the last word at `o_data[31:0]`); all bits above `32n` are 0. Within
each word, byte placement on `o_data` is identical to that on `i_data`
(first byte of the word at the slot's `[31:24]`).

Per-length table (`hi` = highest `o_data` bit that can be non-zero):

| L (bytes) | n (words) | hi | first payload word `w0` at | last word `w(n−1)` at | remarks |
|---|---|---|---|---|---|
| 1 | 1 | 31 | [31:0] | [31:0] | bits [32:295] = 0; padding bytes of the last word at [8:31] pass through |
| 2 | 1 | 31 | [31:0] | [31:0] | bits [32:295] = 0; padding at [16:31] passes through |
| 3 | 1 | 31 | [31:0] | [31:0] | bits [32:295] = 0; padding at [24:31] passes through |
| 4 | 1 | 31 | [31:0] | [31:0] | bits [32:295] = 0 |
| 5 | 2 | 63 | [63:32] | [31:0] | bits [64:295] = 0; padding at [40:63] passes through |
| 6 | 2 | 63 | [63:32] | [31:0] | bits [64:295] = 0; padding at [48:63] passes through |
| 7 | 2 | 63 | [63:32] | [31:0] | bits [64:295] = 0; padding at [56:63] passes through |
| 8 | 2 | 63 | [63:32] | [31:0] | bits [64:295] = 0 |
| 9 | 3 | 95 | [95:64] | [31:0] | bits [96:295] = 0; padding at [72:95] passes through |
| 10 | 3 | 95 | [95:64] | [31:0] | bits [96:295] = 0; padding at [80:95] passes through |
| 11 | 3 | 95 | [95:64] | [31:0] | bits [96:295] = 0; padding at [88:95] passes through |
| 12 | 3 | 95 | [95:64] | [31:0] | bits [96:295] = 0 |
| 13 | 4 | 127 | [127:96] | [31:0] | bits [128:295] = 0; padding at [104:127] passes through |
| 14 | 4 | 127 | [127:96] | [31:0] | bits [128:295] = 0; padding at [112:127] passes through |
| 15 | 4 | 127 | [127:96] | [31:0] | bits [128:295] = 0; padding at [120:127] passes through |
| 16 | 4 | 127 | [127:96] | [31:0] | bits [128:295] = 0 |
| 17 | 5 | 159 | [159:128] | [31:0] | bits [160:295] = 0; padding at [136:159] passes through |
| 18 | 5 | 159 | [159:128] | [31:0] | bits [160:295] = 0; padding at [144:159] passes through |
| 19 | 5 | 159 | [159:128] | [31:0] | bits [160:295] = 0; padding at [152:159] passes through |
| 20 | 5 | 159 | [159:128] | [31:0] | bits [160:295] = 0 |
| 21 | 6 | 191 | [191:160] | [31:0] | bits [192:295] = 0; padding at [168:191] passes through |
| 22 | 6 | 191 | [191:160] | [31:0] | bits [192:295] = 0; padding at [176:191] passes through |
| 23 | 6 | 191 | [191:160] | [31:0] | bits [192:295] = 0; padding at [184:191] passes through |
| 24 | 6 | 191 | [191:160] | [31:0] | bits [192:295] = 0 |
| 25 | 7 | 223 | [223:192] | [31:0] | bits [224:295] = 0; padding at [200:223] passes through |
| 26 | 7 | 223 | [223:192] | [31:0] | bits [224:295] = 0; padding at [208:223] passes through |
| 27 | 7 | 223 | [223:192] | [31:0] | bits [224:295] = 0; padding at [216:223] passes through |
| 28 | 7 | 223 | [223:192] | [31:0] | bits [224:295] = 0 |
| 29 | 8 | 255 | [255:224] | [31:0] | bits [256:295] = 0; padding at [232:255] passes through |
| 30 | 8 | 255 | [255:224] | [31:0] | bits [256:295] = 0; padding at [240:255] passes through |
| 31 | 8 | 255 | [255:224] | [31:0] | bits [256:295] = 0; padding at [248:255] passes through |
| 32 | 8 | 255 | [255:224] | [31:0] | bits [256:295] = 0 |
| 33 | 9 | 287 | [287:256] | [31:0] | bits [288:295] = 0; padding at [264:287] passes through |
| 34 | 9 | 287 | [287:256] | [31:0] | bits [288:295] = 0; padding at [272:287] passes through |
| 35 | 9 | 287 | [287:256] | [31:0] | bits [288:295] = 0; padding at [280:287] passes through |
| 36 | 9 | 287 | [287:256] | [31:0] | bits [288:295] = 0 |
| 37 | 10 | 295 | only `w0[7:0]` survives, at [295:288] (`w0[31:8]` is lost) | [31:0] | `o_data` = low 296 bits of the 10-word concatenation: the first 3 payload bytes do not appear; padding bytes of the last word pass through at [23:0] |

### SPEC-4.3 Padding [CONFIRMED]

For payload lengths that are not a multiple of 4, the DUT outputs the final
word whole: the padding bytes (the high bytes of the last word that carry no
payload) are passed through to `o_data` unchanged. The DUT never masks or
zeroes them.

### SPEC-4.4 Output handshake [CONFIRMED]

- `o_data` is valid in the **same cycle** in which `o_valid` = 1.
- An output word is consumed at the rising edge of a cycle in which
  `o_valid` = 1 and `i_ready` = 1.
- While `i_ready` = 0, `o_valid` and `o_data` hold their values stable
  indefinitely (no timeout, no data loss).
- After a consumed output word, `o_valid` = 0 for at least one cycle before
  the next packet can be presented (there are no back-to-back `o_valid`
  cycles).
- `o_data` retains the last emitted payload while `o_valid` = 0; it only
  changes when a new packet completes.

### SPEC-4.5 Ordering [CONFIRMED]

Exactly one output packet is produced per input packet, in the same order as
the input packets. Packets are never merged, split, duplicated or dropped on
the output side (loss is only ever *signalled* via `o_packetLost`, SPEC-5).

---

## SPEC-5 o_packetLost — sequence-continuity signalling

### SPEC-5.1 Pulse shape [CONFIRMED]

`o_packetLost` is a **one-cycle pulse**: when a gap is detected it is 1 for
exactly one clock cycle and 0 otherwise.

### SPEC-5.2 Per-stream continuity rule [CONFIRMED]

For each `streamId` independently: the **first** packet observed for a stream
(after reset) never raises `o_packetLost`. Every subsequent packet of that
stream raises the pulse iff its `seqNumber` is not equal to
`(previous seqNumber of that stream + 1) mod 2^32`. This covers gaps (jump
forward), duplicates and reordering — any non-consecutive value pulses.

### SPEC-5.3 Wrap-around [CONFIRMED]

The comparison is modulo 2³²: `seqNumber` = 0 immediately after `seqNumber` =
0xFFFFFFFF is continuous and does **not** pulse.

### SPEC-5.4 Timing [CONFIRMED]

The pulse is generated on the **input side**: `o_packetLost` is 1 during the
cycle immediately **after** the cycle in which the packet's second header word
(the `seqNumber` word) is accepted (`i_valid` = 1 and `o_ready` = 1). It is not
aligned with `o_valid`/`o_data` of the same packet, does not depend on
`i_ready`, and can occur while the output side is stalled or idle. Each
gapped packet produces its own pulse, at the moment its header is accepted —
so pulses for a burst of already-buffered gapped packets appear in input
order, one cycle after each `seqNumber` word is accepted.

### SPEC-5.5 Reset behaviour [CONFIRMED]

Reset clears the per-stream history: the first packet of every stream after a
reset never raises `o_packetLost`, even if its `seqNumber` jumps (e.g. from a
pre-reset stream). `o_packetLost` = 0 while reset is asserted.

---

## SPEC-6 Latency and throughput (observable guarantees)

### SPEC-6.1 Throughput [CONFIRMED]

- Input: one word per clock is accepted as long as `o_ready` = 1 (sustained
  1 word/clock; 0 while the 256-word buffer is full, SPEC-2.2).
- Output: one word per clock is consumed in steady state; the design sustains
  one packet per `2 + n` clocks on the output side for back-to-back packets
  with `i_ready` held at 1, i.e. the same 1 word/clock rate as the input.

### SPEC-6.2 Minimum latency [CONFIRMED]

If the final word of a packet is accepted in cycle N, and the output side is
not stalled (`i_ready` = 1) and has no earlier packet pending, then `o_valid`
is 1 in cycle **N + 4** (with `o_data` valid in that same cycle). The latency
is never shorter than 4 cycles; it is longer whenever words are already
buffered ahead of the packet or the output side is stalled.

### SPEC-6.3 Stability under stall [CONFIRMED]

Neither interface has a timeout: a missing `i_last`, a deasserted `i_valid`,
or a deasserted `i_ready` stalls the corresponding side indefinitely without
error, data loss, or spurious output.

---

## SPEC-7 Illegal and unusual input

### SPEC-7.1 `msgLength` out of range or inconsistent [OPEN]

The DUT frames packets **solely by `i_last`**; `msgLength` is parsed but never
used to delimit or validate the packet. Out-of-range values (e.g. < 9 or
> 45) and values inconsistent with the actual number of words before
`i_last` are silently accepted, and the output follows `i_last`. See OQ-1.

### SPEC-7.2 Payload longer than 37 bytes [OPEN]

Only reachable when `i_last` arrives later than `msgLength` implies. The
output bus is 296 bits wide, so the earliest payload bytes are silently
dropped and `o_data` holds only the last 37 bytes' worth of bits (see the L=37
row of SPEC-4.2). See OQ-2.

### SPEC-7.3 `streamId` outside 1–32 [OPEN]

No error is raised. The stream is selected by the low 5 bits of `streamId`
minus 1, so values alias modulo 32: `streamId` = 0 behaves exactly like
`streamId` = 32, `streamId` = 33 like `streamId` = 1, and in general
`streamId` = s and s + 32k share one sequence tracker. See OQ-3.

### SPEC-7.4 `i_last` during the header [OPEN]

- `i_last` = 1 on the first header word is ignored by the loss detector; the
  next word is still treated as the `seqNumber` word.
- `i_last` = 1 on the `seqNumber` word ends the loss-detection packet, but the
  output side still waits for at least one payload word; the next packet's
  words are consumed as that payload.
- In both cases packet framing on the two sides desynchronizes and only a
  reset restores alignment. See OQ-4.

### SPEC-7.5 Reset mid-packet [CONFIRMED]

Asserting `i_rst_n` at any time (including mid-packet) immediately produces
the reset output values of SPEC-1.2, discards all buffered words (the partial
packet vanishes without any indication), and clears per-stream history, so the
next packet of each stream is treated as that stream's first (SPEC-5.5). After
reset release, normal operation resumes from the next accepted words.

### SPEC-7.6 `i_valid` gaps and `i_valid` while `o_ready` = 0 [CONFIRMED]

Gaps are tolerated indefinitely (SPEC-2.3). Words offered while `o_ready` = 0
are not accepted and must be held (SPEC-2.2); they are never partially
consumed.

---

## SPEC-8 Open questions for the owner

Each item lists the RTL's current (port-observable) behaviour, at least one
alternative, and a recommendation. Until the owner decides, these behaviours
are **not** guaranteed by this spec.

### OQ-1 — `msgLength` is parsed but unused for framing

- **Current behaviour:** packet boundaries are determined only by `i_last`;
  `msgLength` is accepted without any range or consistency check and has no
  effect on `o_data`, `o_valid` or `o_packetLost` (SPEC-7.1).
- **Alternative A:** keep `i_last` framing and treat `msgLength` as
  informational only (document that it is not checked).
- **Alternative B:** cross-check `msgLength` against the word count up to
  `i_last` and flag mismatches (would need a new error output or an
  `o_packetLost`-style pulse).
- **Recommendation:** Alternative A. `i_last` framing matches the
  handshake protocol and every existing test; declare out-of-range or
  inconsistent `msgLength` illegal input.

### OQ-2 — payload longer than 37 bytes is silently truncated

- **Current behaviour:** if more than 10 payload words arrive before
  `i_last`, `o_data` keeps only the low 296 bits of the concatenation; the
  earliest payload bytes are lost with no indication (SPEC-7.2).
- **Alternative A:** declare payloads > 37 bytes illegal (guaranteed by
  `msgLength` ≤ 45) and leave the truncation as out-of-contract behaviour.
- **Alternative B:** add an error indication (e.g. reuse `o_packetLost` or a
  new port) when the payload exceeds 296 bits.
- **Recommendation:** Alternative A, since legal packets can never exceed 37
  payload bytes; add the error flag only if the owner wants hardening against
  buggy transmitters.

### OQ-3 — out-of-range `streamId` aliases modulo 32

- **Current behaviour:** the tracker index is `(streamId mod 32) − 1` style
  aliasing: `streamId` = 0 shares the tracker of stream 32, 33 of stream 1,
  and generally s and s + 32k collide; no error is raised (SPEC-7.3).
- **Alternative A:** treat `streamId` outside 1–32 as illegal input and
  document the aliasing as out-of-contract.
- **Alternative B:** ignore sequence checking for out-of-range `streamId`s,
  or pulse an error.
- **Recommendation:** Alternative A; if hardening is wanted, B's "ignore"
  avoids false `o_packetLost` pulses from aliased streams.

### OQ-4 — `i_last` during the header desynchronizes framing

- **Current behaviour:** `i_last` on header word 0 is ignored by the loss
  detector; `i_last` on header word 1 ends the loss-detection packet but the
  output side consumes the *next* packet's words as payload. Both sides stay
  misaligned until reset (SPEC-7.4).
- **Alternative A:** declare `i_last` on a header word illegal (impossible
  for legal packets, since `msgLength` ≥ 9 implies ≥ 1 payload word) and
  document that reset is the recovery mechanism.
- **Alternative B:** make the two sides ignore `i_last` until at least one
  payload word has been seen, so a malformed packet cannot desynchronize a
  legal successor.
- **Recommendation:** Alternative A (document as illegal); B is a
  robustness improvement if the owner wants it.
