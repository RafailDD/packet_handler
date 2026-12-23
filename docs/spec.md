# packet_handler — Black-Box Specification

This document is the single source of truth for the **observable behaviour** of
the `packet_handler` module. It describes only what can be seen at the
top-level ports; it contains no implementation details. A verification team
must be able to check every statement in this document against the DUT without
reading the RTL.

Status tags:

- **[CONFIRMED]** — intended, well-defined behaviour.
- **[OPEN]** — the item was surprising, lossy, or intent-ambiguous in the
  RTL and awaited an owner decision. See SPEC-8 "Open questions for the
  owner"; **all items are currently resolved** (none open).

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
| `o_msgLengthError` | output | 1 | One-cycle pulse flagging an out-of-range or inconsistent `msgLength` (see SPEC-7.1). |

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
  - `o_packetLost` = 0,
  - `o_msgLengthError` = 0.
- Reset discards **all** buffered words, including a partially received
  packet, and clears all per-stream sequence history (see SPEC-5.5 and
  SPEC-6.5). No error or indication is raised for the discarded data.

---

## SPEC-2 Input protocol (transmitter side)

### SPEC-2.1 Acceptance rule [CONFIRMED]

A word is accepted at the rising edge of a cycle in which **both** `i_valid` = 1
and `o_ready` = 1. `o_ready` never depends on `i_valid`, `i_data` or `i_last`;
it depends only on how many accepted words are still unconsumed and on whether
a packet is presented at the output (SPEC-2.2). When a word is accepted, the
transmitter may present the next word in the next cycle.

### SPEC-2.2 Back-pressure and buffering capacity [CONFIRMED]

- An accepted word is **unconsumed** until the packet it belongs to is consumed
  on the output side (SPEC-4.4). Unconsumed words include the words of a
  partially received packet and those of a packet that is presented at the
  output but not yet consumed.
- `o_ready` = 1 whenever fewer than **256** accepted words are still
  unconsumed.
- While a packet is presented at the output (`o_valid` = 1), that packet's own
  words do not count: `o_ready` = 0 exactly when **256 further** accepted words
  are waiting behind the presented packet, starting in the cycle after the
  256th of them is accepted; with fewer than 256 words behind it, `o_ready` = 1.
- While no packet is presented (`o_valid` = 0) and 256 or more words are
  unconsumed, `o_ready` may be 0 or 1; both are legal.
- For legal packets (SPEC-3) there are never more than **268** unconsumed words
  in total: 256 waiting plus one maximum-size packet of 12 words (2 header +
  10 payload).
- If `o_ready` = 0 because the buffer is full, it returns to 1 in the cycle
  after a packet is consumed on the output side.
- While `o_ready` = 0, words offered with `i_valid` = 1 are **not** accepted;
  the transmitter must hold `i_valid`, `i_data` and `i_last` stable until
  `o_ready` returns to 1.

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
  **9–45**, i.e. payload length **1–37 bytes**. Out-of-range or inconsistent
  values are illegal input and are flagged per SPEC-7.1.
- `streamId`: identifies the stream, legal range **1–32**. Values outside
  this range are illegal input (SPEC-7.3).
- `seqNumber`: 32-bit, starts at 1, expected to increment by exactly 1 per
  packet of the same stream (modulo 2³², see SPEC-5.3).

### SPEC-3.4 Payload word count and padding [CONFIRMED]

The payload occupies `n = ceil((msgLength − 8) / 4)` words. When the payload
length is not a multiple of 4, the unused **low** bytes of the final word are
padding (bytes are sent MSB-first, SPEC-3.1, so the payload bytes occupy the
high bytes of that word); the DUT does not inspect or constrain their values
(see SPEC-4.3).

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

- **1 ≤ L ≤ 36** (n ≤ 9, so 32n ≤ 288):

      o_data = P mod 2^296 = P

  and all bits above `32n` are 0.
- **L = 37** (n = 10, so P is 320 bits):

      o_data = floor(P / 2^24)

  Dividing by 2^24 drops exactly the 3 padding bytes of the final word; the
  result is exactly 296 bits and holds **all 37 payload bytes**, the first
  byte at `o_data[295:288]` and the last at `o_data[7:0]`.

Equivalently, at word level:

