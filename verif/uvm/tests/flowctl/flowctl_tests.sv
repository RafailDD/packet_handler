// flowctl_tests.sv — tests for the flow-control feature group
// (vplan VP-03/04/05/10/15/19/20): input and output back-pressure, buffer
// full, i_valid gaps, back-to-back packets and throughput. All checks are
// derived from docs/spec.md only; the DUT is touched exclusively through its
// top-level ports. Each test ends by printing "TEST PASS" / "TEST FAIL".
package ph_flowctl_tests_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import ph_items_pkg::*;
  import ph_env_pkg::*;
  import ph_tests_pkg::*;
  import ph_rx_agent_pkg::*;
  import ph_rand_pkg::*;
  import ph_vif_pkg::*;
  import ph_flowctl_item_pkg::*;
  import ph_flowctl_driver_pkg::*;
  import ph_flowctl_seqs_pkg::*;
  import ph_flowctl_mon_pkg::*;

  // ---------------------------------------------------------------
  // flowctl_base_test — environment + scripted flowctl driver +
  // flowctl monitor, with helpers shared by all group tests.
  // ---------------------------------------------------------------
  class flowctl_base_test extends ph_base_test;
    flowctl_sequencer m_seqr;
    flowctl_driver    m_drv;
    flowctl_mon       m_mon;

    `uvm_component_utils(flowctl_base_test)

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      m_seqr = flowctl_sequencer::type_id::create("m_seqr", this);
      m_drv  = flowctl_driver::type_id::create("m_drv", this);
      m_mon  = flowctl_mon::type_id::create("m_mon", this);
      g_ready_pattern = ready_pattern_sel;
    endfunction

    function void connect_phase(uvm_phase phase);
      super.connect_phase(phase);
      m_drv.seq_item_port.connect(m_seqr.seq_item_export);
      // connect_phase runs bottom-up, so the env's ready driver exists here
      m_drv.ready_drv = env.m_rx.ready_drv;
    endfunction

    task new_seq(output fc_script_seq s);
      s = fc_script_seq::type_id::create("seq");
      s.seed = seed;
      s.reset_script();
    endtask

    task wait_cycles(int unsigned n);
      repeat (n) @(posedge ph_vif_pkg::vif.i_clk);
    endtask

    // poke the environment's i_ready pattern off-edge (race-free); the new
    // pattern is applied by the env ready driver from the following edge
    task set_ready(int unsigned pat);
      @(posedge ph_vif_pkg::vif.i_clk);
      #1;
      env.m_rx.ready_drv.pattern = ready_pattern_e'(pat);
      g_ready_pattern = pat;
    endtask

    // release the output side and wait until every expected output packet
    // and pulse has been observed (scoreboard queues empty, monitor model
    // drained, o_valid low)
    task drain(input int unsigned max_cycles = 50000);
      int unsigned c;
      set_ready(READY_HOLD1);
      c = 0;
      while (c < max_cycles) begin
        @(posedge ph_vif_pkg::vif.i_clk);
        c++;
        if (env.m_sb.exp_q.size() == 0 && env.m_sb.xpulse_q.size() == 0 &&
            m_mon.pending_packets() == 0 && ph_vif_pkg::vif.o_valid !== 1'b1)
          break;
      end
      wait_cycles(20);
    endtask

    function void report_phase(uvm_phase phase);
      int unsigned errs;
      errs = uvm_root::get().get_report_server().get_severity_count(UVM_ERROR);
      if (errs == 0 && env.m_sb.errors == 0 && env.m_sb.drain_ok && m_mon.errors == 0)
        $display("TEST PASS");
      else
        $display("TEST FAIL (uvm errors=%0d, scoreboard errors=%0d, drain_ok=%0b, flowctl errors=%0d)",
                 errs, env.m_sb.errors, env.m_sb.drain_ok, m_mon.errors);
    endfunction
  endclass

  // ---------------------------------------------------------------
  // VP-03: acceptance rule — a word is accepted iff i_valid & o_ready at
  // a rising edge (SPEC-2.1); all four i_valid x o_ready combinations are
  // exercised and the scoreboard verifies the DUT processed exactly the
  // accepted words.
  // ---------------------------------------------------------------
  class test_accept_rule extends flowctl_base_test;
    `uvm_component_utils(test_accept_rule)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD0;
    endfunction
    task run_phase(uvm_phase phase);
      fc_script_seq seq;
      phase.raise_objection(this);
      // fill the buffer completely while stalled: bins 11 (offer+ready)
      // during the fill, then 00 (idle+not-ready) once the script ends
      new_seq(seq);
      seq.plan_fill(256, 1);
      seq.start(m_seqr);
      wait_cycles(10);
      // offer a packet while full (bin 10), then release (bin 11 again)
      new_seq(seq);
      seq.add_packet_n(2, 3, 0, 0);
      seq.add_ready(FC_RT_FULL, 0, READY_HOLD0);
      seq.add_ready(FC_RT_WAIT, 5, 0);
      seq.add_ready(FC_RT_CYCLES, 0, READY_HOLD1);
      seq.start(m_seqr);
      drain();
      // normal traffic with i_valid gaps: bins 01 (idle+ready) and 11
      new_seq(seq);
      seq.add_packet_n(4, 4, 2, 3);
      seq.add_packet_n(1, 5, 1, 0);
      seq.start(m_seqr);
      drain();
      if (m_mon.bin_iv_or[0] == 0) `uvm_error("TEST", "VP-03 bin i_valid=0,o_ready=0 not hit")
      if (m_mon.bin_iv_or[1] == 0) `uvm_error("TEST", "VP-03 bin i_valid=0,o_ready=1 not hit")
      if (m_mon.bin_iv_or[2] == 0) `uvm_error("TEST", "VP-03 bin i_valid=1,o_ready=0 not hit")
      if (m_mon.bin_iv_or[3] == 0) `uvm_error("TEST", "VP-03 bin i_valid=1,o_ready=1 not hit")
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------
  // VP-04: fill to exactly 255 buffered words with the output stalled;
  // o_ready must stay 1 (SPEC-2.2: o_ready=1 whenever <256 words buffered)
  // and no input stall may occur before the buffer is full.
  // ---------------------------------------------------------------
  class test_buffer_fill_255 extends flowctl_base_test;
    `uvm_component_utils(test_buffer_fill_255)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD0;
    endfunction
    task run_phase(uvm_phase phase);
      fc_script_seq seq;
      phase.raise_objection(this);
      new_seq(seq);
      seq.plan_fill(255, 1);
      seq.start(m_seqr);
      @(posedge ph_vif_pkg::vif.i_clk);
      if (m_mon.fill != 255)
        `uvm_error("TEST", $sformatf("fill model is %0d, expected 255 after 255 accepted words", m_mon.fill))
      if (ph_vif_pkg::vif.o_ready !== 1'b1)
        `uvm_error("TEST", "SPEC-2.2: o_ready must be 1 with 255 words buffered")
      if (m_mon.stall_cycles != 0)
        `uvm_error("TEST", $sformatf("input stalled %0d cycles before the buffer was full", m_mon.stall_cycles))
      drain();
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------
  // VP-04: fill to exactly 256 buffered words with the output stalled;
  // o_ready must read 0 from the cycle after the 256th acceptance
  // (SPEC-2.2), a word offered while full must not be accepted, and
  // o_ready must return to 1 in the cycle after a consumption frees a
  // slot. The monitor checks o_ready against the SPEC-2.2 fill model on
  // every cycle; the test checks the scenario counters.
  // ---------------------------------------------------------------
  class test_buffer_full_256 extends flowctl_base_test;
    `uvm_component_utils(test_buffer_full_256)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD0;
    endfunction
    task run_phase(uvm_phase phase);
      fc_script_seq seq;
      phase.raise_objection(this);
      new_seq(seq);
      seq.plan_fill(256, 1);                 // exactly 256 buffered words
      seq.add_packet_n(1, 2, 0, 0);           // offered while full, held (SPEC-2.2)
      seq.add_ready(FC_RT_FULL, 0, READY_HOLD0);
      seq.add_ready(FC_RT_WAIT, 10, 0);       // hold the offer while full
      seq.add_ready(FC_RT_CYCLES, 0, READY_HOLD1); // release the output side
      seq.start(m_seqr);
      drain();
      if (m_mon.bin_ready_full0 == 0)
        `uvm_error("TEST", "VP-04: o_ready never read 0 with 256 words buffered")
      if (m_mon.bin_full_offered == 0)
        `uvm_error("TEST", "VP-04: no word was offered while the buffer was full")
      if (m_mon.bin_ready_release1 == 0)
        `uvm_error("TEST", "VP-04: o_ready did not return to 1 after a consume while full")
      if (m_mon.accept_count != 259)
        `uvm_error("TEST", $sformatf("accepted %0d words, expected 259 (256 fill + 3 packet)",
                                     m_mon.accept_count))
      phase.drop_objection(this);
    endtask
  endclass

// ---------------------------------------------------------------
  // VP-03: o_ready independence — o_ready never depends on i_valid,
  // i_data or i_last (SPEC-2.1); it is a function of the buffer fill
  // level only. With the fill level held constant, random toggling of
  // the input controls must not move o_ready.
  // ---------------------------------------------------------------
  class test_ready_independence extends flowctl_base_test;
    `uvm_component_utils(test_ready_independence)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD0;
    endfunction

    task noise(input int unsigned cycles, input bit toggle_valid);
      ph_rand r;
      int unsigned ac0;
      r = new(32'h5EED_0000 ^ seed);
      ac0 = m_mon.accept_count;
      for (int unsigned i = 0; i < cycles; i++) begin
        @(posedge ph_vif_pkg::vif.i_clk);
        #1;
        ph_vif_pkg::vif.i_data = r.next();
        ph_vif_pkg::vif.i_last = r.next()[0];
        if (toggle_valid) ph_vif_pkg::vif.i_valid = r.next()[0];
        else              ph_vif_pkg::vif.i_valid = 1'b0;
      end
      #1;
      ph_vif_pkg::vif.i_valid = 1'b0;
      ph_vif_pkg::vif.i_last  = 1'b0;
      if (m_mon.accept_count != ac0)
        `uvm_error("TEST", $sformatf("SPEC-2.1: %0d words accepted during the independence noise phase",
          m_mon.accept_count - ac0));
    endtask

    task run_phase(uvm_phase phase);
      fc_script_seq seq;
      phase.raise_objection(this);
      // phase A: partially filled buffer (not full), i_valid held 0 while
      // i_data/i_last toggle randomly — o_ready must stay 1
      new_seq(seq);
      seq.plan_fill(60, 1);
      seq.start(m_seqr);
      noise(60, 1'b0);
      @(posedge ph_vif_pkg::vif.i_clk);
      if (ph_vif_pkg::vif.o_ready !== 1'b1)
        `uvm_error("TEST", "SPEC-2.1: o_ready moved while only i_data/i_last toggled (buffer not full)");
      if (m_mon.fill != 60)
        `uvm_error("TEST", $sformatf("fill model is %0d, expected 60", m_mon.fill));
      // phase B: buffer full, i_valid/i_data/i_last all toggle randomly —
      // o_ready must stay 0 and nothing may be accepted
      new_seq(seq);
      seq.plan_fill(196, 1);
      seq.start(m_seqr);
      noise(60, 1'b1);
      @(posedge ph_vif_pkg::vif.i_clk);
      if (ph_vif_pkg::vif.o_ready !== 1'b0)
        `uvm_error("TEST", "SPEC-2.1/2.2: o_ready moved while full and inputs toggled");
      if (m_mon.fill != 256)
        `uvm_error("TEST", $sformatf("fill model is %0d, expected 256", m_mon.fill));
      drain();
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------
  // VP-04: buffer full hold — a word offered while o_ready=0 must not be
  // accepted; the transmitter holds it stable (SPEC-2.2) and it is
  // accepted exactly once, with intact data, after the output side frees
  // a slot.
  // ---------------------------------------------------------------
  class test_buffer_full_hold extends flowctl_base_test;
    `uvm_component_utils(test_buffer_full_hold)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD0;
    endfunction
    task run_phase(uvm_phase phase);
      fc_script_seq seq;
      phase.raise_objection(this);
      new_seq(seq);
      seq.plan_fill(256, 1);
      seq.add_packet_n(2, 2, 0, 0);            // offered while full, held
      seq.add_ready(FC_RT_FULL, 0, READY_HOLD0);
      seq.add_ready(FC_RT_WAIT, 25, 0);         // hold the offer while full
      seq.add_ready(FC_RT_CYCLES, 0, READY_HOLD1);
      seq.start(m_seqr);
      drain();
      if (m_mon.stall_cycles < 25)
        `uvm_error("TEST", $sformatf("VP-04: offer was not held while full (stall_cycles=%0d)", m_mon.stall_cycles));
      if (m_mon.accept_count != 260)
        `uvm_error("TEST", $sformatf("VP-04: accepted %0d words, expected 260 (held word accepted exactly once)",
          m_mon.accept_count));
      if (m_mon.bin_full_offered == 0)
        `uvm_error("TEST", "VP-04: no word offered while full was observed");
      if (m_mon.bin_ready_release1 == 0)
        `uvm_error("TEST", "VP-04: o_ready did not return to 1 after a consume while full");
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------
  // VP-04: buffer release after consume — when the buffer is full and a
  // buffered word is consumed on the output side, o_ready returns to 1
  // in the following cycle (SPEC-2.2); the held offer is then accepted.
  // ---------------------------------------------------------------
  class test_buffer_release_after_consume extends flowctl_base_test;
    `uvm_component_utils(test_buffer_release_after_consume)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD0;
    endfunction
    task run_phase(uvm_phase phase);
      fc_script_seq seq;
      phase.raise_objection(this);
      new_seq(seq);
      seq.plan_fill(256, 1);
      seq.add_packet_n(1, 2, 0, 0);
      seq.add_ready(FC_RT_FULL, 0, READY_HOLD1);  // release as soon as full is seen
      seq.start(m_seqr);
      drain();
      if (m_mon.bin_ready_release1 == 0)
        `uvm_error("TEST", "VP-04: o_ready did not read 1 in the cycle after a consume while full");
      if (m_mon.bin_ready_full0 == 0)
        `uvm_error("TEST", "VP-04: o_ready never read 0 with 256 words buffered");
      if (m_mon.accept_count != 259)
        `uvm_error("TEST", $sformatf("VP-04: accepted %0d words, expected 259", m_mon.accept_count));
      if (m_mon.consume_count != 23)
        `uvm_error("TEST", $sformatf("VP-04: consumed %0d packets, expected 23", m_mon.consume_count));
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------
  // VP-04 (random): random back-pressure — seeded random traffic with
  // random i_valid gaps under a random i_ready pattern; the monitor
  // checks o_ready against the SPEC-2.2 fill model on every cycle and
  // the scoreboard checks every output packet.
  // ---------------------------------------------------------------
  class test_backpressure_random extends flowctl_base_test;
    int unsigned num_packets;
    `uvm_component_utils(test_backpressure_random)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      num_packets = 300;
      ready_pattern_sel = READY_RANDOM;
    endfunction
    function void build_phase(uvm_phase phase);
      int s;
      super.build_phase(phase);
      if ($value$plusargs("NUM_PACKETS=%d", s) && s > 0) num_packets = s;
    endfunction
    task run_phase(uvm_phase phase);
      fc_random_traffic_seq seq;
      phase.raise_objection(this);
      seq = fc_random_traffic_seq::type_id::create("seq");
      seq.seed = seed;
      seq.num_packets = num_packets;
      seq.gap_max = 4;
      seq.inter_gap_max = 3;
      seq.start(m_seqr);
      drain();
      `uvm_info("TEST", $sformatf("VP-04 random: accepts=%0d consumes=%0d stall_cycles=%0d full_offered=%0d fill256=%0d",
        m_mon.accept_count, m_mon.consume_count, m_mon.stall_cycles,
        m_mon.bin_full_offered, m_mon.bin_fill[4]), UVM_LOW)
      if (m_mon.bin_fill[4] == 0)
        `uvm_warning("TEST", "VP-04 random: buffer never reached 256 words with this seed");
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------
  // VP-05: i_valid gaps of directed lengths (0, 1, 2, 3, 4-15, 16-255,
  // >256 cycles) after every word of a packet, including mid-packet and
  // between packets (SPEC-2.3); no timeout, no data loss.
  // ---------------------------------------------------------------
  class test_valid_gaps extends flowctl_base_test;
    `uvm_component_utils(test_valid_gaps)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD1;
    endfunction
    task run_phase(uvm_phase phase);
      fc_script_seq seq;
      int unsigned Gs[7] = '{0, 1, 2, 3, 5, 20, 300};
      phase.raise_objection(this);
      new_seq(seq);
      for (int i = 0; i < 7; i++)
        seq.add_packet_n(4, i + 1, Gs[i], Gs[i]);
      seq.start(m_seqr);
      drain();
      for (int b = 0; b < 7; b++)
        if (m_mon.bin_gap_len[b] == 0)
          `uvm_error("TEST", $sformatf("VP-05: gap-length bin %0d not hit", b));
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------
  // VP-05: i_valid gaps at directed positions — after header word 0,
  // after the seqNumber word, mid-payload, and between packets
  // (SPEC-2.3); gap position x length cross bins.
  // ---------------------------------------------------------------
  class test_valid_gap_mid_packet extends flowctl_base_test;
    `uvm_component_utils(test_valid_gap_mid_packet)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD1;
    endfunction
    task run_phase(uvm_phase phase);
      fc_script_seq seq;
      phase.raise_objection(this);
      new_seq(seq);
      seq.add_packet_gaps(4, 1, '{7, 3, 100, 1, 0, 50});
      seq.add_packet_gaps(2, 2, '{0, 0, 0, 0});
      seq.start(m_seqr);
      drain();
      if (m_mon.bin_gap_pos[0] == 0) `uvm_error("TEST", "VP-05: no gap in the header region");
      if (m_mon.bin_gap_pos[1] == 0) `uvm_error("TEST", "VP-05: no gap in the payload region");
      if (m_mon.bin_gap_pos[2] == 0) `uvm_error("TEST", "VP-05: no gap between packets");
      if (m_mon.bin_gap_cross[0][4] == 0) `uvm_error("TEST", "VP-05: header x 4-15 gap cross not hit");
      if (m_mon.bin_gap_cross[0][3] == 0) `uvm_error("TEST", "VP-05: header x 3 gap cross not hit");
      if (m_mon.bin_gap_cross[1][5] == 0) `uvm_error("TEST", "VP-05: payload x 16-255 gap cross not hit");
      if (m_mon.bin_gap_cross[1][1] == 0) `uvm_error("TEST", "VP-05: payload x 1 gap cross not hit");
      if (m_mon.bin_gap_cross[1][0] == 0) `uvm_error("TEST", "VP-05: payload x 0 gap cross not hit");
      if (m_mon.bin_gap_cross[2][5] == 0) `uvm_error("TEST", "VP-05: between x 16-255 gap cross not hit");
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------
  // VP-05/SPEC-7.6: i_valid while o_ready=0 — words offered while the
  // buffer is full are never partially consumed: the held word is
  // accepted exactly once, with intact data, when o_ready returns.
  // ---------------------------------------------------------------
  class test_valid_while_not_ready extends flowctl_base_test;
    `uvm_component_utils(test_valid_while_not_ready)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD0;
    endfunction
    task run_phase(uvm_phase phase);
      fc_script_seq seq;
      phase.raise_objection(this);
      new_seq(seq);
      seq.plan_fill(256, 1);
      seq.start(m_seqr);
      wait_cycles(10);                       // i_valid=0 while full (SPEC-7.6)
      new_seq(seq);
      seq.add_packet_n(1, 2, 0, 0);           // offered while not ready
      seq.add_ready(FC_RT_FULL, 0, READY_HOLD0);
      seq.add_ready(FC_RT_WAIT, 30, 0);       // held while o_ready=0
      seq.add_ready(FC_RT_CYCLES, 0, READY_HOLD1);
      seq.start(m_seqr);
      drain();
      if (m_mon.stall_cycles < 30)
        `uvm_error("TEST", $sformatf("SPEC-7.6: offer not held while o_ready=0 (stall_cycles=%0d)", m_mon.stall_cycles));
      if (m_mon.accept_count != 259)
        `uvm_error("TEST", $sformatf("SPEC-7.6: accepted %0d words, expected 259 (no partial consumption)",
          m_mon.accept_count));
      if (m_mon.bin_full_offered == 0)
        `uvm_error("TEST", "SPEC-7.6: no word offered while o_ready=0 was observed");
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------
  // VP-10: output handshake under all four i_ready patterns (held-1,
  // held-0, alternating, random) — o_data valid with o_valid, consumed
  // iff o_valid&i_ready, stable under stall, >=1 bubble between packets
  // (SPEC-4.4; SVA + scoreboard + monitor checks run continuously).
  // ---------------------------------------------------------------
  class test_output_handshake extends flowctl_base_test;
    `uvm_component_utils(test_output_handshake)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD1;
    endfunction
    task run_phase(uvm_phase phase);
      fc_script_seq seq;
      phase.raise_objection(this);
      new_seq(seq);
      seq.add_packet_n(3, 1, 0, 0);
      seq.add_packet_n(3, 2, 0, 0);
      seq.add_packet_n(3, 3, 0, 0);
      seq.add_packet_n(3, 4, 0, 0);                       // 20 words, held-1
      seq.add_ready(FC_RT_ACCEPTS, 20, READY_HOLD0);       // held-0 stall
      seq.add_ready(FC_RT_WAIT, 40, 0);
      seq.add_ready(FC_RT_CYCLES, 0, READY_HOLD1);
      seq.add_packet_n(2, 5, 0, 0);
      seq.add_packet_n(2, 6, 0, 0);
      seq.add_packet_n(2, 7, 0, 0);                       // 12 words
      seq.add_ready(FC_RT_ACCEPTS, 12, READY_TOGGLE);      // alternating
      seq.add_packet_n(3, 8, 0, 0);
      seq.add_packet_n(3, 9, 0, 0);
      seq.add_packet_n(3, 10, 0, 0);                      // 15 words
      seq.add_ready(FC_RT_ACCEPTS, 15, READY_RANDOM);      // random
      seq.add_packet_n(1, 11, 0, 0);
      seq.add_packet_n(1, 12, 0, 0);
      seq.add_packet_n(1, 13, 0, 0);
      seq.add_packet_n(1, 14, 0, 0);                      // 12 words
      seq.add_ready(FC_RT_ACCEPTS, 12, READY_HOLD1);
      seq.start(m_seqr);
      drain();
      for (int p = 0; p < 4; p++)
        if (m_mon.bin_ready_pat[p] == 0)
          `uvm_error("TEST", $sformatf("VP-10: i_ready pattern %0d never applied", p));
      if (m_mon.accept_count != 59)
        `uvm_error("TEST", $sformatf("VP-10: accepted %0d words, expected 59", m_mon.accept_count));
      if (m_mon.consume_count != 14)
        `uvm_error("TEST", $sformatf("VP-10: consumed %0d packets, expected 14", m_mon.consume_count));
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------
  // VP-10: output stall hold — with i_ready=0, a presented o_valid/
  // o_data must hold stable indefinitely (SPEC-4.4); after release the
  // packet is consumed exactly once with intact data.
  // ---------------------------------------------------------------
  class test_output_stall_hold extends flowctl_base_test;
    `uvm_component_utils(test_output_stall_hold)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD0;
    endfunction
    task run_phase(uvm_phase phase);
      fc_script_seq seq;
      phase.raise_objection(this);
      fork
        begin
          int unsigned c = 0;
          bit seen = 0;
          bit [295:0] held;
          while (c < 400 && !seen) begin
            @(posedge ph_vif_pkg::vif.i_clk);
            c++;
            if (ph_vif_pkg::vif.o_valid === 1'b1 && ph_vif_pkg::vif.i_ready === 1'b0) begin
              seen = 1;
              held = ph_vif_pkg::vif.o_data;
              repeat (40) begin
                @(posedge ph_vif_pkg::vif.i_clk);
                if (ph_vif_pkg::vif.i_ready === 1'b1) break;
                if (ph_vif_pkg::vif.o_valid !== 1'b1)
                  `uvm_error("TEST", "SPEC-4.4: o_valid dropped while i_ready=0");
                if (ph_vif_pkg::vif.o_data !== held)
                  `uvm_error("TEST", "SPEC-4.4: o_data changed while i_ready=0");
              end
            end
          end
          if (!seen)
            `uvm_warning("TEST", "no o_valid=1 while i_ready=0 presentation observed during the stall");
        end
        begin
          new_seq(seq);
          seq.add_packet_n(2, 1, 0, 0);
          seq.add_packet_n(3, 2, 0, 0);
          seq.add_ready(FC_RT_WAIT, 120, 0);            // stay stalled
          seq.add_ready(FC_RT_CYCLES, 0, READY_HOLD1);  // release
          seq.start(m_seqr);
        end
      join
      drain();
      if (m_mon.bin_ready_pat[1] == 0)
        `uvm_error("TEST", "VP-10: held-0 i_ready pattern never applied");
      if (m_mon.accept_count != 9)
        `uvm_error("TEST", $sformatf("VP-10: accepted %0d words, expected 9", m_mon.accept_count));
      if (m_mon.consume_count != 2)
        `uvm_error("TEST", $sformatf("VP-10: consumed %0d packets, expected 2", m_mon.consume_count));
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------
  // VP-10: o_valid gap — number of o_valid=0 cycles between
  // presentations (SPEC-4.4 mandates >= 1): back-to-back traffic,
  // queued release after a stall, and gapped input.
  // ---------------------------------------------------------------
  class test_output_valid_gap extends flowctl_base_test;
    `uvm_component_utils(test_output_valid_gap)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD1;
    endfunction
    task run_phase(uvm_phase phase);
      fc_script_seq seq;
      int unsigned bub_total;
      phase.raise_objection(this);
      new_seq(seq);
      for (int i = 0; i < 6; i++) seq.add_packet_n(1, 1, 0, 0);   // back-to-back min packets
      seq.add_ready(FC_RT_ACCEPTS, 18, READY_HOLD0);              // stall
      for (int i = 0; i < 4; i++) seq.add_packet_n(2, 2, 0, 0);   // queue packets
      seq.add_ready(FC_RT_WAIT, 30, 0);
      seq.add_ready(FC_RT_CYCLES, 0, READY_HOLD1);                // release
      seq.add_packet_n(3, 3, 5, 8);                               // gapped input
      seq.add_packet_n(3, 4, 5, 8);
      seq.start(m_seqr);
      drain();
      bub_total = m_mon.bin_bubble[0] + m_mon.bin_bubble[1] + m_mon.bin_bubble[2];
      `uvm_info("TEST", $sformatf("VP-10 bubbles: eq1=%0d eq2=%0d gt2=%0d",
        m_mon.bin_bubble[0], m_mon.bin_bubble[1], m_mon.bin_bubble[2]), UVM_LOW);
      if (bub_total == 0)
        `uvm_error("TEST", "VP-10: no o_valid bubble observed between presentations");
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------
  // VP-15: input throughput — with i_ready=1 the input sustains one
  // word per clock: a long back-to-back burst must be accepted with no
  // input stall at all (SPEC-6.1).
  // ---------------------------------------------------------------
  class test_throughput_input extends flowctl_base_test;
    `uvm_component_utils(test_throughput_input)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD1;
    endfunction
    task run_phase(uvm_phase phase);
      fc_script_seq seq;
      phase.raise_objection(this);
      new_seq(seq);
      for (int i = 0; i < 60; i++) seq.add_packet_n(1 + (i % 10), 1 + (i % 4), 0, 0);
      seq.start(m_seqr);
      drain();
      if (m_mon.stall_cycles != 0)
        `uvm_error("TEST", $sformatf("SPEC-6.1: input stalled %0d cycles during a back-to-back burst with i_ready=1",
          m_mon.stall_cycles));
      if (m_mon.accept_count != 450)
        `uvm_error("TEST", $sformatf("SPEC-6.1: accepted %0d words, expected 450", m_mon.accept_count));
      if (m_mon.consume_count != 60)
        `uvm_error("TEST", $sformatf("SPEC-6.1: consumed %0d packets, expected 60", m_mon.consume_count));
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------
  // VP-15: output throughput — for back-to-back packets with i_ready=1
  // the design sustains one packet per 2+n clocks on the output side
  // (SPEC-6.1): every consume interval of a back-to-back same-n pair
  // must be <= 2+n.
  // ---------------------------------------------------------------
  class test_throughput_output_backtoback extends flowctl_base_test;
    `uvm_component_utils(test_throughput_output_backtoback)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD1;
    endfunction
    task run_phase(uvm_phase phase);
      fc_script_seq seq;
      int unsigned checked;
      phase.raise_objection(this);
      new_seq(seq);
      for (int n = 1; n <= 10; n++)
        for (int k = 0; k < 8; k++)
          seq.add_packet_n(n, n, 0, (k == 7) ? 6 : 0);
      seq.start(m_seqr);
      drain();
      checked = 0;
      for (int i = 1; i < m_mon.consume_cycle_log.size(); i++) begin
        int unsigned n = m_mon.consume_n_log[i];
        if (m_mon.consume_ig_log[i] == 0 && n == m_mon.consume_n_log[i-1] && n >= 1 && n <= 10) begin
          int unsigned ivl = m_mon.consume_interval_log[i];
          checked++;
          if (ivl > 2 + n)
            `uvm_error("TEST", $sformatf("SPEC-6.1: consume interval %0d > 2+n=%0d (n=%0d) between cycles %0d and %0d",
              ivl, 2 + n, n, m_mon.consume_cycle_log[i-1], m_mon.consume_cycle_log[i]));
        end
      end
      if (checked < 60)
        `uvm_error("TEST", $sformatf("VP-15: only %0d back-to-back consume intervals checked, expected >= 60", checked));
      `uvm_info("TEST", $sformatf("VP-15: %0d back-to-back consume intervals checked", checked), UVM_LOW);
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------
  // VP-19: output back-pressure — i_ready patterns crossed with the
  // buffer fill level: (held-0, not full), (held-0, full), (toggling,
  // full), (random, any); no loss, no spurious output, correct resume.
  // ---------------------------------------------------------------
  class test_output_backpressure extends flowctl_base_test;
    `uvm_component_utils(test_output_backpressure)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD1;
    endfunction
    task run_phase(uvm_phase phase);
      fc_script_seq seq;
      phase.raise_objection(this);
      new_seq(seq);
      seq.add_packet_n(2, 1, 0, 0);
      seq.add_packet_n(2, 2, 0, 0);                        // 8 words
      seq.add_ready(FC_RT_ACCEPTS, 8, READY_HOLD0);         // stall, not full
      seq.add_ready(FC_RT_WAIT, 25, 0);
      seq.add_ready(FC_RT_CYCLES, 0, READY_HOLD1);
      seq.add_ready(FC_RT_ACCEPTS, 40, READY_HOLD0);        // stall again
      seq.plan_fill(300, 3);                                // over-fill -> full
      seq.add_ready(FC_RT_FULL, 0, READY_HOLD0);
      seq.add_ready(FC_RT_WAIT, 20, 0);                     // (hold0, full)
      seq.add_ready(FC_RT_CYCLES, 0, READY_TOGGLE);         // (toggle, full)
      seq.add_ready(FC_RT_WAIT, 30, 0);
      seq.add_ready(FC_RT_CYCLES, 0, READY_RANDOM);         // (random, any)
      seq.add_packet_n(3, 4, 0, 0);
      seq.add_packet_n(3, 5, 0, 0);
      seq.add_ready(FC_RT_WAIT, 40, 0);
      seq.add_ready(FC_RT_CYCLES, 0, READY_HOLD1);
      seq.start(m_seqr);
      drain();
      if (m_mon.bin_x_ready_fill[1][0] == 0)
        `uvm_error("TEST", "VP-19: (i_ready held 0, buffer not full) bin not hit");
      if (m_mon.bin_x_ready_fill[1][1] == 0)
        `uvm_error("TEST", "VP-19: (i_ready held 0, buffer full) bin not hit");
      if (m_mon.bin_x_ready_fill[3][0] + m_mon.bin_x_ready_fill[3][1] == 0)
        `uvm_error("TEST", "VP-19: (i_ready random, any fill) bin not hit");
      if (m_mon.bin_x_ready_fill[2][1] == 0)
        `uvm_warning("TEST", "VP-19: (i_ready toggling, buffer full) bin not hit");
      if (m_mon.accept_count != 318)
        `uvm_error("TEST", $sformatf("VP-19: accepted %0d words, expected 318", m_mon.accept_count));
      if (m_mon.consume_count != 29)
        `uvm_error("TEST", $sformatf("VP-19: consumed %0d packets, expected 29", m_mon.consume_count));
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------
  // VP-19: full buffer plus stall — buffer full while the output is
  // stalled and the input keeps offering words: nothing is accepted,
  // nothing is lost; correct resume on release (SPEC-2.2/4.4).
  // ---------------------------------------------------------------
  class test_full_buffer_plus_stall extends flowctl_base_test;
    `uvm_component_utils(test_full_buffer_plus_stall)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD0;
    endfunction
    task run_phase(uvm_phase phase);
      fc_script_seq seq;
      phase.raise_objection(this);
      new_seq(seq);
      seq.plan_fill(256, 1);
      seq.add_packet_n(2, 2, 0, 0);
      seq.add_packet_n(1, 3, 0, 0);
      seq.add_ready(FC_RT_FULL, 0, READY_HOLD0);
      seq.add_ready(FC_RT_WAIT, 40, 0);            // full + output stalled
      seq.add_ready(FC_RT_CYCLES, 0, READY_HOLD1);
      seq.start(m_seqr);
      drain();
      if (m_mon.stall_cycles < 40)
        `uvm_error("TEST", $sformatf("VP-19: input offer not held while full+stalled (stall_cycles=%0d)",
          m_mon.stall_cycles));
      if (m_mon.bin_x_ready_fill[1][1] == 0)
        `uvm_error("TEST", "VP-19: (i_ready held 0, buffer full) bin not hit");
      if (m_mon.bin_full_offered == 0)
        `uvm_error("TEST", "VP-19: no word offered while full+stalled was observed");
      if (m_mon.accept_count != 263)
        `uvm_error("TEST", $sformatf("VP-19: accepted %0d words, expected 263", m_mon.accept_count));
      if (m_mon.consume_count != 24)
        `uvm_error("TEST", $sformatf("VP-19: consumed %0d packets, expected 24", m_mon.consume_count));
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------
  // VP-19: stall resume — output stalls in the middle of back-to-back
  // traffic and resumes twice; no loss, no duplication, order kept
  // (SPEC-4.4/4.5), o_ready follows the fill model throughout.
  // ---------------------------------------------------------------
  class test_stall_resume extends flowctl_base_test;
    `uvm_component_utils(test_stall_resume)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD1;
    endfunction
    task run_phase(uvm_phase phase);
      fc_script_seq seq;
      phase.raise_objection(this);
      new_seq(seq);
      for (int i = 0; i < 30; i++) seq.add_packet_n(1 + (i % 5), 1 + (i % 3), 0, 0);
      seq.add_ready(FC_RT_ACCEPTS, 30, READY_HOLD0);   // first stall mid-traffic
      seq.add_ready(FC_RT_WAIT, 30, 0);
      seq.add_ready(FC_RT_CYCLES, 0, READY_HOLD1);
      seq.add_ready(FC_RT_ACCEPTS, 20, READY_HOLD0);   // second stall
      seq.add_ready(FC_RT_WAIT, 50, 0);
      seq.add_ready(FC_RT_CYCLES, 0, READY_HOLD1);
      seq.start(m_seqr);
      drain();
      if (m_mon.bin_ready_pat[1] == 0)
        `uvm_error("TEST", "VP-19: held-0 pattern never applied during stall/resume");
      if (m_mon.accept_count != 150)
        `uvm_error("TEST", $sformatf("VP-19: accepted %0d words, expected 150", m_mon.accept_count));
      if (m_mon.consume_count != 30)
        `uvm_error("TEST", $sformatf("VP-19: consumed %0d packets, expected 30 (no loss/duplication)",
          m_mon.consume_count));
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------
  // VP-20: back-to-back packets — the next packet starts the very cycle
  // after the previous packet's i_last word (inter-packet gap 0,
  // SPEC-2.1/2.3/4.4/6.1); output keeps the mandated >=1 bubble.
  // ---------------------------------------------------------------
  class test_backtoback_packets extends flowctl_base_test;
    `uvm_component_utils(test_backtoback_packets)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD1;
    endfunction
    task run_phase(uvm_phase phase);
      fc_script_seq seq;
      phase.raise_objection(this);
      new_seq(seq);
      for (int i = 0; i < 20; i++) seq.add_packet_n(1 + (i % 10), 1 + (i % 5), 0, 0);
      seq.start(m_seqr);
      drain();
      if (m_mon.bin_inter_gap[0] != 19)
        `uvm_error("TEST", $sformatf("VP-20: %0d back-to-back packet boundaries, expected 19",
          m_mon.bin_inter_gap[0]));
      if (m_mon.bin_inter_gap[1] != 0 || m_mon.bin_inter_gap[2] != 0)
        `uvm_error("TEST", "VP-20: unexpected non-zero inter-packet gaps");
      if (m_mon.stall_cycles != 0)
        `uvm_error("TEST", $sformatf("VP-20: input stalled %0d cycles during back-to-back packets",
          m_mon.stall_cycles));
      if (m_mon.accept_count != 150)
        `uvm_error("TEST", $sformatf("VP-20: accepted %0d words, expected 150", m_mon.accept_count));
      if (m_mon.consume_count != 20)
        `uvm_error("TEST", $sformatf("VP-20: consumed %0d packets, expected 20", m_mon.consume_count));
      if (m_mon.bin_bubble[0] + m_mon.bin_bubble[1] + m_mon.bin_bubble[2] == 0)
        `uvm_error("TEST", "VP-20: no output bubble observed between back-to-back packets");
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------
  // VP-20: back-to-back words — accepted words on consecutive cycles
  // (inter-word gap 0) within and across packets, plus inter-packet
  // gaps of exactly 1 and >1 cycles (SPEC-2.1/2.3/4.4/6.1).
  // ---------------------------------------------------------------
  class test_backtoback_words extends flowctl_base_test;
    `uvm_component_utils(test_backtoback_words)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = READY_HOLD1;
    endfunction
    task run_phase(uvm_phase phase);
      fc_script_seq seq;
      phase.raise_objection(this);
      new_seq(seq);
      for (int i = 0; i < 10; i++) seq.add_packet_n(4, 1 + (i % 3), 0, 0);  // gap 0 everywhere
      for (int i = 0; i < 5; i++)  seq.add_packet_n(2, 4, 0, 1);            // inter-packet gap 1
      for (int i = 0; i < 5; i++)  seq.add_packet_n(2, 5, 0, 6);            // inter-packet gap >1
      seq.start(m_seqr);
      drain();
      if (m_mon.bin_inter_gap[0] < 9)
        `uvm_error("TEST", $sformatf("VP-20: only %0d gap-0 packet boundaries, expected >= 9",
          m_mon.bin_inter_gap[0]));
      if (m_mon.bin_inter_gap[1] < 4)
        `uvm_error("TEST", $sformatf("VP-20: only %0d gap-1 packet boundaries, expected >= 4",
          m_mon.bin_inter_gap[1]));
      if (m_mon.bin_inter_gap[2] < 4)
        `uvm_error("TEST", $sformatf("VP-20: only %0d gap>1 packet boundaries, expected >= 4",
          m_mon.bin_inter_gap[2]));
      if (m_mon.bin_gap_len[0] == 0)
        `uvm_error("TEST", "VP-20: no back-to-back accepted words observed");
      if (m_mon.stall_cycles != 0)
        `uvm_error("TEST", $sformatf("VP-20: input stalled %0d cycles", m_mon.stall_cycles));
      if (m_mon.accept_count != 100)
        `uvm_error("TEST", $sformatf("VP-20: accepted %0d words, expected 100", m_mon.accept_count));
      if (m_mon.consume_count != 20)
        `uvm_error("TEST", $sformatf("VP-20: consumed %0d packets, expected 20", m_mon.consume_count));
      phase.drop_objection(this);
    endtask
  endclass

endpackage
