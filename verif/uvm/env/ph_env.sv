// ph_env.sv — UVM environment: transmitter agent (active), receiver agent
// (active i_ready driver + passive output monitor), status monitor,
// reference model, scoreboard, coverage collector.
package ph_env_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import ph_items_pkg::*;
  import ph_tx_agent_pkg::*;
  import ph_rx_agent_pkg::*;
  import ph_status_pkg::*;
  import ph_refmodel_pkg::*;
  import ph_scoreboard_pkg::*;
  import ph_cov_pkg::*;

  class ph_env extends uvm_env;
    tx_agent       m_tx;
    rx_agent       m_rx;
    status_monitor m_status;
    refmodel       m_ref;
    scoreboard     m_sb;
    cov_collector  m_cov;

    `uvm_component_utils(ph_env)

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      m_tx     = tx_agent::type_id::create("m_tx", this);
      m_rx     = rx_agent::type_id::create("m_rx", this);
      m_status = status_monitor::type_id::create("m_status", this);
      m_ref    = refmodel::type_id::create("m_ref", this);
      m_sb     = scoreboard::type_id::create("m_sb", this);
      m_cov    = cov_collector::type_id::create("m_cov", this);
    endfunction

    function void connect_phase(uvm_phase phase);
      super.connect_phase(phase);
      // input monitor -> reference model + coverage
      m_tx.mon.ap.connect(m_ref.analysis_export);
      m_tx.mon.ap.connect(m_cov.imp_word);
      // output monitor -> scoreboard + coverage
      m_rx.mon.ap.connect(m_sb.imp_out);
      m_rx.mon.ap.connect(m_cov.imp_out);
      // status monitor -> scoreboard + coverage
      m_status.ap.connect(m_sb.imp_pulse);
      m_status.ap.connect(m_cov.imp_pul);
      // reference model -> scoreboard
      m_ref.ap_exp.connect(m_sb.imp_exp);
      m_ref.ap_xpulse.connect(m_sb.imp_xpulse);
      // scoreboard -> coverage (latency / fill events)
      m_sb.ap_cov.connect(m_cov.imp_ev);
    endfunction
  endclass

endpackage
