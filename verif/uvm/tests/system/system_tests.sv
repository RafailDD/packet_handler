package ph_system_tests_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import ph_vif_pkg::*;
  import ph_rx_agent_pkg::*;
  import ph_flowctl_item_pkg::*;
  import ph_flowctl_seqs_pkg::*;
  import ph_flowctl_tests_pkg::*;
  import ph_system_seqs_pkg::*;
  import ph_system_mon_pkg::*;

  class system_base_test extends flowctl_base_test;
    system_mon sys_mon;
    bit stress_coverage_sel;

    `uvm_component_utils(system_base_test)

    function new(string name = "system_base_test", uvm_component parent);
      super.new(name, parent);
      stress_coverage_sel = 1'b0;
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      sys_mon = system_mon::type_id::create("sys_mon", this);
      sys_mon.stress_coverage = stress_coverage_sel;
    endfunction

    task automatic system_drain();
      drain();
      if (sys_mon.pending_packets() != 0)
        `uvm_error("SYSTEM", $sformatf("%0d system-model packets remained after drain",
                   sys_mon.pending_packets()))
    endtask

    function void report_phase(uvm_phase phase);
      int unsigned errs;
      errs = uvm_root::get().get_report_server().get_severity_count(UVM_ERROR);
      if (errs == 0 && env.m_sb.errors == 0 && env.m_sb.drain_ok &&
          m_mon.errors == 0 && sys_mon.errors == 0)
        $display("TEST PASS");
      else
        $display("TEST FAIL (uvm errors=%0d, scoreboard errors=%0d, drain_ok=%0b, flowctl errors=%0d, system errors=%0d)",
                 errs, env.m_sb.errors, env.m_sb.drain_ok, m_mon.errors, sys_mon.errors);
    endfunction
  endclass

  class test_ordering_random extends system_base_test;
    int unsigned num_packets;

    `uvm_component_utils(test_ordering_random)

    function new(string name = "test_ordering_random", uvm_component parent);
      super.new(name, parent);
      num_packets = 48;
      ready_pattern_sel = READY_HOLD1;
    endfunction

    task run_phase(uvm_phase phase);
      system_ordering_seq seq;
      phase.raise_objection(this);
      seq = system_ordering_seq::type_id::create("seq");
      seq.seed = seed;
      seq.num_packets = num_packets;
      seq.start(m_seqr);
      system_drain();
      if (sys_mon.accept_packet_count != num_packets)
        `uvm_error("ORDERING", $sformatf("accepted %0d packets, expected %0d",
                   sys_mon.accept_packet_count, num_packets))
      if (sys_mon.consume_count != num_packets || m_mon.consume_count != num_packets)
        `uvm_error("ORDERING", $sformatf("consumed system=%0d flowctl=%0d packets, expected %0d",
                   sys_mon.consume_count, m_mon.consume_count, num_packets))
      if (sys_mon.consume_data_log.size() == num_packets &&
          sys_mon.consume_l_log.size() == num_packets) begin
        for (int unsigned i = 0; i < num_packets; i++) begin
          int unsigned L;
          int unsigned n;
          int unsigned slot;
          L = sys_mon.consume_l_log[i];
          if (L >= 1 && L <= 37) begin
            n = (L + 3) / 4;
            // SPEC-4.2: the first payload word w0 appears bit-identical at
            // o_data[32(n-1) +: 32] for n<=9 and at o_data[295:264] for
            // L=37 (n=10)
            slot = (n >= 10) ? 264 : 32 * (n - 1);
            if (sys_mon.consume_data_log[i][slot +: 32] !== (32'h5A00_0000 ^ (i + 1)))
              `uvm_error("ORDERING", $sformatf("output %0d tag=%h expected=%h (L=%0d n=%0d slot=%0d)",
                         i, sys_mon.consume_data_log[i][slot +: 32], 32'h5A00_0000 ^ (i + 1), L, n, slot))
          end
        end
      end
      if (sys_mon.bin_ordering_cross[1] + sys_mon.bin_ordering_cross[3] == 0)
        `uvm_error("ORDERING", "no ordering case with an input stall was observed")
      if (sys_mon.bin_ordering_cross[2] + sys_mon.bin_ordering_cross[3] == 0)
        `uvm_error("ORDERING", "no ordering case with an output stall was observed")
      phase.drop_objection(this);
    endtask
  endclass

  class test_latency_min_n4 extends system_base_test;
    `uvm_component_utils(test_latency_min_n4)

    function new(string name = "test_latency_min_n4", uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD1;
    endfunction

    task run_phase(uvm_phase phase);
      fc_script_seq seq;
      phase.raise_objection(this);
      new_seq(seq);
      seq.add_packet_n(1, 1, 0, 0);
      seq.start(m_seqr);
      system_drain();
      if (sys_mon.consume_latency_log.size() != 1) begin
        `uvm_error("LATENCY", $sformatf("observed %0d outputs, expected one",
                   sys_mon.consume_latency_log.size()))
      end else begin
        if (sys_mon.first_valid_latency_log[0] != 4)
          `uvm_error("LATENCY", $sformatf("first-valid latency=%0d, expected exactly 4",
                     sys_mon.first_valid_latency_log[0]))
        if (sys_mon.consume_latency_log[0] != 4)
          `uvm_error("LATENCY", $sformatf("consume latency=%0d, expected exactly 4",
                     sys_mon.consume_latency_log[0]))
      end
      phase.drop_objection(this);
    endtask
  endclass

  class test_latency_full_rate extends system_base_test;
    `uvm_component_utils(test_latency_full_rate)

    function new(string name = "test_latency_full_rate", uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD1;
    endfunction

    task run_phase(uvm_phase phase);
      fc_script_seq seq;
      int unsigned pending_seen;
      phase.raise_objection(this);
      new_seq(seq);
      for (int unsigned i = 0; i < 12; i++)
        seq.add_packet_n(1, 1, 0, 0);
      seq.start(m_seqr);
      system_drain();
      if (sys_mon.consume_latency_log.size() != 12 ||
          sys_mon.first_valid_latency_log.size() != 12) begin
        `uvm_error("LATENCY", $sformatf("observed %0d consume and %0d first-valid latencies, expected twelve each",
                   sys_mon.consume_latency_log.size(), sys_mon.first_valid_latency_log.size()))
      end else begin
        pending_seen = 0;
        for (int unsigned i = 0; i < 12; i++) begin
          if (sys_mon.queued_log[i])
            pending_seen++;
          if (sys_mon.first_valid_latency_log[i] != 4)
            `uvm_error("LATENCY", $sformatf("full-rate packet %0d first-valid latency=%0d, expected exactly 4",
                       i, sys_mon.first_valid_latency_log[i]))
          if (sys_mon.consume_latency_log[i] != 4)
            `uvm_error("LATENCY", $sformatf("full-rate packet %0d consume latency=%0d, expected exactly 4",
                       i, sys_mon.consume_latency_log[i]))
        end
        if (pending_seen != 11)
          `uvm_error("LATENCY", $sformatf("only %0d full-rate packets were accepted while an earlier packet was pending, expected 11",
                     pending_seen))
      end
      phase.drop_objection(this);
    endtask
  endclass

  class test_latency_queued extends system_base_test;
    `uvm_component_utils(test_latency_queued)

    function new(string name = "test_latency_queued", uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD0;
    endfunction

    task run_phase(uvm_phase phase);
      fc_script_seq seq;
      int unsigned queued_seen;
      phase.raise_objection(this);
      new_seq(seq);
      seq.add_ready(FC_RT_NOW, 0, READY_HOLD0);
      for (int unsigned i = 0; i < 7; i++)
        seq.add_packet_n(1, 1, 0, 0);
      seq.add_ready(FC_RT_ACCEPTS, 21, READY_HOLD0);
      seq.add_ready(FC_RT_WAIT, 20, 0);
      seq.add_ready(FC_RT_CYCLES, 0, READY_HOLD1);
      seq.start(m_seqr);
      system_drain();
      if (sys_mon.consume_latency_log.size() != 7 ||
          sys_mon.first_valid_latency_log.size() != 7) begin
        `uvm_error("LATENCY", $sformatf("observed %0d consume and %0d first-valid queued-test latencies, expected seven each",
                   sys_mon.consume_latency_log.size(), sys_mon.first_valid_latency_log.size()))
      end else begin
        queued_seen = 0;
        for (int unsigned i = 0; i < 7; i++) begin
          if (sys_mon.backlog_log[i]) begin
            queued_seen++;
            if (sys_mon.first_valid_latency_log[i] <= 4)
              `uvm_error("LATENCY", $sformatf("backlogged packet %0d first-valid latency=%0d, expected >4",
                         i, sys_mon.first_valid_latency_log[i]))
            if (sys_mon.consume_latency_log[i] <= 4)
              `uvm_error("LATENCY", $sformatf("backlogged packet %0d consume latency=%0d, expected >4",
                         i, sys_mon.consume_latency_log[i]))
          end else if (!sys_mon.output_stall_flag_log[i] &&
                       sys_mon.consume_latency_log[i] != 4) begin
            `uvm_error("LATENCY", $sformatf("free-output packet %0d latency=%0d, expected exactly 4",
                       i, sys_mon.consume_latency_log[i]))
          end
        end
        if (queued_seen < 6)
          `uvm_error("LATENCY", $sformatf("only %0d packets queued behind the earlier-stall backlog, expected at least 6",
                     queued_seen))
      end
      if (sys_mon.bin_latency[1] < 6)
        `uvm_error("LATENCY", $sformatf("the >4 queued latency coverage bin was hit %0d times, expected at least 6",
                   sys_mon.bin_latency[1]))
      phase.drop_objection(this);
    endtask
  endclass

  class test_latency_stalled extends system_base_test;
    `uvm_component_utils(test_latency_stalled)

    function new(string name = "test_latency_stalled", uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD0;
    endfunction

    task run_phase(uvm_phase phase);
      fc_script_seq seq;
      phase.raise_objection(this);
      new_seq(seq);
      seq.add_packet_n(2, 1, 0, 0);
      seq.add_ready(FC_RT_NOW, 0, READY_HOLD0);
      seq.add_ready(FC_RT_ACCEPTS, 4, READY_HOLD0);
      seq.add_ready(FC_RT_WAIT, 60, 0);
      seq.add_ready(FC_RT_CYCLES, 0, READY_HOLD1);
      seq.start(m_seqr);
      system_drain();
      if (sys_mon.consume_latency_log.size() != 1) begin
        `uvm_error("LATENCY", $sformatf("observed %0d stalled-test outputs, expected one",
                   sys_mon.consume_latency_log.size()))
      end else begin
        if (sys_mon.consume_latency_log[0] <= 4)
          `uvm_error("LATENCY", $sformatf("stalled latency=%0d, expected >4",
                     sys_mon.consume_latency_log[0]))
        if (sys_mon.output_stall_log[0] < 20)
          `uvm_error("LATENCY", $sformatf("observed only %0d stalled output cycles",
                     sys_mon.output_stall_log[0]))
      end
      if (sys_mon.bin_latency[2] == 0)
        `uvm_error("LATENCY", "the >4 stalled latency coverage bin was not hit")
      phase.drop_objection(this);
    endtask
  endclass

  class test_no_timeout_input extends system_base_test;
    `uvm_component_utils(test_no_timeout_input)

    function new(string name = "test_no_timeout_input", uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD1;
    endfunction

    task automatic run_input_stall(input int unsigned duration,
                                   input int unsigned position,
                                   input int unsigned stream);
      fc_script_seq seq;
      int unsigned gaps[$];
      new_seq(seq);
      gaps.delete();
      for (int unsigned i = 0; i < 3; i++)
        gaps.push_back(0);
      gaps[position] = duration;
      seq.add_packet_gaps(2, stream, gaps);
      sys_mon.quiet_check = 1'b1;
      seq.start(m_seqr);
      sys_mon.quiet_check = 1'b0;
      system_drain();
    endtask

    task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      run_input_stall(10, 0, 1);
      run_input_stall(100, 2, 2);
      run_input_stall(1200, 2, 3);
      if (sys_mon.accept_packet_count != 3 || sys_mon.consume_count != 3)
        `uvm_error("NO_TIMEOUT", $sformatf("input stall test inputs=%0d outputs=%0d, expected three each",
                   sys_mon.accept_packet_count, sys_mon.consume_count))
      for (int unsigned i = 0; i < 3; i++)
        if (sys_mon.bin_stall_cross[i] == 0)
          `uvm_error("NO_TIMEOUT", $sformatf("input stall duration bin %0d was not hit", i))
      phase.drop_objection(this);
    endtask
  endclass

  class test_no_timeout_output extends system_base_test;
    `uvm_component_utils(test_no_timeout_output)

    function new(string name = "test_no_timeout_output", uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD0;
    endfunction

    task automatic run_output_stall(input int unsigned duration,
                                    input int unsigned stream);
      fc_script_seq seq;
      int unsigned before_count;
      new_seq(seq);
      seq.add_packet_n(1, stream, 0, 0);
      seq.add_ready(FC_RT_NOW, 0, READY_HOLD0);
      seq.add_ready(FC_RT_ACCEPTS, 3, READY_HOLD0);
      seq.add_ready(FC_RT_WAIT, duration + 8, 0);
      seq.add_ready(FC_RT_CYCLES, 0, READY_HOLD1);
      before_count = sys_mon.consume_count;
      seq.start(m_seqr);
      system_drain();
      if (sys_mon.consume_count != before_count + 1)
        `uvm_error("NO_TIMEOUT", $sformatf("output stall of %0d cycles produced %0d consumes, expected one",
                   duration, sys_mon.consume_count - before_count))
      if (sys_mon.output_stall_log.size() != 0 &&
          sys_mon.output_stall_log[sys_mon.output_stall_log.size()-1] < duration)
        `uvm_error("NO_TIMEOUT", $sformatf("observed output stall %0d shorter than requested %0d",
                   sys_mon.output_stall_log[sys_mon.output_stall_log.size()-1], duration))
    endtask

    task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      run_output_stall(10, 1);
      run_output_stall(100, 2);
      run_output_stall(1200, 3);
      if (sys_mon.accept_packet_count != 3 || sys_mon.consume_count != 3)
        `uvm_error("NO_TIMEOUT", $sformatf("output stall test inputs=%0d outputs=%0d, expected three each",
                   sys_mon.accept_packet_count, sys_mon.consume_count))
      for (int unsigned i = 3; i < 6; i++)
        if (sys_mon.bin_stall_cross[i] == 0)
          `uvm_error("NO_TIMEOUT", $sformatf("output stall duration bin %0d was not hit", i-3))
      phase.drop_objection(this);
    endtask
  endclass

  class test_random_stress extends system_base_test;
    int unsigned num_packets;

    `uvm_component_utils(test_random_stress)

    function new(string name = "test_random_stress", uvm_component parent);
      super.new(name, parent);
      num_packets = 80;
      ready_pattern_sel = READY_RANDOM;
      stress_coverage_sel = 1'b1;
    endfunction

    function void build_phase(uvm_phase phase);
      int unsigned s;
      super.build_phase(phase);
      if ($value$plusargs("STRESS_PACKETS=%d", s) && s > 0)
        num_packets = s;
    endfunction

    task run_phase(uvm_phase phase);
      system_stress_seq random_seq;
      system_fill_seq fill_seq;
      int unsigned expected_packets;
      phase.raise_objection(this);
      random_seq = system_stress_seq::type_id::create("random_seq");
      random_seq.seed = seed;
      random_seq.num_packets = num_packets;
      random_seq.start(m_seqr);
      system_drain();
      expected_packets = random_seq.generated_packets;
      set_ready(READY_HOLD0);
      fill_seq = system_fill_seq::type_id::create("fill_seq");
      fill_seq.seed = seed ^ 32'h51A7_0000;
      fill_seq.start(m_seqr);
      system_drain();
      expected_packets += fill_seq.generated_packets;
      if (sys_mon.accept_packet_count != expected_packets)
        `uvm_error("STRESS", $sformatf("accepted %0d packets, expected %0d",
                   sys_mon.accept_packet_count, expected_packets))
      if (sys_mon.consume_count != expected_packets)
        `uvm_error("STRESS", $sformatf("consumed %0d packets, expected %0d",
                   sys_mon.consume_count, expected_packets))
      if (m_mon.bin_limit_at == 0)
        `uvm_error("STRESS", "the randomized fill phase never reached the SPEC-2.2 full point (256 words behind the presented packet)")
      `uvm_info("STRESS", $sformatf("seed=%0d packets=%0d limit_at=%0d limit_below=%0d full_offered=%0d cross_hits=%0d",
                seed, expected_packets, m_mon.bin_limit_at, m_mon.bin_limit_below, m_mon.bin_full_offered,
                sys_mon.stress_cross_hits), UVM_LOW)
      phase.drop_objection(this);
    endtask
  endclass

  class test_stress_cross_exhaustive extends system_base_test;
    bit [31:0] last_seq[32];

    `uvm_component_utils(test_stress_cross_exhaustive)

    function new(string name = "test_stress_cross_exhaustive", uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD1;
      stress_coverage_sel = 1'b1;
    endfunction

    task automatic run_one(input int unsigned L, input int unsigned stream,
                           input bit [31:0] seq_number, input int unsigned ready);
      fc_script_seq seq;
      set_ready(ready);
      new_seq(seq);
      seq.seed = seed ^ seq_number ^ (L << 8) ^ (stream << 16) ^ ready;
      seq.reset_script();
      seq.add_packet(8 + L, stream, seq_number, L, 0, 0);
      seq.start(m_seqr);
      system_drain();
    endtask

    task run_phase(uvm_phase phase);
      bit [31:0] seq_number;
      int unsigned expected_packets;
      phase.raise_objection(this);
      expected_packets = 0;
      for (int unsigned stream = 1; stream <= 32; stream++) begin
        run_one(1, stream, 32'd1, READY_HOLD1);
        last_seq[stream-1] = 32'd1;
        expected_packets++;
        for (int unsigned L = 1; L <= 37; L++) begin
          for (int unsigned d = 0; d < 4; d++) begin
            for (int unsigned r = 0; r < 4; r++) begin
              case (d)
                0: seq_number = last_seq[stream-1] + 32'd1;
                1: seq_number = last_seq[stream-1] + 32'd2;
                2: seq_number = last_seq[stream-1];
                default: seq_number = last_seq[stream-1] - 32'd1;
              endcase
              run_one(L, stream, seq_number, r);
              last_seq[stream-1] = seq_number;
              expected_packets++;
            end
          end
        end
      end
      if (expected_packets != 18976)
        `uvm_error("STRESS", $sformatf("generated %0d packets, expected 18976", expected_packets))
      if (sys_mon.accept_packet_count != expected_packets ||
          sys_mon.consume_count != expected_packets)
        `uvm_error("STRESS", $sformatf("accepted=%0d consumed=%0d expected=%0d",
                   sys_mon.accept_packet_count, sys_mon.consume_count, expected_packets))
      if (sys_mon.stress_cross_hits != 18944)
        `uvm_error("STRESS", $sformatf("stress cross hit %0d/18944 bins", sys_mon.stress_cross_hits))
      phase.drop_objection(this);
    endtask
  endclass

endpackage
