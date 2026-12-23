package ph_system_seqs_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import ph_flowctl_item_pkg::*;
  import ph_flowctl_seqs_pkg::*;
  import ph_flowctl_driver_pkg::*;
  import ph_rx_agent_pkg::*;

  class system_random_seq_base extends fc_script_seq;
    int unsigned generated_packets;
    int unsigned mid_gap_max;
    int unsigned last_gap_max;
    bit allow_len_errors;
    bit exact_n;

    function new(string name = "system_random_seq_base");
      super.new(name);
      generated_packets = 0;
      mid_gap_max = 5;
      last_gap_max = 7;
      allow_len_errors = 1'b0;
      exact_n = 1'b0;
    endfunction

    function automatic bit [31:0] choose_seq(input int unsigned stream);
      bit [31:0] s;
      if (!seen[stream-1]) begin
        s = rng.next();
      end else begin
        case (rng.range(0, 15))
          0, 1, 2, 3, 4, 5, 6, 7, 8, 9: s = last_seq[stream-1] + 32'd1;
          10, 11: s = last_seq[stream-1] + rng.range(2, 5);
          12: s = last_seq[stream-1];
          13: s = last_seq[stream-1] - rng.range(1, 3);
          default: s = last_seq[stream-1] + 32'd1;
        endcase
      end
      seen[stream-1] = 1'b1;
      last_seq[stream-1] = s;
      return s;
    endfunction

    task automatic add_random_packet(input int unsigned max_n,
                                     output int unsigned n);
      int unsigned L;
      int unsigned stream;
      int unsigned ml;
      n = exact_n ? max_n : rng.range(1, max_n);
      if (n == 10)
        L = 37;
      else
        L = rng.range(4*(n-1) + 1, 4*n);
      stream = rng.range(1, 32);
      ml = L + 8;
      if (allow_len_errors && rng.chance(2)) begin
        if (rng.chance(50))
          ml = rng.range(0, 8);
        else
          ml = rng.range(46, 60);
      end else if (allow_len_errors && rng.chance(3)) begin
        ml = rng.range(9, 45);
      end
      add_packet(ml, stream, choose_seq(stream), L,
                 (mid_gap_max > 0) ? rng.range(0, mid_gap_max) : 0,
                 (last_gap_max > 0) ? rng.range(0, last_gap_max) : 0);
      generated_packets++;
    endtask

    task automatic add_random_ready(input int unsigned changes);
      int unsigned total;
      int unsigned cursor;
      int unsigned step;
      total = words.size();
      if (total == 0 || changes == 0)
        return;
      cursor = 0;
      add_ready(FC_RT_NOW, 0, rng.range(0, 3));
      for (int unsigned j = 0; j < changes; j++) begin
        step = (total / changes) + 1;
        cursor += rng.range(1, step);
        if (cursor >= total)
          cursor = total - 1;
        add_ready(FC_RT_ACCEPTS, cursor, rng.range(0, 3));
        add_ready(FC_RT_WAIT, rng.range(1, 12), 0);
      end
      add_ready(FC_RT_CYCLES, 0, READY_HOLD1);
    endtask
  endclass

  class system_ordering_seq extends system_random_seq_base;
    int unsigned num_packets;

    `uvm_object_utils_begin(system_ordering_seq)
      `uvm_field_int(num_packets, UVM_ALL_ON)
    `uvm_object_utils_end

    function new(string name = "system_ordering_seq");
      super.new(name);
      num_packets = 48;
      mid_gap_max = 3;
      last_gap_max = 4;
    endfunction

    task body();
      int unsigned base;
      int unsigned n;
      reset_script();
      generated_packets = 0;
      allow_len_errors = 1'b0;
      for (int unsigned i = 0; i < num_packets; i++) begin
        base = words.size();
        add_random_packet(10, n);
        // unique tag in the FIRST payload word: per SPEC-4.2 it appears
        // bit-identical on o_data for every legal length (at
        // o_data[32(n-1) +: 32] for n<=9 and at o_data[295:264] for L=37),
        // unlike the last word whose padding bytes do not appear for L=37
        words[base+2] = 32'h5A00_0000 ^ (i + 1);
      end
      add_ready(FC_RT_NOW, 0, READY_HOLD0);
      add_ready(FC_RT_OVALID, 0, READY_HOLD0);
      add_ready(FC_RT_WAIT, rng.range(8, 20), 0);
      add_ready(FC_RT_CYCLES, 0, READY_HOLD1);
      add_ready(FC_RT_ACCEPTS, rng.range(3, words.size()-3), READY_HOLD0);
      add_ready(FC_RT_WAIT, rng.range(8, 20), 0);
      add_ready(FC_RT_CYCLES, 0, READY_RANDOM);
      add_ready(FC_RT_WAIT, rng.range(8, 20), 0);
      add_ready(FC_RT_CYCLES, 0, READY_HOLD1);
      super.body();
    endtask
  endclass

  class system_stress_seq extends system_random_seq_base;
    int unsigned num_packets;

    `uvm_object_utils_begin(system_stress_seq)
      `uvm_field_int(num_packets, UVM_ALL_ON)
    `uvm_object_utils_end

    function new(string name = "system_stress_seq");
      super.new(name);
      num_packets = 80;
      allow_len_errors = 1'b1;
    endfunction

    task body();
      int unsigned n;
      reset_script();
      generated_packets = 0;
      allow_len_errors = 1'b1;
      for (int unsigned i = 0; i < num_packets; i++)
        add_random_packet(10, n);
      add_random_ready(8);
      super.body();
    endtask
  endclass

  class system_fill_seq extends system_random_seq_base;
    `uvm_object_utils(system_fill_seq)

    function new(string name = "system_fill_seq");
      super.new(name);
      mid_gap_max = 0;
      last_gap_max = 1;
      allow_len_errors = 1'b0;
    endfunction

    task body();
      int unsigned remaining;
      int unsigned max_n;
      int unsigned n;
      int unsigned extra;
      int unsigned iterations;
      reset_script();
      generated_packets = 0;
      allow_len_errors = 1'b0;
      // First packet: exactly 9 payload words (11 words total, legal
      // msgLength 41..44). With i_ready held 0 it is the packet presented
      // at the output while the buffer fills, so per SPEC-2.2 (decision A)
      // the full point is 256 words waiting behind it = 267 unconsumed
      // words in total.
      exact_n = 1'b1;
      add_random_packet(9, n);
      if (n != 9)
        `uvm_error("STRESS", $sformatf("fill first packet n=%0d, expected 9", n))
      exact_n = 1'b0;
      remaining = 256;
      iterations = 0;
      while (remaining > 0 && iterations < 256) begin
        iterations++;
        if (remaining < 3) begin
          `uvm_error("STRESS", $sformatf("invalid fill remainder %0d", remaining))
          remaining = 0;
        end else begin
          if (remaining <= 12)
            max_n = remaining - 2;
          else if (remaining == 13 || remaining == 14)
            max_n = 1;
          else
            max_n = 10;
          exact_n = (remaining <= 12);
          add_random_packet(max_n, n);
          if (n + 2 > remaining) begin
            `uvm_error("STRESS", $sformatf("fill packet n=%0d exceeds remainder %0d", n, remaining))
            remaining = 0;
          end else begin
            remaining -= n + 2;
          end
        end
      end
      if (remaining != 0)
        `uvm_error("STRESS", $sformatf("fill generation did not converge, remainder=%0d n=%0d max_n=%0d",
                   remaining, n, max_n))
      exact_n = 1'b0;
      extra = rng.range(1, 3);
      for (int unsigned i = 0; i < extra; i++)
        add_random_packet(9, n);
      add_ready(FC_RT_NOW, 0, READY_HOLD0);
      add_ready(FC_RT_ACCEPTS, 267, READY_HOLD0);
      add_ready(FC_RT_WAIT, 1, 0);
      add_ready(FC_RT_CYCLES, 0, READY_HOLD1);
      add_ready(FC_RT_WAIT, rng.range(5, 15), 0);
      add_ready(FC_RT_CYCLES, 0, READY_HOLD1);
      super.body();
    endtask
  endclass

endpackage
