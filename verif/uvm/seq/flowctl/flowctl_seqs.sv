// flowctl_seqs.sv — sequences for the flow-control feature group
// (vplan VP-03/04/05/10/15/19/20). fc_script_seq is a scripted sequence: the
// test (or a subclass) fills the word stream and the i_ready script through
// the helper tasks, then start() sends them as one flowctl_item to the
// flowctl driver. Packet encoding follows docs/spec.md SPEC-3.1/3.2 only.
package ph_flowctl_seqs_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import ph_flowctl_item_pkg::*;
  import ph_flowctl_driver_pkg::*;
  import ph_rand_pkg::*;
  import ph_rx_agent_pkg::*;

  class fc_script_seq extends uvm_sequence#(flowctl_item);
    // word stream
    bit [31:0]   words[$];
    bit          lasts[$];
    int unsigned gaps[$];
    // i_ready script
    int unsigned rkind[$];
    int unsigned raux[$];
    int unsigned rpat[$];
    // helpers state
    ph_rand      rng;
    int unsigned seed;
    bit          seen[32];
    bit [31:0]   last_seq[32];

    `uvm_object_utils_begin(fc_script_seq)
      `uvm_field_int(seed, UVM_ALL_ON)
    `uvm_object_utils_end

    function new(string name = "fc_script_seq");
      super.new(name);
      seed = 1;
      rng = null;
    endfunction

    task reset_script();
      words.delete();
      lasts.delete();
      gaps.delete();
      rkind.delete();
      raux.delete();
      rpat.delete();
      rng = new((seed == 0) ? 32'hFC01_0001 : seed);
      for (int i = 0; i < 32; i++) begin
        seen[i] = 1'b0;
        last_seq[i] = 32'h0;
      end
    endtask

    // in-order sequence number for a stream (first packet never pulses,
    // SPEC-5.2; subsequent packets increment by exactly 1)
    function bit [31:0] next_seq(int unsigned stream);
      bit [31:0] s;
      if (stream < 1 || stream > 32) begin
        `uvm_error("FCSEQ", $sformatf("stream %0d out of range 1..32", stream))
        return 32'h1;
      end
      if (!seen[stream-1]) begin
        seen[stream-1] = 1'b1;
        last_seq[stream-1] = 32'h1;
        return 32'h1;
      end
      s = last_seq[stream-1] + 32'd1;
      last_seq[stream-1] = s;
      return s;
    endfunction

    task add_word(bit [31:0] w, bit l, int unsigned gap_after);
      words.push_back(w);
      lasts.push_back(l);
      gaps.push_back(gap_after);
    endtask

    task add_ready(int unsigned kind, int unsigned aux, int unsigned pat);
      rkind.push_back(kind);
      raux.push_back(aux);
      rpat.push_back(pat);
    endtask

    // Append one packet encoded per SPEC-3.1/3.2. gap_mid is the i_valid gap
    // after every word except the packet's last; gap_last is the gap after
    // the i_last word (i.e. the inter-packet gap, SPEC-2.3).
    task add_packet(int unsigned msgLength, int unsigned streamId, bit [31:0] seq,
                    int unsigned payload_len, int unsigned gap_mid, int unsigned gap_last);
      int unsigned n;
      bit [31:0] w;
      bit [7:0]  payload[$];
      if (rng == null) reset_script();
      n = (payload_len + 3) / 4;                       // SPEC-3.4
      for (int i = 0; i < payload_len; i++)
        payload.push_back(rng.next()[7:0]);
      // word 0: msgLength LE at [31:16], streamId LE at [15:0] (SPEC-3.2)
      add_word({msgLength[7:0], msgLength[15:8], streamId[7:0], streamId[15:8]},
               1'b0, gap_mid);
      // word 1: seqNumber LE, byte 0 (LSB) at [31:24] (SPEC-3.2)
      add_word({seq[7:0], seq[15:8], seq[23:16], seq[31:24]}, 1'b0, gap_mid);
      // payload words, MSB-first bytes inside each word (SPEC-3.1)
      for (int unsigned j = 0; j < n; j++) begin
        w = 32'h0;
        for (int b = 0; b < 4; b++) begin
          int unsigned k = 4*j + b;
          bit [7:0] byteval;
          if (k < payload_len) byteval = payload[k];
          else                 byteval = rng.next()[7:0];  // padding: unconstrained (SPEC-4.3)
          w = (w << 8) | byteval;
        end
        add_word(w, (j == n-1), (j == n-1) ? gap_last : gap_mid);
      end
    endtask

    // Append a legal packet with n payload words (1..10) on `stream`,
    // in-order seq, consistent msgLength (no SPEC-7.1 error).
    task add_packet_n(int unsigned n, int unsigned stream,
                      int unsigned gap_mid, int unsigned gap_last);
      int unsigned L;
      if (n < 1 || n > 10) begin
        `uvm_error("FCSEQ", $sformatf("payload words %0d out of range 1..10", n))
        return;
      end
      L = (n == 10) ? 37 : (4*(n-1) + 1);              // legal 1..37 (SPEC-3.3)
      add_packet(8 + L, stream, next_seq(stream), L, gap_mid, gap_last);
    endtask

    // Append a legal packet with n payload words on `stream` and then overwrite
    // the per-word gaps: gap_list[i] is the i_valid gap after word i of the
    // packet (word 0 = first header word); entries beyond the list stay 0.
    task add_packet_gaps(int unsigned n, int unsigned stream, int unsigned gap_list[$]);
      int unsigned base;
      base = words.size();
      add_packet_n(n, stream, 0, 0);
      for (int unsigned i = 0; i < gap_list.size() && (base + i) < words.size(); i++)
        gaps[base + i] = gap_list[i];
    endtask

    // Append complete legal packets whose total word count is exactly
    // `target` (2 header + n payload words each, 3..12 words per packet),
    // back-to-back (gap 0), with strictly in-order sequence numbers.
    // Used to drive the buffer fill level to an exact value (SPEC-2.2).
    task plan_fill(int unsigned target, int unsigned stream);
      int unsigned remaining;
      remaining = target;
      if (target < 3) begin
        `uvm_error("FCSEQ", $sformatf("plan_fill(%0d): minimum packet is 3 words", target))
        return;
      end
      while (remaining > 0) begin
        if (remaining >= 15) begin
          add_packet_n(10, stream, 0, 0);              // 12 words
          remaining -= 12;
        end else if (remaining <= 12) begin
          add_packet_n(remaining - 2, stream, 0, 0);   // 3..12 words
          remaining = 0;
        end else begin
          // remaining is 13 or 14: emit 3 words, leaving 10 or 11
          add_packet_n(1, stream, 0, 0);
          remaining -= 3;
        end
      end
    endtask

    // Append a first packet of `first_n` payload words (first_n+2 words
    // total) and then complete legal packets up to `target` words in total.
    // With i_ready held 0 the first packet is the one presented at the
    // output while the buffer fills, so the SPEC-2.2 full point is reached
    // at target = 256 + (first_n+2) unconsumed words (256 words waiting
    // behind the presented packet). Used by the buffer-full tests to reach
    // "full" exactly as SPEC-2.2 (decision A) defines it.
    task plan_fill_first(int unsigned target, int unsigned first_n, int unsigned stream);
      int unsigned rem;
      if (first_n < 1 || first_n > 10) begin
        `uvm_error("FCSEQ", $sformatf("plan_fill_first: first_n=%0d out of range 1..10", first_n))
        return;
      end
      add_packet_n(first_n, stream, 0, 0);
      rem = target - (first_n + 2);
      if (rem == 0) return;
      if (rem < 3) begin
        `uvm_error("FCSEQ", $sformatf("plan_fill_first(%0d, %0d): remainder %0d below minimum packet",
                   target, first_n, rem))
        return;
      end
      plan_fill(rem, stream);
    endtask

    task body();
      flowctl_item it;
      it = flowctl_item::type_id::create("it");
      it.words = words;
      it.lasts = lasts;
      it.gaps  = gaps;
      it.rkind = rkind;
      it.raux  = raux;
      it.rpat  = rpat;
      start_item(it);
      finish_item(it);
    endtask
  endclass

  // ---------------------------------------------------------------
  // fc_random_traffic_seq — seeded random traffic for the random
  // back-pressure tests (VP-04/VP-19): random legal payload lengths,
  // random streams, in-order seqs, random i_valid gaps and random
  // inter-packet gaps; the i_ready pattern is set by the test.
  // ---------------------------------------------------------------
  class fc_random_traffic_seq extends fc_script_seq;
    int unsigned num_packets;
    int unsigned gap_max;
    int unsigned inter_gap_max;

    `uvm_object_utils_begin(fc_random_traffic_seq)
      `uvm_field_int(num_packets, UVM_ALL_ON)
      `uvm_field_int(gap_max, UVM_ALL_ON)
      `uvm_field_int(inter_gap_max, UVM_ALL_ON)
    `uvm_object_utils_end

    function new(string name = "fc_random_traffic_seq");
      super.new(name);
      num_packets = 300;
      gap_max = 4;
      inter_gap_max = 3;
    endfunction

    task body();
      int unsigned stream;
      int unsigned n;
      reset_script();
      for (int unsigned i = 0; i < num_packets; i++) begin
        stream = rng.range(1, 32);
        n = rng.range(1, 10);
        add_packet_n(n, stream,
                     (gap_max > 0) ? rng.range(0, gap_max) : 0,
                     (inter_gap_max > 0) ? rng.range(0, inter_gap_max) : 0);
      end
      super.body();
    endtask
  endclass

endpackage
