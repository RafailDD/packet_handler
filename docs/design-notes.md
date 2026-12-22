# Design notes — packet_handler (implementation details)

> Design-only file. Verification agents must not read this file (see
> "Roles and boundaries" in [AGENTS.md](../AGENTS.md)). The black-box
> behaviour of the DUT is specified exclusively in [spec.md](spec.md).

This file collects the implementation details that used to live in
`AGENTS.md`: internal structure, RTL coding conventions, and known
testbench limitations. None of it is observable at the top-level ports.

## Internal structure of `packet_handler.v`

- Single-file module. Three parts:
  1. **Input FIFO**: 256 words deep, storing `{i_last, i_data}`. Storage is
     `ph_fifo_mem` (bottom of `packet_handler.v`), a synchronous-read
     1-write/1-read memory, followed by a 2-entry prefetch buffer
     (`fbuf0`/`fbuf1`/`fbuf_cnt`) that presents a first-word-fall-through
     interface (`fifo_valid`/`fifo_data`/`fifo_last`/`fifo_rd_en`) to the
     output FSM. `fifo_count` counts every word written and not yet popped
     (memory + in-flight read + buffer), so `o_ready = ~fifo_full` back-
     pressures after exactly 256 words. A word accepted at the input reaches
     the output FSM 3 cycles later (2 more than a combinational-read FIFO).
  2. **Loss detection (input side)**: a 3-state FSM (`in_state`:
     `IN_W1`/`IN_W2`/`IN_DATA`) watches words as they are written into the
     FIFO, keeps the last `seqNumber` per stream in `packetTracker[0:31]`
     (index = `in_streamId[4:0] - 1`, i.e. aliasing mod 32 with 0 ≡ 32),
     with a reset `tracker_valid[0:31]` flag array so the first packet of a
     stream does not pulse. Raises the 1-cycle `o_packetLost` pulse at FIFO
     write time — not aligned with the `o_valid` of the same packet.
  3. **Output FSM**: one-hot 4-state (`IDLE`/`HEADER`/`DATA`/`DONE`).
     Pops the FIFO, captures `msgLength`/`streamId` (word 0) and
     `seqNumber` (word 1) into registers (framing is by `fifo_last` only),
     shifts payload words into the 296-bit `shiftReg`
     (`shiftReg <= {shiftReg[263:0], fifo_data}`), and on the last word loads
     `o_data` and `o_valid <= 1`, holding in `DONE` until `i_ready`.
     - **Throughput (SPEC-6.1)**: in `DONE` with `i_ready` = 1 the next
       packet's word 0 is popped and its header fields captured, and the FSM
       goes straight to `HEADER` (or `IDLE` if no word is waiting), so the
       per-packet loop is `HEADER -> DATA -> DONE` = 2+n cycles. The pop also
       frees one FIFO slot at the consume edge, which is what lets
       `o_ready` return to 1 in the cycle after a consume while full
       (SPEC-2.2 release rule) without ever accepting a 257th word.
     - **L = 37 (SPEC-4.2, decision C)**: on the last word,
       `o_data <= (data_cnt == 9) ? {shiftReg[287:0], fifo_data[31:24]}
                                  : {shiftReg[263:0], fifo_data}`,
       i.e. `floor(P/2^24)` for n = 10 (padding bytes dropped, all 37 payload
       bytes kept) and `P` for L ≤ 36 (padding passed through). The branch is
       keyed on `data_cnt` (the FSM's own payload-word counter), not on
       `msgLength`: with the SRAM macro model the first FIFO word can carry X
       data bits, and a header-keyed mux would propagate X into `o_data`.
- `o_data` is loaded on the DATA→DONE transition so it is valid in the same
  cycle `o_valid` rises (AXI-stream compliant).

## RTL coding conventions

- Single-file module (`packet_handler.v`); one-hot FSM encoding with a
  Vivado-style `(* fsm_encoding = "one_hot" *)` hint (ignored by other tools).
- Async-asserted, async-deasserted active-low reset (`i_rst_n`); the
  integrator is expected to supply a synchronized reset. All always blocks
  are `@(posedge i_clk or negedge i_rst_n)`.
- Memory arrays (`packetTracker`) are written from reset-free always blocks
  for RAM inference; only the `tracker_valid` flags are reset, so no spurious
  `o_packetLost` after reset.
- Lint-clean: must pass `verilator --lint-only -Wall` with zero errors.
  `/* verilator lint_off ... */` pragmas are used sparingly for intentional
  constructs (`TIMESCALEMOD`, `UNUSEDSIGNAL`, `DECLFILENAME`,
  `PINCONNECTEMPTY`).
- RTL files start with a block comment describing the module, interfaces and
  synthesis notes.

## FIFO memory options

- Default: `ph_fifo_mem` is a behavioral model (flip-flops after synthesis).
- Define `PH_SKY130_SRAM` (e.g. `make ... SRAM=1`) to instantiate the Sky130
  OpenRAM macro `sky130_sram_2kbyte_1rw1r_32x512_8` (port 0 writes, port 1
  reads, address MSB tied low) for bits [31:0]; the `i_last` bit stays in
  flops. Simulation then uses `macros/sky130_sram_model.v`.
- The RTL never changes between builds — only `ph_fifo_mem`'s body does.
- Details, area/timing results and post-route numbers:
  [memory_options.md](memory_options.md).

## Known testbench limitations (tests/)

- `tb_basic_sv` and `tb_uvm_sv` print PASSED unconditionally (no output
  comparison). Only the cocotb suite checks `o_data` correctness.
- The UVM scoreboard only checks input-side header fields (not DUT outputs).
- `test_fifo_full_backpressure` and `test_max_length_packet` in
  `tb_cocotb.py` are missing the `@cocotb.test()` decorator and are not run.
- The TerosHDL/Sigasi diagrams (`TerosHDL_diagrams/`, `sigasi_diagrams/`) are
  STALE — they predate the input FIFO and still list `o_packetLostReg` /
  `o_packetLostReg_d`; they do not show `fifo_mem`, `fifo_*` pointers,
  `in_state`, `tracker_valid` or the second FSM. Regenerate them from the
  current RTL before relying on them.

## Related design documentation

- [memory_options.md](memory_options.md) — FIFO memory options (flops vs
  Sky130 SRAM macro), synthesis/P&R results.
- [flow_manager_evaluation.md](flow_manager_evaluation.md) — SiliconCompiler
  vs Bender/Edalize/LogikBench.
- [tardigrade_evaluation.md](tardigrade_evaluation.md) — Tardigrade synthesis
  evaluation.
