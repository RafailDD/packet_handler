// rx_agent.sv — active receiver agent: drives i_ready with configurable
// patterns (held-1, held-0, toggling, random) + passive output monitor that
// samples o_valid/o_data every cycle (SPEC-4.4).
package ph_rx_agent_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import ph_items_pkg::*;
  import ph_vif_pkg::*;
  import ph_rand_pkg::*;
  import ph_vif_pkg::*;

  // ready patterns (vplan VP-10/VP-19)
  typedef enum int {READY_HOLD1 = 0, READY_HOLD0 = 1, READY_TOGGLE = 2, READY_RANDOM = 3} ready_pattern_e;

  // ---------------------------------------------------------------
  // rx_ready_driver — drives i_ready.
  // ---------------------------------------------------------------
  class rx_ready_driver extends uvm_component;
    virtual packet_if vif;
    ready_pattern_e pattern;
    ph_rand rng;
    bit toggle_state;

    `uvm_component_utils_begin(rx_ready_driver)
      `uvm_field_enum(ready_pattern_e, pattern, UVM_ALL_ON)
    `uvm_component_utils_end

    function new(string name, uvm_component parent);
      super.new(name, parent);
      rng = new(32'h5A5A_0002);
      toggle_state = 1'b0;
    endfunction

    function void build_phase(uvm_phase phase);
      int p;
      super.build_phase(phase);
      vif = ph_vif_pkg::vif;
      if (vif == null)
        `uvm_fatal("RXDRV", "no vif in config_db")
      if (uvm_config_db#(int)::get(this, "", "ready_pattern", p))
        pattern = ready_pattern_e'(p);
      else
        pattern = READY_HOLD1;
      if (uvm_config_db#(int)::get(this, "", "seed", p))
        rng = new(p + 32'h1000);
    endfunction

    task run_phase(uvm_phase phase);
      forever begin
        @(posedge vif.i_clk);
        case (pattern)
          READY_HOLD1:  vif.i_ready <= 1'b1;
          READY_HOLD0:  vif.i_ready <= 1'b0;
          READY_TOGGLE: begin
            toggle_state = ~toggle_state;
            vif.i_ready <= toggle_state;
          end
          READY_RANDOM: vif.i_ready <= rng.chance(70) ? 1'b1 : 1'b0;
        endcase
      end
    endtask
  endclass

  // ---------------------------------------------------------------
  // rx_out_monitor — passive output monitor: publishes one ph_out per cycle.
  // ---------------------------------------------------------------
  class rx_out_monitor extends uvm_monitor;
    virtual packet_if vif;
    uvm_analysis_port#(ph_out) ap;
    int unsigned cycle;

    `uvm_component_utils_begin(rx_out_monitor)
    `uvm_component_utils_end

    function new(string name, uvm_component parent);
      super.new(name, parent);
      ap = new("ap", this);
      cycle = 0;
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      vif = ph_vif_pkg::vif;
      if (vif == null)
        `uvm_fatal("RXMON", "no vif in config_db")
    endfunction

    task run_phase(uvm_phase phase);
      ph_out o;
      forever begin
        @(posedge vif.i_clk);
        cycle++;
        o = ph_out::type_id::create("o");
        o.valid    = vif.o_valid;
        o.consumed = (vif.o_valid === 1'b1 && vif.i_ready === 1'b1);
        o.data     = vif.o_data;
        o.cycle    = cycle;
        ap.write(o);
      end
    endtask
  endclass

  // ---------------------------------------------------------------
  class rx_agent extends uvm_agent;
    rx_ready_driver  ready_drv;
    rx_out_monitor   mon;
    `uvm_component_utils_begin(rx_agent)
      `uvm_field_object(ready_drv, UVM_ALL_ON | UVM_NOCOMPARE)
      `uvm_field_object(mon, UVM_ALL_ON | UVM_NOCOMPARE)
    `uvm_component_utils_end
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      mon = rx_out_monitor::type_id::create("mon", this);
      ready_drv = rx_ready_driver::type_id::create("ready_drv", this);
    endfunction
  endclass

endpackage
