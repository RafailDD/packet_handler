// ph_items_pkg.sv — transaction items exchanged between agents, reference
// model, scoreboard and coverage collector. All field semantics come from
// docs/spec.md only.
package ph_items_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  // ---------------------------------------------------------------
  // ph_pkt: one packet to transmit, produced by a sequence, consumed by
  // the transmitter driver. Header/payload encoding per SPEC-3.
  // ---------------------------------------------------------------
  class ph_pkt extends uvm_sequence_item;
    int unsigned  msgLength;      // total packet size in bytes (SPEC-3.3: legal 9..45)
    int unsigned  streamId;       // SPEC-3.3: legal 1..32
    bit [31:0]    seq;            // SPEC-3.3: sequence number
    bit [7:0]     payload[37];    // payload bytes, L = payload_len
    int unsigned  payload_len;    // L = number of payload bytes actually sent (1..37)
    bit           force_len_error; // if set, msgLength is made inconsistent on purpose (SPEC-7.1)
    bit           use_fixed_pad;   // if set, final-word padding bytes use fixed_pad (directed tests)
    bit [7:0]     fixed_pad;       // recognisable padding value (SPEC-3.4/4.3: low bytes of final word)
    int unsigned  gap_prob;       // % chance of an i_valid gap after each word (SPEC-2.3)
    int unsigned  gap_max;        // max gap length in cycles when a gap is taken

    `uvm_object_utils_begin(ph_pkt)
      `uvm_field_int(msgLength, UVM_ALL_ON)
      `uvm_field_int(streamId, UVM_ALL_ON)
      `uvm_field_int(seq, UVM_ALL_ON)
      `uvm_field_int(payload_len, UVM_ALL_ON)
      `uvm_field_int(force_len_error, UVM_ALL_ON)
      `uvm_field_int(use_fixed_pad, UVM_ALL_ON)
      `uvm_field_int(fixed_pad, UVM_ALL_ON)
      `uvm_field_int(gap_prob, UVM_ALL_ON)
      `uvm_field_int(gap_max, UVM_ALL_ON)
    `uvm_object_utils_end

    function new(string name = "ph_pkt");
      super.new(name);
      use_fixed_pad = 1'b0;
      fixed_pad = 8'h0;
    endfunction

    function void do_copy(uvm_object rhs);
      ph_pkt other;
      super.do_copy(rhs);
      if (!$cast(other, rhs)) return;
      msgLength = other.msgLength;
      streamId = other.streamId;
      seq = other.seq;
      payload = other.payload;
      payload_len = other.payload_len;
      force_len_error = other.force_len_error;
      use_fixed_pad = other.use_fixed_pad;
      fixed_pad = other.fixed_pad;
      gap_prob = other.gap_prob;
      gap_max = other.gap_max;
    endfunction
  endclass

  // ---------------------------------------------------------------
  // ph_word: one ACCEPTED input word (i_valid & o_ready at a rising edge,
  // SPEC-2.1), published by the transmitter input monitor.
  // ---------------------------------------------------------------
  class ph_word extends uvm_sequence_item;
    bit [31:0]   data;
    bit          last_;
    int unsigned cycle;      // cycle in which the word was accepted
    int unsigned pkt_index; // index of the word inside its packet (0 = first header word)

    `uvm_object_utils_begin(ph_word)
      `uvm_field_int(data, UVM_ALL_ON)
      `uvm_field_int(last_, UVM_ALL_ON)
      `uvm_field_int(cycle, UVM_ALL_ON)
      `uvm_field_int(pkt_index, UVM_ALL_ON)
    `uvm_object_utils_end
    function new(string name = "ph_word"); super.new(name); endfunction
  endclass

  // ---------------------------------------------------------------
  // ph_out: output-side observation, published by the receiver output
  // monitor every cycle. consumed = (o_valid & i_ready) at the edge
  // (SPEC-4.4).
  // ---------------------------------------------------------------
  class ph_out extends uvm_sequence_item;
    bit          valid;
    bit          consumed;
    bit [295:0]  data;
    int unsigned cycle;

    `uvm_object_utils_begin(ph_out)
      `uvm_field_int(valid, UVM_ALL_ON)
      `uvm_field_int(consumed, UVM_ALL_ON)
      `uvm_field_int(data, UVM_ALL_ON)
      `uvm_field_int(cycle, UVM_ALL_ON)
    `uvm_object_utils_end
    function new(string name = "ph_out"); super.new(name); endfunction
  endclass

  // ---------------------------------------------------------------
  // ph_pulse: observed or expected one-cycle pulse on o_packetLost /
  // o_msgLengthError (SPEC-5.1, SPEC-7.1). kind: 0 = o_packetLost,
  // 1 = o_msgLengthError.
  // ---------------------------------------------------------------
  class ph_pulse extends uvm_sequence_item;
    int unsigned kind;       // 0 = packetLost, 1 = msgLengthError
    int unsigned cycle;

    `uvm_object_utils_begin(ph_pulse)
      `uvm_field_int(kind, UVM_ALL_ON)
      `uvm_field_int(cycle, UVM_ALL_ON)
    `uvm_object_utils_end
    function new(string name = "ph_pulse"); super.new(name); endfunction
  endclass

  // ---------------------------------------------------------------
  // ph_exp: expected output packet, produced by the reference model when
  // a packet's final word is accepted (SPEC-4.2, SPEC-4.5).
  // ---------------------------------------------------------------
  class ph_exp extends uvm_sequence_item;
    bit [295:0]  data;             // expected o_data per SPEC-4.2 (P mod 2^296 for n<=9;
                                   // floor(P/2^24) for a legal L=37 packet)
    int unsigned n_words;          // n = ceil(L/4) payload words
    int unsigned last_accept_cycle;// cycle N in which the final word was accepted (SPEC-6.2)
    int unsigned streamId;
    bit [31:0]   seq;
    int unsigned msgLength;

    `uvm_object_utils_begin(ph_exp)
      `uvm_field_int(data, UVM_ALL_ON)
      `uvm_field_int(n_words, UVM_ALL_ON)
      `uvm_field_int(last_accept_cycle, UVM_ALL_ON)
      `uvm_field_int(streamId, UVM_ALL_ON)
      `uvm_field_int(seq, UVM_ALL_ON)
      `uvm_field_int(msgLength, UVM_ALL_ON)
    `uvm_object_utils_end
    function new(string name = "ph_exp"); super.new(name); endfunction
  endclass

  // ---------------------------------------------------------------
  // ph_cov_event: auxiliary event from the scoreboard to the coverage
  // collector (output-packet match with measured latency).
  // ---------------------------------------------------------------
  class ph_cov_event extends uvm_sequence_item;
    int unsigned latency;   // cycles from final-word acceptance to o_valid
    int unsigned n_words;   // total words freed by the consumption: 2 header
                            // + n payload (SPEC-2.2 unconsumed-word model)
    `uvm_object_utils_begin(ph_cov_event)
      `uvm_field_int(latency, UVM_ALL_ON)
      `uvm_field_int(n_words, UVM_ALL_ON)
    `uvm_object_utils_end
    function new(string name = "ph_cov_event"); super.new(name); endfunction
  endclass

endpackage
