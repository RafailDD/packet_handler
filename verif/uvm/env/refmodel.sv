// refmodel.sv — reference model written ONLY from docs/spec.md. Subscribes
// to accepted input words (ph_word), reassembles packets framed solely by
// i_last (SPEC-7.1), and produces:
//   - ph_exp: expected o_data for each completed packet per SPEC-4.2:
//     1 <= L <= 36 (n <= 9): o_data = P mod 2^296 = P, word wj at
//       o_data[32(n-1-j)+31 : 32(n-1-j)];
//     L = 37 (n = 10, legal packet: msgLength = 45): o_data = floor(P / 2^24)
//       = P[319:24], all 37 payload bytes packed MSB-first with the first
//       byte at o_data[295:288] and the last at o_data[7:0]; the final
//       word's 3 padding bytes do not appear (SPEC-4.2/4.3).
//     Packets with an out-of-range or inconsistent msgLength are illegal
//     input (SPEC-3.3/7.1) for which SPEC-4.2 defines no placement; the
//     model keeps the historical P mod 2^296 expectation for them.
//   - ph_pulse: expected o_packetLost / o_msgLengthError pulses, one cycle
//     after the cycle in which the triggering word was accepted
//     (SPEC-5.4, SPEC-7.1).
package ph_refmodel_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import ph_items_pkg::*;
  import ph_vif_pkg::*;

  class refmodel extends uvm_subscriber#(ph_word);
    virtual packet_if vif;
    uvm_analysis_port#(ph_exp)   ap_exp;
    uvm_analysis_port#(ph_pulse) ap_xpulse;

    // packet assembly state
    int unsigned  word_idx;      // 0 = first header word, 1 = seq word, >=2 payload
    int unsigned  msgLength;
    int unsigned  streamId;
    bit [31:0]    seq;
    bit [31:0]    payload_words[$];

    // per-stream sequence history (SPEC-5.2, SPEC-5.5)
    bit           seen[32];
    bit [31:0]    last_seq[32];

    `uvm_component_utils(refmodel)

    function new(string name, uvm_component parent);
      super.new(name, parent);
      ap_exp    = new("ap_exp", this);
      ap_xpulse = new("ap_xpulse", this);
      clear_state();
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      vif = ph_vif_pkg::vif;
      if (vif == null)
        `uvm_fatal("REF", "no vif in config_db")
    endfunction

    function void clear_state();
      word_idx = 0;
      payload_words.delete();
      for (int i = 0; i < 32; i++) begin
        seen[i] = 1'b0;
        last_seq[i] = 32'h0;
      end
    endfunction

    task run_phase(uvm_phase phase);
      // SPEC-1.2/SPEC-7.5: reset (asynchronous in assertion and deassertion)
      // discards all buffered words and clears per-stream history.
      fork
        forever begin
          @(vif.i_rst_n);
          if (vif.i_rst_n === 1'b0) clear_state();
        end
      join_none
      super.run_phase(phase);
    endtask

    function void write(ph_word w);
      if (w.pkt_index == 0) begin
        // header word 0: msgLength LE at [31:16] (LSB at [31:24]),
        // streamId LE at [15:0] (LSB at [15:8]) — SPEC-3.2
        msgLength = {w.data[23:16], w.data[31:24]};
        streamId  = {w.data[7:0], w.data[15:8]};
        word_idx  = 1;
        payload_words.delete();
      end else if (w.pkt_index == 1) begin
        // header word 1: seqNumber LE, byte 0 (LSB) at [31:24] — SPEC-3.2
        seq = {w.data[7:0], w.data[15:8], w.data[23:16], w.data[31:24]};
        // SPEC-5.2: first packet per stream after reset never pulses;
        // every later packet pulses iff seq != (prev + 1) mod 2^32.
        if (streamId >= 1 && streamId <= 32 && seen[streamId-1]) begin
          bit [31:0] expected;
          expected = last_seq[streamId-1] + 32'd1;   // modulo 2^32 (SPEC-5.3)
          if (seq !== expected) begin
            ph_pulse p = ph_pulse::type_id::create("xp");
            p.kind = 0;                            // o_packetLost
            p.cycle = w.cycle + 1;                 // SPEC-5.4
            ap_xpulse.write(p);
          end
        end
        if (streamId >= 1 && streamId <= 32) begin
          seen[streamId-1] = 1'b1;
          last_seq[streamId-1] = seq;
        end
        word_idx = 2;
      end else begin
        payload_words.push_back(w.data);
        if (w.last_) begin
          // packet complete: final word accepted in cycle w.cycle
          int unsigned n = payload_words.size();
          ph_exp e = ph_exp::type_id::create("e");
          bit [319:0] P;
          bit [319:0] wj;
          P = '0;
          for (int unsigned j = 0; j < n; j++) begin
            wj = payload_words[j];
            P = P | (wj << (32*(n-1-j)));           // wj at bits 32(n-1-j)+31:32(n-1-j)
          end
          e.data = (msgLength == 45 && n == 10) ? P[319:24]   // L=37: floor(P/2^24) (SPEC-4.2)
                                                : P[295:0];   // 1<=L<=36: P mod 2^296 (SPEC-4.2)
          e.n_words = n;
          e.last_accept_cycle = w.cycle;
          e.streamId = streamId;
          e.seq = seq;
          e.msgLength = msgLength;
          ap_exp.write(e);
          // SPEC-7.1: msgLength validated at packet completion:
          // 9 <= msgLength <= 45 and n == ceil((msgLength-8)/4).
          if (!((msgLength >= 9 && msgLength <= 45) &&
                (n == ((msgLength - 8) + 3) / 4))) begin
            ph_pulse p = ph_pulse::type_id::create("xp");
            p.kind = 1;                              // o_msgLengthError
            p.cycle = w.cycle + 1;                   // SPEC-7.1 timing
            ap_xpulse.write(p);
          end
          word_idx = 0;
        end
      end
    endfunction
  endclass

endpackage
