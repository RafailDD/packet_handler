// status_monitor.sv — passive monitor for the status outputs o_packetLost
// and o_msgLengthError. Publishes one ph_pulse per asserted output per
// cycle (SPEC-5.1, SPEC-7.1).
package ph_status_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import ph_items_pkg::*;
  import ph_vif_pkg::*;

  class status_monitor extends uvm_monitor;
    virtual packet_if vif;
    uvm_analysis_port#(ph_pulse) ap;
    int unsigned cycle;

    `uvm_component_utils(status_monitor)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ap = new("ap", this);
      cycle = 0;
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      vif = ph_vif_pkg::vif;
      if (vif == null)
        `uvm_fatal("STATUS", "no vif in config_db")
    endfunction

    task run_phase(uvm_phase phase);
      ph_pulse p;
      forever begin
        @(posedge vif.i_clk);
        cycle++;
        if (vif.i_rst_n === 1'b1) begin
          if (vif.o_packetLost === 1'b1) begin
            p = ph_pulse::type_id::create("p");
            p.kind = 0; p.cycle = cycle;
            ap.write(p);
          end
          if (vif.o_msgLengthError === 1'b1) begin
            p = ph_pulse::type_id::create("p");
            p.kind = 1; p.cycle = cycle;
            ap.write(p);
          end
        end
      end
    endtask
  endclass

endpackage
