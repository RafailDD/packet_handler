// scoreboard.sv — checks EVERY o_data/o_valid output transaction and every
// o_packetLost / o_msgLengthError pulse against the reference model
// (docs/spec.md). Never weakens a check: any mismatch is an error.
package ph_scoreboard_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import ph_items_pkg::*;
  import ph_vif_pkg::*;

  `uvm_analysis_imp_decl(_out)
  `uvm_analysis_imp_decl(_pulse)
  `uvm_analysis_imp_decl(_exp)
  `uvm_analysis_imp_decl(_xpulse)
  class scoreboard extends uvm_component;
    virtual packet_if vif;

    uvm_analysis_imp_out     #(ph_out,   scoreboard) imp_out;
    uvm_analysis_imp_pulse   #(ph_pulse, scoreboard) imp_pulse;
    uvm_analysis_imp_exp     #(ph_exp,   scoreboard) imp_exp;
    uvm_analysis_imp_xpulse  #(ph_pulse, scoreboard) imp_xpulse;

    uvm_analysis_port#(ph_cov_event) ap_cov;

    ph_exp   exp_q[$];
    ph_pulse xpulse_q[$];

    int unsigned errors;
    int unsigned out_checks;
    int unsigned pulse_checks;
    bit          drain_ok;

    `uvm_component_utils(scoreboard)

    function new(string name, uvm_component parent);
      super.new(name, parent);
      imp_out     = new("imp_out", this);
      imp_pulse   = new("imp_pulse", this);
      imp_exp     = new("imp_exp", this);
      imp_xpulse  = new("imp_xpulse", this);
      ap_cov      = new("ap_cov", this);
      errors = 0; out_checks = 0; pulse_checks = 0; drain_ok = 1'b1;
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      vif = ph_vif_pkg::vif;
      if (vif == null)
        `uvm_fatal("SB", "no vif in config_db")
    endfunction

    task run_phase(uvm_phase phase);
      // SPEC-1.2/SPEC-7.5: reset discards all buffered words, so all pending
      // expectations are dropped.
      fork
        forever begin
          @(vif.i_rst_n);
          if (vif.i_rst_n === 1'b0) begin
            exp_q.delete();
            xpulse_q.delete();
          end
        end
      join_none
      super.run_phase(phase);
    endtask

    // expected output packet from the reference model
    function void write_exp(ph_exp e);
      exp_q.push_back(e);
    endfunction

    // expected pulse from the reference model
    function void write_xpulse(ph_pulse p);
      xpulse_q.push_back(p);
    endfunction

    // actual output observation (every cycle)
    function void write_out(ph_out o);
      out_checks++;
      if (o.valid === 1'b1) begin
        if (exp_q.size() == 0) begin
          errors++;
          `uvm_error("SB", $sformatf(
            "cycle %0d: spurious o_valid=1 with o_data=%h but no packet expected",
            o.cycle, o.data))
        end else begin
          ph_exp e = exp_q[0];
          if (o.data !== e.data) begin
            errors++;
            `uvm_error("SB", $sformatf(
              "cycle %0d: o_data mismatch: got %h expected %h (stream %0d seq %0d n=%0d)",
              o.cycle, o.data, e.data, e.streamId, e.seq, e.n_words))
          end
          if (o.consumed) begin
            int unsigned lat = o.cycle - e.last_accept_cycle;
            // SPEC-6.2: latency is never shorter than 4 cycles
            if (lat < 4) begin
              errors++;
              `uvm_error("SB", $sformatf(
                "cycle %0d: latency %0d < 4 (final word accepted cycle %0d)",
                o.cycle, lat, e.last_accept_cycle))
            end
            begin
              ph_cov_event ev = ph_cov_event::type_id::create("ev");
              ev.latency = lat;
              ev.n_words = e.n_words + 2;   // consumption frees 2 header + n payload words (SPEC-2.2)
              ap_cov.write(ev);
            end
            exp_q.delete(0);
          end
        end
      end
    endfunction

    // actual pulse observation
    function void write_pulse(ph_pulse p);
      pulse_checks++;
      if (xpulse_q.size() == 0) begin
        errors++;
        `uvm_error("SB", $sformatf(
          "cycle %0d: unexpected %s pulse", p.cycle,
          p.kind == 0 ? "o_packetLost" : "o_msgLengthError"))
      end else begin
        ph_pulse e = xpulse_q[0];
        if (e.kind != p.kind || e.cycle != p.cycle) begin
          errors++;
          `uvm_error("SB", $sformatf(
            "pulse mismatch: got kind=%0d cycle=%0d, expected kind=%0d cycle=%0d",
            p.kind, p.cycle, e.kind, e.cycle))
        end else begin
          xpulse_q.delete(0);
        end
      end
    endfunction

    function void report_phase(uvm_phase phase);
      super.report_phase(phase);
      if (exp_q.size() != 0) begin
        drain_ok = 1'b0;
        errors++;
        `uvm_error("SB", $sformatf("%0d expected output packet(s) never observed", exp_q.size()))
      end
      if (xpulse_q.size() != 0) begin
        drain_ok = 1'b0;
        errors++;
        `uvm_error("SB", $sformatf("%0d expected pulse(s) never observed", xpulse_q.size()))
      end
      `uvm_info("SB", $sformatf("scoreboard done: %0d output checks, %0d pulse checks, %0d errors",
                              out_checks, pulse_checks, errors), UVM_LOW)
    endfunction
  endclass

endpackage
