// flowctl_item.sv — scripted stimulus item for the flow-control feature
// group (vplan VP-03/04/05/10/15/19/20). A script is a word stream
// (i_data/i_last with an exact i_valid gap after each word, SPEC-2.1/2.3)
// plus an independent i_ready script whose pattern changes are triggered by
// cycle counts or by observed port events. All semantics come from
// docs/spec.md only; the DUT is touched exclusively through its top-level
// ports.
package ph_flowctl_item_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  // i_ready script trigger kinds (executed by the flowctl driver on an
  // independent timeline that starts together with the word stream).
  typedef enum int unsigned {
    FC_RT_NOW     = 0,  // poke at #1 after the first posedge of the script
    FC_RT_CYCLES  = 1,  // wait aux posedges, then poke
    FC_RT_FULL    = 2,  // wait for a posedge sampling o_ready==0, then poke
    FC_RT_CONSUME = 3,  // wait for a posedge sampling o_valid&&i_ready, then poke
    FC_RT_OVALID  = 4,  // wait for a posedge sampling o_valid==1, then poke
    FC_RT_ACCEPTS = 5,  // wait for aux total accepted words since script start, then poke
    FC_RT_WAIT    = 6   // wait aux posedges, no poke
  } fc_rt_kind_e;

  // Global mirror of the i_ready pattern currently in force, maintained by
  // the flowctl driver (READY pokes) and initialised by the test, so the
  // flow-control coverage collector can bin pattern x fill-level crosses
  // (vplan VP-19) without hierarchical references.
  int unsigned g_ready_pattern = 0;

  class flowctl_item extends uvm_sequence_item;
    // word stream: words[i] is offered with i_last=lasts[i]; after it is
    // accepted the driver keeps i_valid low for gaps[i] cycles (SPEC-2.3).
    bit [31:0]   words[$];
    bit          lasts[$];
    int unsigned gaps[$];
    // i_ready script (independent timeline).
    int unsigned rkind[$];   // fc_rt_kind_e
    int unsigned raux[$];
    int unsigned rpat[$];     // ph_rx_agent_pkg::ready_pattern_e value

    `uvm_object_utils_begin(flowctl_item)
    `uvm_object_utils_end

    function new(string name = "flowctl_item");
      super.new(name);
    endfunction

    function void do_copy(uvm_object rhs);
      flowctl_item other;
      super.do_copy(rhs);
      if (!$cast(other, rhs)) return;
      words = other.words;
      lasts = other.lasts;
      gaps  = other.gaps;
      rkind = other.rkind;
      raux  = other.raux;
      rpat  = other.rpat;
    endfunction
  endclass

endpackage
