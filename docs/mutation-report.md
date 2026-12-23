# Mutation test report — packet_handler M1

## Method

Each mutant was introduced one at a time into a fresh temporary copy outside the repository. The repository RTL was never edited. Every counted run compiled the mutant and executed `make -C verif/uvm regress SEEDS=1` with at most two jobs. Tool or setup failures are not counted as mutant results.

A mutant is **caught** when at least one registered test fails and **missed** when the complete seed-1 regression passes. All descriptions below are limited to top-level port behaviour, so this report is safe for verification-only readers.

## Summary

- Completed: **10/10**
- Caught: **10**
- Missed: **0**

| Mutant | Feature | Spec section(s) | Result |
|---|---|---|---|
| M01 | Sequence tracking | SPEC-5.2 | Caught |
| M02 | Wrap-around | SPEC-5.3 | Caught |
| M03 | Buffer full | SPEC-2.1, SPEC-2.2 | Caught |
| M04 | Output stall | SPEC-4.4 | Caught |
| M05 | Reset | SPEC-1.2, SPEC-7.5 | Caught |
| M06 | Length check | SPEC-3.3, SPEC-7.1 | Caught |
| M07 | Byte placement | SPEC-4.2, SPEC-4.3 | Caught |
| M08 | Latency and throughput | SPEC-6.1, SPEC-6.2 | Caught |
| M09 | Output stall and data retention | SPEC-4.2, SPEC-4.4 | Caught |
| M10 | Reset history | SPEC-5.5, SPEC-7.5 | Caught |

## Detailed results

### M01 — Sequence tracking

- **Spec broken:** SPEC-5.2.
- **Port-level effect:** For a stream with an established sequence history, an in-order next sequence number can raise o_packetLost, while a backwards non-consecutive value can fail to raise it. The pulse remains on the input side.
- **Compilation and run:** compiled successfully; the seed-1 regression produced a pass/fail summary.
- **Result:** **Caught**.
- **Catching test(s):** `smoke_test`, `random_test`, `test_valid_gaps`, `test_valid_gap_mid_packet`, `test_valid_while_not_ready`, `test_msglength_valid`, `test_msglength_range_low`, `test_msglength_range_high`, `test_msglength_count_mismatch`, `test_msglength_error_timing`, `test_msglength_error_packet_still_emitted`, `fmt_lengths_test`, `fmt_streams_test`, `fmt_packetlost_test`, `fmt_packetlost_stall_test`, `fmt_random_test`, `test_accept_rule`, `test_ready_independence`, `test_buffer_fill_255`, `test_buffer_full_256`, `test_buffer_full_hold`, `test_buffer_release_after_consume`, `test_backpressure_random`, `test_output_valid_gap`, `test_throughput_input`, `test_throughput_output_backtoback`, `test_output_backpressure`, `test_full_buffer_plus_stall`, `test_stall_resume`, `test_backtoback_packets`, `test_backtoback_words`, `test_ordering_random`, `test_latency_full_rate`, `test_latency_queued`, `test_random_stress`.
- **Regression note:** 35 failed and 16 passed out of 51 registered runs; regression exit code 2 was expected for this caught mutant.

### M02 — Wrap-around

- **Spec broken:** SPEC-5.3.
- **Port-level effect:** A packet with seqNumber 0 immediately after 0xFFFFFFFF raises o_packetLost instead of being treated as continuous.
- **Compilation and run:** compiled successfully; the seed-1 regression produced a pass/fail summary.
- **Result:** **Caught**.
- **Catching test(s):** `smoke_test`, `fmt_packetlost_test`, `fmt_packetlost_stall_test`.
- **Regression note:** 3 failed and 48 passed out of 51 registered runs; regression exit code 2.

### M03 — Buffer full

- **Spec broken:** SPEC-2.1, SPEC-2.2.
- **Port-level effect:** o_ready deasserts one word earlier than the specified 256-word limit, so an offered word is not accepted even though fewer than 256 accepted words remain unconsumed.
- **Compilation and run:** compiled successfully; the seed-1 regression produced a pass/fail summary.
- **Result:** **Caught**.
- **Catching test(s):** `test_valid_while_not_ready`, `test_accept_rule`, `test_ready_independence`, `test_buffer_fill_255`, `test_buffer_full_256`, `test_buffer_full_hold`, `test_buffer_release_after_consume`, `test_output_backpressure`, `test_full_buffer_plus_stall`, `test_random_stress`.
- **Regression note:** 10 failed and 41 passed out of 51 registered runs; regression exit code 2.

### M04 — Output stall

- **Spec broken:** SPEC-4.4.
- **Port-level effect:** While i_ready is low and o_valid is high, o_data is forced to zero instead of holding stable, so the receiver can observe a changed payload before consumption.
- **Compilation and run:** compiled successfully; the seed-1 regression produced a pass/fail summary.
- **Result:** **Caught**.
- **Catching test(s):** `smoke_test`, `random_test`, `test_valid_while_not_ready`, `fmt_packetlost_stall_test`, `fmt_random_test`, `test_accept_rule`, `test_ready_independence`, `test_buffer_fill_255`, `test_buffer_full_256`, `test_buffer_full_hold`, `test_buffer_release_after_consume`, `test_backpressure_random`, `test_output_handshake`, `test_output_stall_hold`, `test_output_valid_gap`, `test_output_backpressure`, `test_full_buffer_plus_stall`, `test_stall_resume`, `test_ordering_random`, `test_latency_queued`, `test_latency_stalled`, `test_no_timeout_output`, `test_random_stress`.
- **Regression note:** 23 failed and 28 passed out of 51 registered runs; regression exit code 2.