- **1 ≤ L ≤ 36**: payload word `wj` appears bit-identical at
  `o_data[32(n−1−j)+31 : 32(n−1−j)]` (the first payload word in the highest
  used slot, the last word at `o_data[31:0]`); all bits above `32n` are 0.
  Within each word, byte placement on `o_data` is identical to that on
  `i_data` (first byte of the word at the slot's `[31:24]`).
- **L = 37**: the 37 payload bytes are packed contiguously MSB-first across
  `o_data[295:0]` — payload byte `k` (counting from 0) at
  `o_data[295−8k : 288−8k]`. Equivalently, words `w0 … w8` appear bit-identical
  at `o_data[295−32j : 264−32j]` (each 24 bits lower than the rule above), and
  of the final word `w9` only its first payload byte appears, at
  `o_data[7:0]`; its 3 padding bytes do not appear. No payload byte is lost
  and no padding appears on `o_data`.

Per-length table (`hi` = highest `o_data` bit that can be non-zero). Padding
positions in the remarks refer to the last-word slot `o_data[31:0]`: bytes are
MSB-first (SPEC-3.1), so padding occupies the **low** bits of the final word:

| L (bytes) | n (words) | hi | first payload word `w0` at | last word `w(n−1)` at | remarks |
|---|---|---|---|---|---|
| 1 | 1 | 31 | [31:0] | [31:0] | bits [32:295] = 0; padding at [23:0] passes through |
| 2 | 1 | 31 | [31:0] | [31:0] | bits [32:295] = 0; padding at [15:0] passes through |
| 3 | 1 | 31 | [31:0] | [31:0] | bits [32:295] = 0; padding at [7:0] passes through |
| 4 | 1 | 31 | [31:0] | [31:0] | bits [32:295] = 0 |
| 5 | 2 | 63 | [63:32] | [31:0] | bits [64:295] = 0; padding at [23:0] passes through |
| 6 | 2 | 63 | [63:32] | [31:0] | bits [64:295] = 0; padding at [15:0] passes through |
| 7 | 2 | 63 | [63:32] | [31:0] | bits [64:295] = 0; padding at [7:0] passes through |
| 8 | 2 | 63 | [63:32] | [31:0] | bits [64:295] = 0 |
| 9 | 3 | 95 | [95:64] | [31:0] | bits [96:295] = 0; padding at [23:0] passes through |
| 10 | 3 | 95 | [95:64] | [31:0] | bits [96:295] = 0; padding at [15:0] passes through |
| 11 | 3 | 95 | [95:64] | [31:0] | bits [96:295] = 0; padding at [7:0] passes through |
| 12 | 3 | 95 | [95:64] | [31:0] | bits [96:295] = 0 |
| 13 | 4 | 127 | [127:96] | [31:0] | bits [128:295] = 0; padding at [23:0] passes through |
| 14 | 4 | 127 | [127:96] | [31:0] | bits [128:295] = 0; padding at [15:0] passes through |
| 15 | 4 | 127 | [127:96] | [31:0] | bits [128:295] = 0; padding at [7:0] passes through |
| 16 | 4 | 127 | [127:96] | [31:0] | bits [128:295] = 0 |
| 17 | 5 | 159 | [159:128] | [31:0] | bits [160:295] = 0; padding at [23:0] passes through |
| 18 | 5 | 159 | [159:128] | [31:0] | bits [160:295] = 0; padding at [15:0] passes through |
| 19 | 5 | 159 | [159:128] | [31:0] | bits [160:295] = 0; padding at [7:0] passes through |
| 20 | 5 | 159 | [159:128] | [31:0] | bits [160:295] = 0 |
| 21 | 6 | 191 | [191:160] | [31:0] | bits [192:295] = 0; padding at [23:0] passes through |
| 22 | 6 | 191 | [191:160] | [31:0] | bits [192:295] = 0; padding at [15:0] passes through |
| 23 | 6 | 191 | [191:160] | [31:0] | bits [192:295] = 0; padding at [7:0] passes through |
| 24 | 6 | 191 | [191:160] | [31:0] | bits [192:295] = 0 |
| 25 | 7 | 223 | [223:192] | [31:0] | bits [224:295] = 0; padding at [23:0] passes through |
| 26 | 7 | 223 | [223:192] | [31:0] | bits [224:295] = 0; padding at [15:0] passes through |
| 27 | 7 | 223 | [223:192] | [31:0] | bits [224:295] = 0; padding at [7:0] passes through |
| 28 | 7 | 223 | [223:192] | [31:0] | bits [224:295] = 0 |
| 29 | 8 | 255 | [255:224] | [31:0] | bits [256:295] = 0; padding at [23:0] passes through |
| 30 | 8 | 255 | [255:224] | [31:0] | bits [256:295] = 0; padding at [15:0] passes through |
| 31 | 8 | 255 | [255:224] | [31:0] | bits [256:295] = 0; padding at [7:0] passes through |
| 32 | 8 | 255 | [255:224] | [31:0] | bits [256:295] = 0 |
| 33 | 9 | 287 | [287:256] | [31:0] | bits [288:295] = 0; padding at [23:0] passes through |
| 34 | 9 | 287 | [287:256] | [31:0] | bits [288:295] = 0; padding at [15:0] passes through |
| 35 | 9 | 287 | [287:256] | [31:0] | bits [288:295] = 0; padding at [7:0] passes through |
| 36 | 9 | 287 | [287:256] | [31:0] | bits [288:295] = 0 |
| 37 | 10 | 295 | [295:264] | only the first payload byte of `w9`, at [7:0] | all 37 payload bytes appear: first at [295:288], last at [7:0]; every word sits 24 bits lower than the generic rule; the 3 padding bytes of the final word do not appear |

### SPEC-4.3 Padding [CONFIRMED]

For payload lengths that are not a multiple of 4, the final payload word
carries fewer than four payload bytes. Bytes are sent MSB-first (SPEC-3.1),
so the payload bytes occupy the high bytes of that word and the unused **low**
bytes are padding.

- **1 ≤ L ≤ 36**: the DUT outputs the final word whole: the padding bytes are
  passed through to `o_data` unchanged, at the low-bit positions listed in
  SPEC-4.2. The DUT never masks or zeroes them.
- **L = 37**: the 3 padding bytes of the final word do **not** appear on
  `o_data`; the 37 payload bytes are packed contiguously (SPEC-4.2).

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
  1 word/clock; 0 in the buffer-full cycles defined in SPEC-2.2).
