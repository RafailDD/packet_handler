// flowctl_driver.sv — scripted stimulus driver + sequencer for the
// flow-control feature group. The driver executes a flowctl_item as two
// concurrent threads:
//   - word thread: offers each word (i_data/i_last/i_valid) and holds it
//     stable until accepted (i_valid && o_ready at a rising edge, SPEC-2.1),
//     honouring back-pressure (SPEC-2.2: never withdraws or changes an
//     offered word while o_ready=0) and inserting the scripted i_valid gaps
//     (SPEC-2.3);
//   - ready thread: executes the i_ready script by poking the pattern of the
//     environment's ready driver at #1 after a posedge (race-free), so
//     i_ready waveforms are scripted at cycle granularity.
// The DUT is touched exclusively through the top-level ports of packet_if.
package ph_flowctl_driver_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import ph_flowctl_item_pkg::*;
  import ph_vif_pkg::*;
  import ph_rx_agent_pkg::*;

  class flowctl_driver extends uvm_driver#(flowctl_item);
    virtual packet_if vif;
    // Handle to the environment's i_ready driver; READY script steps poke
    // its pattern member (the only i_ready driver in the environment).
    rx_ready_driver ready_drv;

    `uvm_component_utils_begin(flowctl_driver)
    `uvm_component_utils_end

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      vif = ph_vif_pkg::vif;
      if (vif == null)
        `uvm_fatal("FCDRV", "no vif")
    endfunction

    // ---- word thread ---------------------------------------------------
    task drive_words(flowctl_item it);
      int unsigned n = it.words.size();
      @(posedge vif.i_clk);                       // align to a clock edge
      for (int unsigned i = 0; i < n; i++) begin
        #1;
        vif.i_data  = it.words[i];
        vif.i_last  = it.lasts[i];
        vif.i_valid = 1'b1;
        // hold the word stable until accepted at a rising edge (pre-edge
        // values are what the DUT sampled at this edge, SPEC-2.1)
        do @(posedge vif.i_clk);
        while (!(vif.i_valid === 1'b1 && vif.o_ready === 1'b1));
        if (it.gaps[i] > 0) begin                  // scripted i_valid gap (SPEC-2.3)
          #1;
          vif.i_valid = 1'b0;
          vif.i_last  = 1'b0;
          repeat (it.gaps[i]) @(posedge vif.i_clk);
        end
      end
      #1;
      vif.i_valid = 1'b0;
      vif.i_last  = 1'b0;
    endtask

    // ---- ready thread --------------------------------------------------
    task tick(inout int unsigned accept_total);
      @(posedge vif.i_clk);
      if (vif.i_rst_n === 1'b1 && vif.i_valid === 1'b1 && vif.o_ready === 1'b1)
        accept_total++;
    endtask

    task drive_ready(flowctl_item it);
      int unsigned c;
      int unsigned full_wait;
      c = 0;
      for (int unsigned s = 0; s < it.rkind.size(); s++) begin
        case (it.rkind[s])
          FC_RT_NOW:     tick(c);
          FC_RT_CYCLES:  repeat (it.raux[s]) tick(c);
          FC_RT_FULL: begin
            full_wait = 0;
            do begin
              tick(c);
              full_wait++;
              if (full_wait == 1000) begin
                `uvm_error("FCDRV", "timed out after 1000 cycles waiting for o_ready=0 (SPEC-2.2)")
                break;
              end
            end while (vif.o_ready !== 1'b0);
          end
          FC_RT_CONSUME: do tick(c);
                         while (!(vif.o_valid === 1'b1 && vif.i_ready === 1'b1));
          FC_RT_OVALID:  do tick(c); while (vif.o_valid !== 1'b1);
          FC_RT_ACCEPTS: while (c < it.raux[s]) tick(c);
          FC_RT_WAIT:    repeat (it.raux[s]) tick(c);
          default:       `uvm_error("FCDRV", $sformatf("bad ready trigger kind %0d", it.rkind[s]))
        endcase
        if (it.rkind[s] != FC_RT_WAIT) begin
          #1;                                        // poke off-edge: race-free
          if (ready_drv == null)
            `uvm_fatal("FCDRV", "READY step but no ready_drv handle assigned")
          ready_drv.pattern = ready_pattern_e'(it.rpat[s]);
          g_ready_pattern   = it.rpat[s];
        end
      end
    endtask

    task run_phase(uvm_phase phase);
      flowctl_item req;
      wait (vif.i_rst_n === 1'b1);
      forever begin
        seq_item_port.get_next_item(req);
        fork
          drive_words(req);
          drive_ready(req);
        join
        seq_item_port.item_done();
      end
    endtask
  endclass

  class flowctl_sequencer extends uvm_sequencer#(flowctl_item);
    `uvm_component_utils(flowctl_sequencer)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
  endclass

endpackage