### M05 — Reset

- **Spec broken:** SPEC-1.2, SPEC-7.5.
- **Port-level effect:** Driving i_rst_n low does not immediately force the specified reset values at o_ready, o_valid, o_data, o_packetLost, and o_msgLengthError; reset behavior waits for a clock edge.
- **Compilation and run:** compiled successfully; the seed-1 regression produced a pass/fail summary.
- **Result:** **Caught**.
- **Catching test(s):** `test_reset_outputs`, `test_reset_async_deassert`, `test_reset_mid_header_w0`, `test_reset_mid_seq`, `test_reset_mid_payload`, `test_reset_after_last`, `test_reset_right_after_release`, `fmt_streams_test`.
- **Regression note:** 8 failed and 43 passed out of 51 registered runs; regression exit code 2.

### M06 — Length check

- **Spec broken:** SPEC-3.3, SPEC-7.1.
- **Port-level effect:** A completed packet with msgLength 46 and a matching ten-word payload can fail to pulse o_msgLengthError even though 46 is outside the legal 9–45 range.
- **Compilation and run:** compiled successfully; the seed-1 regression produced a pass/fail summary.
- **Result:** **Caught**.
- **Catching test(s):** `test_msglength_range_high`, `test_msglength_error_timing`, `test_msglength_error_packet_still_emitted`.
- **Regression note:** 3 failed and 48 passed out of 51 registered runs; regression exit code 2.

### M07 — Byte placement

- **Spec broken:** SPEC-4.2, SPEC-4.3.
- **Port-level effect:** For a 37-byte payload, o_data[7:0] contains the final input word’s low padding byte instead of the 37th payload byte; the other payload bytes can remain correctly placed.
- **Compilation and run:** compiled successfully; the seed-1 regression produced a pass/fail summary.
- **Result:** **Caught**.
- **Catching test(s):** `smoke_test`, `random_test`, `test_reset_async_deassert`, `test_msglength_valid`, `fmt_lengths_test`, `fmt_random_test`, `test_payload_len_37`, `test_accept_rule`, `test_ready_independence`, `test_buffer_fill_255`, `test_buffer_full_256`, `test_buffer_full_hold`, `test_buffer_release_after_consume`, `test_backpressure_random`, `test_throughput_input`, `test_throughput_output_backtoback`, `test_output_backpressure`, `test_full_buffer_plus_stall`, `test_backtoback_packets`, `test_ordering_random`, `test_random_stress`.
- **Regression note:** 21 failed and 30 passed out of 51 registered runs; regression exit code 2.

### M08 — Latency and throughput

- **Spec broken:** SPEC-6.1, SPEC-6.2.
- **Port-level effect:** Payload words reach the output more slowly, so o_valid can appear later than final-word acceptance plus four cycles and back-to-back packets can exceed the specified 2+n output interval.
- **Compilation and run:** compiled successfully; the seed-1 regression produced a pass/fail summary.
- **Result:** **Caught**.
- **Catching test(s):** `random_test`, `test_valid_while_not_ready`, `fmt_random_test`, `test_accept_rule`, `test_buffer_full_256`, `test_buffer_full_hold`, `test_buffer_release_after_consume`, `test_throughput_output_backtoback`, `test_output_backpressure`, `test_full_buffer_plus_stall`, `test_ordering_random`, `test_latency_min_n4`, `test_latency_full_rate`, `test_no_timeout_input`, `test_random_stress`.
- **Regression note:** 15 failed and 36 passed out of 51 registered runs; regression exit code 2.

### M09 — Output stall and data retention

- **Spec broken:** SPEC-4.2, SPEC-4.4.
- **Port-level effect:** For a 37-byte payload, o_data can change after its first presentation while i_ready is low, and can change after consumption instead of retaining the last emitted payload.
- **Compilation and run:** compiled successfully; the seed-1 regression produced a pass/fail summary.
- **Result:** **Caught**.
- **Catching test(s):** `smoke_test`, `random_test`, `test_reset_async_deassert`, `test_msglength_valid`, `fmt_lengths_test`, `fmt_random_test`, `test_payload_len_37`, `test_accept_rule`, `test_ready_independence`, `test_buffer_fill_255`, `test_buffer_full_256`, `test_buffer_full_hold`, `test_buffer_release_after_consume`, `test_backpressure_random`, `test_throughput_input`, `test_throughput_output_backtoback`, `test_output_backpressure`, `test_full_buffer_plus_stall`, `test_backtoback_packets`, `test_ordering_random`, `test_random_stress`.
- **Regression note:** 21 failed and 30 passed out of 51 registered runs; regression exit code 2.

### M10 — Reset history

- **Spec broken:** SPEC-5.5, SPEC-7.5.
- **Port-level effect:** After a later reset, the first packet on streamId 1 can raise o_packetLost by using pre-reset sequence history instead of being treated as the stream’s first packet.
- **Compilation and run:** compiled successfully; the seed-1 regression produced a pass/fail summary.
- **Result:** **Caught**.
- **Catching test(s):** `test_reset_outputs`, `fmt_streams_test`.
- **Regression note:** 2 failed and 49 passed out of 51 registered runs; regression exit code 2.

## Assessment

For these ten mutants at seed 1, detection was **10/10 (100%)**. Every requested feature area had at least one catching test, and there are no missed mutants to disposition. Each functional summary contained 51 registered test runs.

This measures only the selected mutants and the single requested seed; it is not proof that other defects or seeds would be detected.
