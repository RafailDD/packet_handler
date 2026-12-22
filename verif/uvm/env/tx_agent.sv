// tx_agent.sv — active transmitter agent: sequencer + driver (drives i_data /
// i_valid / i_last with configurable i_valid gaps, SPEC-2.3) + input monitor
// (publishes every accepted word, SPEC-2.1).
package ph_tx_agent_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import ph_items_pkg::*;
  import ph_vif_pkg::*;
  import ph_rand_pkg::*;
  import ph_vif_pkg::*;

  // ---------------------------------------------------------------
  // tx_driver
  // ---------------------------------------------------------------
  class tx_driver extends uvm_driver#(ph_pkt);
    virtual packet_if vif;
    ph_rand rng;

    `uvm_component_utils_begin(tx_driver)
    `uvm_component_utils_end

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      vif = ph_vif_pkg::vif;
      if (vif == null)
        `uvm_fatal("TXDRV", "no vif in config_db")
      rng = new(32'hA5A5_0001);
    endfunction

    // Encode a packet into 32-bit words per SPEC-3.1/SPEC-3.2.
    function void build_words(ph_pkt p, output bit [31:0] words[$]);
      int unsigned n;
      bit [31:0] w;
      words.delete();
      n = (p.payload_len + 3) / 4;                 // SPEC-3.4
      // word 0: msgLength LE at [31:16] (LSB at [31:24]), streamId LE at [15:0]
      words.push_back({p.msgLength[7:0], p.msgLength[15:8],
                       p.streamId[7:0],  p.streamId[15:8]});
      // word 1: seqNumber LE, byte 0 (LSB) at [31:24] ... byte 3 at [7:0]
      words.push_back({p.seq[7:0], p.seq[15:8], p.seq[23:16], p.seq[31:24]});
      // payload words, MSB-first bytes inside each word (SPEC-3.1); the
      // unused LOW bytes of the final word are padding (SPEC-3.4)
      for (int unsigned j = 0; j < n; j++) begin
        w = 32'h0;
        for (int b = 0; b < 4; b++) begin
          int unsigned k = 4*j + b;
          bit [7:0] byteval;
          if (k < p.payload_len)
            byteval = p.payload[k];
          else if (p.use_fixed_pad)
            byteval = p.fixed_pad;               // directed recognisable padding
          else
            byteval = rng.next()[7:0];             // padding: unconstrained (SPEC-4.3)
          w = (w << 8) | byteval;                    // first byte ends up at [31:24]
        end
        words.push_back(w);
      end
    endfunction

    task run_phase(uvm_phase phase);
      bit [31:0] words[$];
      wait (vif.i_rst_n === 1'b1);
      forever begin
        seq_item_port.get_next_item(req);
        build_words(req, words);
        for (int i = 0; i < words.size(); i++) begin
          vif.i_data  <= words[i];
          vif.i_last  <= (i == words.size()-1);
          vif.i_valid <= 1'b1;
          // wait until accepted: values read right after the edge are the
          // pre-edge values, i.e. what the DUT sampled at this edge
          do @(posedge vif.i_clk);
          while (!(vif.i_valid === 1'b1 && vif.o_ready === 1'b1));
          // configurable i_valid gap after this word (SPEC-2.3), never
          // after the final word of the packet
          if (i < words.size()-1 && req.gap_prob > 0 && rng.chance(req.gap_prob)) begin
            int unsigned g = rng.range(1, req.gap_max);
            vif.i_valid <= 1'b0;
            repeat (g) @(posedge vif.i_clk);
          end
        end
        vif.i_valid <= 1'b0;
        vif.i_last  <= 1'b0;
        seq_item_port.item_done();
      end
    endtask

  endclass

  // ---------------------------------------------------------------
  // tx_monitor — input monitor: records every accepted word.
  // ---------------------------------------------------------------
  class tx_monitor extends uvm_monitor;
    virtual packet_if vif;
    uvm_analysis_port#(ph_word) ap;
    int unsigned cycle;
    int unsigned pkt_idx;

    `uvm_component_utils_begin(tx_monitor)
    `uvm_component_utils_end

    function new(string name, uvm_component parent);
      super.new(name, parent);
      ap = new("ap", this);
      cycle = 0;
      pkt_idx = 0;
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      vif = ph_vif_pkg::vif;
      if (vif == null)
        `uvm_fatal("TXMON", "no vif in config_db")
    endfunction

    task run_phase(uvm_phase phase);
      ph_word w;
      forever begin
        @(posedge vif.i_clk);
        cycle++;
        if (vif.i_rst_n === 1'b1 && vif.i_valid === 1'b1 && vif.o_ready === 1'b1) begin
          w = ph_word::type_id::create("w");
          w.data      = vif.i_data;
          w.last_     = vif.i_last;
          w.cycle     = cycle;
          w.pkt_index = pkt_idx;
          pkt_idx     = vif.i_last ? 0 : pkt_idx + 1;
          ap.write(w);
        end
        if (vif.i_rst_n === 1'b0)
          pkt_idx = 0;
      end
    endtask
  endclass

  // ---------------------------------------------------------------
  class tx_sequencer extends uvm_sequencer#(ph_pkt);
    `uvm_component_utils(tx_sequencer)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
  endclass

  // ---------------------------------------------------------------
  class tx_agent extends uvm_agent;
    tx_sequencer  sequencer;
    tx_driver     driver;
    tx_monitor    mon;
    `uvm_component_utils_begin(tx_agent)
      `uvm_field_object(sequencer, UVM_ALL_ON | UVM_NOCOMPARE)
      `uvm_field_object(driver, UVM_ALL_ON | UVM_NOCOMPARE)
      `uvm_field_object(mon, UVM_ALL_ON | UVM_NOCOMPARE)
    `uvm_component_utils_end
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      mon = tx_monitor::type_id::create("mon", this);
      if (is_active == UVM_ACTIVE) begin
        driver = tx_driver::type_id::create("driver", this);
        sequencer = tx_sequencer::type_id::create("sequencer", this);
      end
    endfunction
    function void connect_phase(uvm_phase phase);
      super.connect_phase(phase);
      if (is_active == UVM_ACTIVE)
        driver.seq_item_port.connect(sequencer.seq_item_export);
    endfunction
  endclass

endpackage
