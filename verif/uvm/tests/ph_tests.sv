// ph_tests.sv — base test, smoke test, random test. Each ends by printing
// "TEST PASS" / "TEST FAIL" (parsed by the regression script).
package ph_tests_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import ph_items_pkg::*;
  import ph_env_pkg::*;
  import ph_seqs_pkg::*;

  class ph_base_test extends uvm_test;
    ph_env env;
    int unsigned seed;
    int ready_pattern_sel;  // set by subclass constructors, used in build_phase
    int reset_phase_sel;
    `uvm_component_utils(ph_base_test)

    function new(string name, uvm_component parent);
      super.new(name, parent);
      seed = 1;
      ready_pattern_sel = 0;
      reset_phase_sel = 0;
    endfunction

    function void build_phase(uvm_phase phase);
      int s;
      super.build_phase(phase);
      if ($value$plusargs("SEED=%d", s)) seed = s;
      uvm_config_db#(int)::set(this, "*", "seed", seed);
      uvm_config_db#(int)::set(this, "*", "ready_pattern", ready_pattern_sel);
      uvm_config_db#(int)::set(this, "*", "reset_phase", reset_phase_sel);
      env = ph_env::type_id::create("env", this);
    endfunction

    function void report_phase(uvm_phase phase);
      int unsigned errs;
      super.report_phase(phase);
      errs = uvm_root::get().get_report_server().get_severity_count(UVM_ERROR);
      if (errs == 0 && env.m_sb.errors == 0 && env.m_sb.drain_ok)
        $display("TEST PASS");
      else
        $display("TEST FAIL (uvm errors=%0d, scoreboard errors=%0d, drain_ok=%0b)",
                 errs, env.m_sb.errors, env.m_sb.drain_ok);
    endfunction
  endclass

  // ---------------------------------------------------------------
  class smoke_test extends ph_base_test;
    `uvm_component_utils(smoke_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = 2; // toggle
      reset_phase_sel = 3;   // all phases (directed)
    endfunction
    task run_phase(uvm_phase phase);
      smoke_seq seq;
      phase.raise_objection(this);
      seq = smoke_seq::type_id::create("seq");
      seq.start(env.m_tx.sequencer);
      // let the output side drain
      repeat (200) @(env.m_tx.mon.vif.i_clk);
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------
  class base_test extends ph_base_test;
    `uvm_component_utils(base_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_phase(uvm_phase phase);
      base_seq seq;
      phase.raise_objection(this);
      seq = base_seq::type_id::create("seq");
      seq.start(env.m_tx.sequencer);
      repeat (100) @(env.m_tx.mon.vif.i_clk);
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------
  class random_test extends ph_base_test;
    int unsigned num_packets;
    `uvm_component_utils(random_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      num_packets = 300;
      ready_pattern_sel = 3; // random
      reset_phase_sel = 3;
    endfunction
    function void build_phase(uvm_phase phase);
      int s;
      super.build_phase(phase);
      if ($value$plusargs("NUM_PACKETS=%d", s) && s > 0) num_packets = s;
    endfunction
    task run_phase(uvm_phase phase);
      random_seq seq;
      phase.raise_objection(this);
      seq = random_seq::type_id::create("seq");
      seq.num_packets = num_packets;
      seq.seed = seed;
      seq.start(env.m_tx.sequencer);
      repeat (500) @(env.m_tx.mon.vif.i_clk);
      phase.drop_objection(this);
    endtask
  endclass

endpackage