- Output: one word per clock is consumed in steady state; the design sustains
  one packet per `2 + n` clocks on the output side for back-to-back packets
  with `i_ready` held at 1, i.e. the same 1 word/clock rate as the input.

### SPEC-6.2 Minimum latency [CONFIRMED]

If the final word of a packet is accepted in cycle N, and the output side is
not stalled (`i_ready` = 1) and no backlog from an earlier stall remains, then
`o_valid` is 1 in cycle **N + 4** (with `o_data` valid in that same cycle).

The latency is never shorter than 4 cycles. As long as the output side has not
been stalled since the design was last empty, every packet has a latency of
exactly 4, including back-to-back packets at full input rate. The latency is
longer only while the output is stalled, or for packets that are still waiting
behind a backlog caused by an earlier stall.

### SPEC-6.3 Stability under stall [CONFIRMED]

Neither interface has a timeout: a missing `i_last`, a deasserted `i_valid`,
or a deasserted `i_ready` stalls the corresponding side indefinitely without
error, data loss, or spurious output.

---

## SPEC-7 Illegal and unusual input

### SPEC-7.1 `msgLength` out of range or inconsistent [CONFIRMED]

Packet framing is **solely by `i_last`** — `msgLength` never delimits the
packet, and a flagged packet is still emitted normally on the output side.
However, `msgLength` is validated when a packet completes:

- When the final word of a packet (`i_last` = 1) is accepted, the DUT checks
  that **9 ≤ `msgLength` ≤ 45** and that the number of payload words
  actually received, `n`, equals `ceil((msgLength − 8) / 4)`.
- If either check fails, `o_msgLengthError` pulses 1 for exactly one clock
  cycle, high during the cycle immediately **after** the cycle in which the
  final word was accepted (same input-side timing as `o_packetLost`,
  SPEC-5.4). The pulse is only an indication; it does not alter `o_data`,
  `o_valid`, or `o_packetLost`.
- If both checks pass, `o_msgLengthError` stays 0.

### SPEC-7.2 Payload longer than 37 bytes — illegal input [CONFIRMED]

A payload longer than 37 bytes (more than 10 payload words before `i_last`)
violates the packet format of SPEC-3 and is **illegal input**. The DUT's
behaviour for it is out of contract and not specified by this spec.

