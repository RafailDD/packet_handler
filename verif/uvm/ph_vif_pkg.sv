// ph_vif_pkg.sv — global handle to the DUT interface, set once in tb_top
// before run_test(). Avoids uvm_config_db#(virtual packet_if), which some
// simulator versions mishandle.
package ph_vif_pkg;
  virtual packet_if vif;
endpackage
