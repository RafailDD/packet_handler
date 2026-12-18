// ph_seqs.sv — sequences: base (directed sanity), smoke (directed corner
// cases), random (seeded random traffic per vplan VP-21).
package ph_seqs_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import ph_items_pkg::*;
  import ph_rand_pkg::*;
  import ph_tx_agent_pkg::*;

  // helper: build a ph_pkt with random payload bytes
  function ph_pkt make_pkt(int unsigned msgLength, int unsigned streamId,
                          bit [31:0] seq, int unsigned payload_len,
                          bit force_len_error,
                          int unsigned gap_prob, int unsigned gap_max,
                          ph_rand rng);
    ph_pkt p = ph_pkt::type_id::create("pkt");
    p.msgLength = msgLength;
    p.streamId  = streamId;
    p.seq       = seq;
    p.payload_len = payload_len;
    p.force_len_error = force_len_error;
    p.gap_prob  = gap_prob;
    p.gap_max   = gap_max;
    for (int i = 0; i < 37; i++)
      p.payload[i] = rng.next()[7:0];
    return p;
  endfunction

  // ---------------------------------------------------------------
  // base_seq: a few simple in-order packets, no gaps, ready held high.
  // ---------------------------------------------------------------
  class base_seq extends uvm_sequence#(ph_pkt);
    `uvm_object_utils(base_seq)
    function new(string name = "base_seq"); super.new(name); endfunction
    task body();
      ph_rand rng = new(32'hBABE_0001);
      int unsigned lens[5] = '{4, 8, 12, 16, 20};
      for (int i = 0; i < 5; i++) begin
        ph_pkt p = make_pkt(lens[i] + 8, 1 + (i % 3), 1 + i, lens[i],
                            1'b0, 0, 1, rng);
        start_item(p);
        finish_item(p);
      end
    endtask
  endclass

  // ---------------------------------------------------------------
  // smoke_seq: directed corner cases — seq gap, duplicate, wrap-around,
  // max payload length, msgLength count mismatch — with i_valid gaps.
  // ---------------------------------------------------------------
  class smoke_seq extends uvm_sequence#(ph_pkt);
    `uvm_object_utils(smoke_seq)
    function new(string name = "smoke_seq"); super.new(name); endfunction
    task body();
      ph_rand rng = new(32'h5EED_0001);
      ph_pkt p;
      // stream 1: in-order packets of different lengths
      p = make_pkt(12, 1, 32'd1, 4,  1'b0, 20, 3, rng); start_item(p); finish_item(p);
      p = make_pkt(9,  1, 32'd2, 1,  1'b0, 30, 5, rng); start_item(p); finish_item(p); // L=1, padding
      // seq gap 2 -> 5: o_packetLost pulse (SPEC-5.2); L=37 max payload (SPEC-4.2)
      p = make_pkt(45, 1, 32'd5, 37, 1'b0, 0, 1, rng);  start_item(p); finish_item(p);
      // duplicate seq 5: pulse again
      p = make_pkt(16, 1, 32'd5, 8,  1'b0, 10, 2, rng); start_item(p); finish_item(p);
      // stream 2 first packet: never pulses (SPEC-5.2)
      p = make_pkt(17, 2, 32'd100, 9, 1'b0, 0, 1, rng); start_item(p); finish_item(p);
      // stream 2: msgLength inconsistent with received word count -> o_msgLengthError (SPEC-7.1)
      p = make_pkt(13, 2, 32'd101, 9, 1'b1, 0, 1, rng); start_item(p); finish_item(p);
      // wrap-around: 0xFFFFFFFF -> 0 is continuous, no pulse (SPEC-5.3)
      p = make_pkt(20, 3, 32'hFFFFFFFF, 12, 1'b0, 0, 1, rng); start_item(p); finish_item(p);
      p = make_pkt(24, 3, 32'd0, 16, 1'b0, 25, 4, rng); start_item(p); finish_item(p);
    endtask
  endclass

  // ---------------------------------------------------------------
  // random_seq: seeded random traffic — random payload lengths 1..37,
  // all streams 1..32, random seq deltas (mostly +1, sometimes gap /
  // duplicate / backward), random i_valid gaps, occasional msgLength error.
  // ---------------------------------------------------------------
  class random_seq extends uvm_sequence#(ph_pkt);
    int unsigned num_packets;
    int unsigned seed;
    `uvm_object_utils_begin(random_seq)
      `uvm_field_int(num_packets, UVM_ALL_ON)
      `uvm_field_int(seed, UVM_ALL_ON)
    `uvm_object_utils_end
    function new(string name = "random_seq"); super.new(name); endfunction

    task body();
      ph_rand rng;
      bit [31:0] last_seq[32];
      bit        seen[32];
      int unsigned p;
      if (num_packets == 0) num_packets = 300;
      rng = new(seed);
      for (int i = 0; i < 32; i++) begin seen[i] = 1'b0; last_seq[i] = 32'h0; end
      for (int i = 0; i < num_packets; i++) begin
        int unsigned stream = rng.range(1, 32);
        int unsigned L      = rng.range(1, 37);
        bit [31:0]   seq;
        bit          ferr   = rng.chance(5);          // 5% msgLength errors
        int unsigned ml;
        if (!seen[stream-1])
          seq = rng.next();                          // first packet: any seq, never pulses
        else begin
          case (rng.range(0, 19))
            0,1,2,3,4,5,6,7,8,9,10,11,12,13: seq = last_seq[stream-1] + 32'd1; // in order
            14,15,16:                        seq = last_seq[stream-1] + rng.range(2, 5); // gap
            17:                              seq = last_seq[stream-1];             // duplicate
            default:                         seq = last_seq[stream-1] - rng.range(1, 3); // backward
          endcase
        end
        seen[stream-1] = 1'b1;
        last_seq[stream-1] = seq;
        if (ferr)
          ml = (rng.chance(50)) ? rng.range(0, 8) : rng.range(46, 1000); // out of range
        else
          ml = L + 8;
        // occasionally force a count mismatch: legal range but wrong n
        if (!ferr && rng.chance(3))
          ml = L + 8 + 4 * rng.range(1, 3);
        p = rng.range(0, 40);                        // gap probability per packet
        begin
          ph_pkt it = make_pkt(ml, stream, seq, L, ferr, p, rng.range(1, 8), rng);
          start_item(it);
          finish_item(it);
        end
      end
    endtask
  endclass

endpackage