### SPEC-7.3 `streamId` outside 1–32 — illegal input [CONFIRMED]

`streamId` values outside 1–32 are **illegal input**; the DUT's behaviour for
them is out of contract and not specified by this spec.

### SPEC-7.4 `i_last` during the header — illegal input [CONFIRMED]

Asserting `i_last` on either header word violates the packet format (a legal
packet has at least one payload word, since `msgLength` ≥ 9) and is **illegal
input**; the DUT's behaviour is out of contract and not specified. The
documented recovery mechanism from any resulting misalignment is a reset
(SPEC-7.5).

### SPEC-7.5 Reset mid-packet [CONFIRMED]

Asserting `i_rst_n` at any time (including mid-packet) immediately produces
the reset output values of SPEC-1.2, discards all buffered words (the partial
packet vanishes without any indication), and clears per-stream history, so the
next packet of each stream is treated as that stream's first (SPEC-5.5). After
reset release, normal operation resumes from the next accepted words.

### SPEC-7.6 `i_valid` gaps and `i_valid` while `o_ready` = 0 [CONFIRMED]

Gaps are tolerated indefinitely (SPEC-2.3). Words offered while `o_ready` = 0
are not accepted and must be held (SPEC-2.2); they are never partially
consumed. `o_ready` = 0 occurs only in the buffer-full situations defined in
SPEC-2.2, which also bound the unconsumed-word count (at most 268 for legal
packets).

---

## SPEC-8 Open questions for the owner

**None remain open.** The owner resolved all questions raised during
specification; the decisions are recorded here and are now normative parts of
this spec.

| Item | Topic | Owner decision | Where it landed |
|---|---|---|---|
| OQ-1 | `msgLength` unused for framing | **Alternative B**: cross-check `msgLength` (range 9–45 and consistency with the received payload word count) at packet completion and flag mismatches | New one-cycle pulse output `o_msgLengthError`, specified in SPEC-1.1 and SPEC-7.1 |
| OQ-2 | payload > 37 bytes | **Alternative A**: declared illegal input; truncation is out of contract | SPEC-7.2 |
| OQ-3 | `streamId` outside 1–32 | **Alternative A**: declared illegal input; aliasing is out of contract | SPEC-7.3 |
| OQ-4 | `i_last` during the header | **Alternative A**: declared illegal input; reset is the documented recovery | SPEC-7.4 |
| A | Input buffer capacity and back-pressure | `o_ready` = 1 whenever fewer than 256 accepted words are unconsumed; while a packet is presented (`o_valid` = 1) its own words do not count and `o_ready` = 0 exactly when 256 further accepted words wait behind it; while `o_valid` = 0 with 256 or more unconsumed words `o_ready` may be 0 or 1; never more than 268 unconsumed words for legal packets; a full buffer returns `o_ready` to 1 in the cycle after a packet is consumed | SPEC-2.2; agreeing cross-references in SPEC-2.1, SPEC-6.1 and SPEC-7.6 |
| B | Output throughput | Unchanged: one packet per `2 + n` clocks on the output side for back-to-back packets with `i_ready` = 1 | SPEC-6.1 |
| C | Payload placement for L = 37; padding bit positions | For L = 37 all 37 payload bytes appear on `o_data[295:0]` (first byte at [295:288], last at [7:0]) and the final word's 3 padding bytes do not appear; lengths 1–36 are unchanged. Padding lies in the **low** bits of the final word (MSB-first byte order), not the high bytes | SPEC-3.4, SPEC-4.2 (formula, word-level rule, L = 37 table row, all padding positions), SPEC-4.3 |
| D | Latency of queued packets | A packet is not delayed merely because an earlier packet is pending; this follows from the `2 + n` throughput (decision B). Latency exceeds 4 only during an output stall or behind the backlog it leaves | SPEC-6.2 |

Note: only OQ-1 requires a DUT interface/logic change (the
`o_msgLengthError` port and check); it is to be implemented by a design agent
in a separate `[design]` change. OQ-2/3/4 need no RTL change — they only
declare inputs illegal.

Decisions A and C change normative behaviour and may require DUT changes; any
such work belongs to design agents in separate `[design]` changes. Decision B
records that the throughput number is unchanged. Decision D clarifies
SPEC-6.2 so that it agrees with SPEC-6.1; it adds no new DUT requirement.
