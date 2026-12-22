package ph_format_tests_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import ph_tests_pkg::*;
  import ph_format_seqs_pkg::*;
  import ph_format_cov_pkg::*;
  import ph_rx_agent_pkg::*;

  class fmt_base_test extends ph_base_test;
    fmt_cov_collector fmt_cov;

    `uvm_component_utils(fmt_base_test)

    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = 0;
      reset_phase_sel = 0;
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      fmt_cov = fmt_cov_collector::type_id::create("fmt_cov", this);
    endfunction

    task automatic wait_cycles(input int unsigned cycles);
      repeat (cycles) @(env.m_tx.mon.vif.i_clk);
    endtask

    task automatic reset_after_traffic();
      @(negedge env.m_tx.mon.vif.i_clk);
      env.m_tx.mon.vif.i_rst_n = 1'b0;
      repeat (2) @(posedge env.m_tx.mon.vif.i_clk);
      @(negedge env.m_tx.mon.vif.i_clk);
      env.m_tx.mon.vif.i_rst_n = 1'b1;
      repeat (2) @(posedge env.m_tx.mon.vif.i_clk);
    endtask
  endclass

  class fmt_lengths_test extends fmt_base_test;
    `uvm_component_utils(fmt_lengths_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    task run_phase(uvm_phase phase);
      fmt_lengths_seq seq;
      phase.raise_objection(this);
      seq = fmt_lengths_seq::type_id::create("seq");
      seq.start(env.m_tx.sequencer);
      wait_cycles(1500);
      phase.drop_objection(this);
    endtask
  endclass

  class fmt_streams_test extends fmt_base_test;
    `uvm_component_utils(fmt_streams_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    task run_phase(uvm_phase phase);
      fmt_streams_seq seq;
      fmt_first_packets_seq first_seq;
      phase.raise_objection(this);
      seq = fmt_streams_seq::type_id::create("seq");
      seq.start(env.m_tx.sequencer);
      wait_cycles(2500);
      reset_after_traffic();
      first_seq = fmt_first_packets_seq::type_id::create("first_seq");
      first_seq.start(env.m_tx.sequencer);
      wait_cycles(1500);
      phase.drop_objection(this);
    endtask
  endclass

  class fmt_packetlost_test extends fmt_base_test;
    `uvm_component_utils(fmt_packetlost_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = 0;
    endfunction

    task run_phase(uvm_phase phase);
      fmt_packetlost_seq seq;
      phase.raise_objection(this);
      seq = fmt_packetlost_seq::type_id::create("seq");
      seq.start(env.m_tx.sequencer);
      wait_cycles(1500);
      phase.drop_objection(this);
    endtask
  endclass

  class fmt_packetlost_stall_test extends fmt_base_test;
    `uvm_component_utils(fmt_packetlost_stall_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = 1;
    endfunction

    task run_phase(uvm_phase phase);
      fmt_packetlost_seq seq;
      phase.raise_objection(this);
      seq = fmt_packetlost_seq::type_id::create("seq");
      seq.start(env.m_tx.sequencer);
      @(negedge env.m_tx.mon.vif.i_clk);
      env.m_rx.ready_drv.pattern = READY_HOLD1;
      wait_cycles(2500);
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------
  // VP-08/VP-09 directed L=37 test (SPEC-4.2/4.3 decision C): one legal
  // 37-byte payload packet in which every payload byte is different
  // (byte k = k+1) and the final word's 3 padding bytes carry the
  // recognisable value 0xA5. Checks on the consumed o_data:
  //   - all 37 payload bytes appear, packed MSB-first: byte k at
  //     o_data[295-8k -: 8] (first byte at [295:288], last at [7:0]);
  //   - no padding byte (0xA5) appears anywhere on o_data.
  // The scoreboard independently checks the same transaction cycle-exact
  // against the reference model.
  // ---------------------------------------------------------------
  class test_payload_len_37 extends fmt_base_test;
    `uvm_component_utils(test_payload_len_37)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = 0;   // i_ready held 1
    endfunction

    task run_phase(uvm_phase phase);
      fmt_len37_seq seq;
      bit [295:0] expected;
      bit [295:0] got;
      bit captured;
      int unsigned waited;
      int unsigned pad_hits;
      phase.raise_objection(this);
      expected = '0;
      for (int unsigned k = 0; k < 37; k++)
        expected[295 - 8*k -: 8] = fmt_len37_payload(k);
      seq = fmt_len37_seq::type_id::create("seq");
      seq.start(env.m_tx.sequencer);
      captured = 0;
      got = '0;
      waited = 0;
      while (waited < 200 && !captured) begin
        @(posedge env.m_tx.mon.vif.i_clk);
        waited++;
        if (env.m_tx.mon.vif.o_valid === 1'b1 && env.m_tx.mon.vif.i_ready === 1'b1) begin
          captured = 1'b1;
          got = env.m_tx.mon.vif.o_data;
        end
      end
      if (!captured) begin
        `uvm_error("LEN37", "no o_valid&&i_ready output observed for the L=37 packet within 200 cycles")
      end else begin
        if (got !== expected)
          `uvm_error("LEN37", $sformatf("SPEC-4.2 L=37 placement mismatch: got %h expected %h", got, expected))
        if (got[295:288] !== fmt_len37_payload(0))
          `uvm_error("LEN37", $sformatf("SPEC-4.2: first payload byte at o_data[295:288] is %h, expected %h",
                     got[295:288], fmt_len37_payload(0)))
        if (got[7:0] !== fmt_len37_payload(36))
          `uvm_error("LEN37", $sformatf("SPEC-4.2: last payload byte at o_data[7:0] is %h, expected %h",
                     got[7:0], fmt_len37_payload(36)))
        pad_hits = 0;
        for (int unsigned k = 0; k < 37; k++)
          if (got[295 - 8*k -: 8] === FMT_LEN37_PAD)
            pad_hits++;
        if (pad_hits != 0)
          `uvm_error("LEN37", $sformatf("SPEC-4.3: %0d padding byte(s) 0x%h appeared on o_data for L=37; padding must not appear",
                     pad_hits, FMT_LEN37_PAD))
      end
      wait_cycles(50);
      phase.drop_objection(this);
    endtask
  endclass

  class fmt_random_test extends fmt_base_test;
    int unsigned num_packets;

    `uvm_component_utils(fmt_random_test)

    function new(string name, uvm_component parent);
      super.new(name, parent);
      num_packets = 200;
      ready_pattern_sel = 3;
    endfunction

    function void build_phase(uvm_phase phase);
      int unsigned s;
      super.build_phase(phase);
      if ($value$plusargs("NUM_PACKETS=%d", s) && s > 0)
        num_packets = s;
    endfunction

    task run_phase(uvm_phase phase);
      fmt_random_seq seq;
      phase.raise_objection(this);
      seq = fmt_random_seq::type_id::create("seq");
      seq.num_packets = num_packets;
      seq.seed = seed;
      seq.start(env.m_tx.sequencer);
      wait_cycles(5000);
      phase.drop_objection(this);
    endtask
  endclass

endpackage
