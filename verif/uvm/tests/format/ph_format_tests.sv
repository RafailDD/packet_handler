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
