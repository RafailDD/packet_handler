package ph_format_seqs_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import ph_items_pkg::*;
  import ph_rand_pkg::*;

  function automatic ph_pkt fmt_make_pkt(
    input int unsigned msgLength,
    input int unsigned streamId,
    input bit [31:0] seq,
    input int unsigned payload_len,
    input int unsigned pattern,
    input int unsigned gap_prob,
    input int unsigned gap_max
  );
    ph_pkt p;
    p = ph_pkt::type_id::create("fmt_pkt");
    p.msgLength = msgLength;
    p.streamId = streamId;
    p.seq = seq;
    p.payload_len = payload_len;
    p.force_len_error = 1'b0;
    p.gap_prob = gap_prob;
    p.gap_max = gap_max;
    for (int unsigned i = 0; i < 37; i++)
      p.payload[i] = pattern * 29 + i * 17 + (i / 4) * 3;
    return p;
  endfunction

  class fmt_seq_base extends uvm_sequence#(ph_pkt);
    function new(string name = "fmt_seq_base");
      super.new(name);
    endfunction

    task automatic send_pkt(
      input int unsigned msgLength,
      input int unsigned streamId,
      input bit [31:0] seq,
      input int unsigned payload_len,
      input int unsigned pattern,
      input int unsigned gap_prob,
      input int unsigned gap_max
    );
      ph_pkt p;
      p = fmt_make_pkt(msgLength, streamId, seq, payload_len, pattern, gap_prob, gap_max);
      start_item(p);
      finish_item(p);
    endtask
  endclass

  class fmt_lengths_seq extends fmt_seq_base;
    `uvm_object_utils(fmt_lengths_seq)
    function new(string name = "fmt_lengths_seq");
      super.new(name);
    endfunction

    task body();
      for (int unsigned L = 1; L <= 37; L++)
        send_pkt(L + 8, 1, L, L, L, (L % 7 == 0) ? 20 : 0, 3);
    endtask
  endclass

  class fmt_streams_seq extends fmt_seq_base;
    `uvm_object_utils(fmt_streams_seq)
    function new(string name = "fmt_streams_seq");
      super.new(name);
    endfunction

    task body();
      bit [31:0] last[32];
      int unsigned L;
      for (int unsigned s = 1; s <= 32; s++) begin
        L = 1 + (s % 4);
        last[s-1] = 32'h00001000 + s;
        send_pkt(L + 8, s, last[s-1], L, s, 0, 1);
      end
      for (int s = 32; s >= 1; s--) begin
        L = 1 + (s % 4);
        last[s-1] = last[s-1] + 32'd1;
        send_pkt(L + 8, s, last[s-1], L, 40 + s, 0, 1);
      end
      for (int unsigned s = 1; s <= 32; s++) begin
        L = 1 + (s % 4);
        last[s-1] = last[s-1] + 32'd2;
        send_pkt(L + 8, s, last[s-1], L, 80 + s, 0, 1);
      end
      for (int s = 32; s >= 1; s--) begin
        L = 1 + (s % 4);
        send_pkt(L + 8, s, last[s-1], L, 120 + s, 0, 1);
      end
    endtask
  endclass

  class fmt_first_packets_seq extends fmt_seq_base;
    `uvm_object_utils(fmt_first_packets_seq)
    function new(string name = "fmt_first_packets_seq");
      super.new(name);
    endfunction

    task body();
      int unsigned L;
      for (int unsigned s = 1; s <= 32; s++) begin
        L = 1 + (s % 4);
        send_pkt(L + 8, s, 32'hA0000000 + s, L, 160 + s, 0, 1);
      end
    endtask
  endclass

  class fmt_packetlost_seq extends fmt_seq_base;
    `uvm_object_utils(fmt_packetlost_seq)
    function new(string name = "fmt_packetlost_seq");
      super.new(name);
    endfunction

    task automatic send4(input int unsigned streamId, input bit [31:0] seq,
                         input int unsigned pattern);
      send_pkt(12, streamId, seq, 4, pattern, 0, 1);
    endtask

    task body();
      send4(1, 32'd1, 1);
      send4(1, 32'd2, 2);
      send4(1, 32'd4, 3);
      send4(1, 32'd4, 4);
      send4(1, 32'd3, 5);
      send4(1, 32'd4, 6);
      send4(2, 32'd0, 7);
      send4(2, 32'd1, 8);
      send4(3, 32'hFFFFFFFE, 9);
      send4(3, 32'hFFFFFFFF, 10);
      send4(3, 32'd0, 11);
      send4(3, 32'd1, 12);
      send4(4, 32'hFFFFFFFF, 13);
      send4(4, 32'd2, 14);
      send4(4, 32'd3, 15);
      send4(5, 32'hFFFFFFFF, 16);
      send4(5, 32'hFFFFFFFF, 17);
      send4(5, 32'd0, 18);
      send4(6, 32'd10, 19);
      send4(7, 32'd100, 20);
      send4(6, 32'd12, 21);
      send4(7, 32'd101, 22);
      send4(6, 32'd12, 23);
      send4(7, 32'd103, 24);
      send4(6, 32'd11, 25);
      send4(7, 32'd104, 26);
      send4(6, 32'd12, 27);
    endtask
  endclass

  // ---------------------------------------------------------------
  // fmt_len37_seq — directed L=37 packet (VP-08, SPEC-4.2/4.3 decision C):
  // every payload byte is different (byte k = k+1, so 0x01..0x25) and the
  // 3 padding bytes of the final word carry the recognisable value 0xA5.
  // Per SPEC-4.2 all 37 payload bytes must appear on o_data packed
  // MSB-first (byte k at o_data[295-8k -: 8]) and the padding must NOT
  // appear.
  // ---------------------------------------------------------------
  localparam bit [7:0] FMT_LEN37_PAD = 8'hA5;

  function automatic bit [7:0] fmt_len37_payload(input int unsigned k);
    return 8'(k + 1);   // 0x01..0x25: all distinct, none equals the pad
  endfunction

  class fmt_len37_seq extends uvm_sequence#(ph_pkt);
    `uvm_object_utils(fmt_len37_seq)
    function new(string name = "fmt_len37_seq");
      super.new(name);
    endfunction
    task body();
      ph_pkt p;
      p = ph_pkt::type_id::create("len37_pkt");
      p.msgLength = 45;             // L = 37 (SPEC-3.3 max)
      p.streamId = 1;
      p.seq = 32'd1;
      p.payload_len = 37;
      p.force_len_error = 1'b0;
      p.use_fixed_pad = 1'b1;
      p.fixed_pad = FMT_LEN37_PAD;
      p.gap_prob = 0;
      p.gap_max = 1;
      for (int unsigned k = 0; k < 37; k++)
        p.payload[k] = fmt_len37_payload(k);
      start_item(p);
      finish_item(p);
    endtask
  endclass

  class fmt_random_seq extends fmt_seq_base;
    int unsigned num_packets;
    int unsigned seed;

    `uvm_object_utils_begin(fmt_random_seq)
      `uvm_field_int(num_packets, UVM_ALL_ON)
      `uvm_field_int(seed, UVM_ALL_ON)
    `uvm_object_utils_end

    function new(string name = "fmt_random_seq");
      super.new(name);
    endfunction

    task body();
      ph_rand rng;
      bit [31:0] last[32];
      bit seen[32];
      bit [31:0] seq;
      int unsigned stream;
      int unsigned L;
      if (num_packets == 0)
        num_packets = 200;
      rng = new(seed);
      for (int unsigned s = 0; s < 32; s++) begin
        seen[s] = 1'b0;
        last[s] = 32'd0;
      end
      for (int unsigned i = 0; i < num_packets; i++) begin
        stream = rng.range(1, 32);
        L = rng.range(1, 37);
        if (!seen[stream-1]) begin
          seq = rng.next();
        end else begin
          case (rng.range(0, 15))
            0, 1, 2, 3, 4, 5, 6, 7, 8, 9: seq = last[stream-1] + 32'd1;
            10, 11: seq = last[stream-1] + rng.range(2, 5);
            12: seq = last[stream-1];
            13: seq = last[stream-1] - rng.range(1, 3);
            default: seq = last[stream-1] + 32'd1;
          endcase
        end
        seen[stream-1] = 1'b1;
        last[stream-1] = seq;
        send_pkt(L + 8, stream, seq, L, rng.next(), rng.range(0, 25), 5);
      end
    endtask
  endclass

endpackage
