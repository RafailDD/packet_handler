// tb_top.sv — top level of the UVM testbench. The DUT is instantiated here and
// connected ONLY through its top-level ports (named port connections); no
// hierarchical references into the DUT are used anywhere under verif/.
`timescale 1ns/1ps

module tb_top;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import ph_tests_pkg::*;
  import ph_vif_pkg::*;

  logic clk;

  initial begin
    clk = 1'b0;
    forever #5 clk = ~clk;   // 100 MHz
  end

  packet_if vif(clk);

  // DUT instance — black box, top-level ports only.
  packet_handler dut (
    .i_clk            (clk),
    .i_rst_n          (vif.i_rst_n),
    .i_data           (vif.i_data),
    .i_valid          (vif.i_valid),
    .i_last           (vif.i_last),
    .o_ready          (vif.o_ready),
    .o_data           (vif.o_data),
    .o_valid          (vif.o_valid),
    .i_ready          (vif.i_ready),
    .o_packetLost     (vif.o_packetLost),
    .o_msgLengthError (vif.o_msgLengthError)
  );

  // Port-level SVA — bound to the top-level ports only.
  port_sva sva_inst (
    .i_clk            (clk),
    .i_rst_n          (vif.i_rst_n),
    .i_data           (vif.i_data),
    .i_valid          (vif.i_valid),
    .i_last           (vif.i_last),
    .o_ready          (vif.o_ready),
    .o_data           (vif.o_data),
    .o_valid          (vif.o_valid),
    .i_ready          (vif.i_ready),
    .o_packetLost     (vif.o_packetLost),
    .o_msgLengthError (vif.o_msgLengthError)
  );

  // reset generation: asserted from time 0, released after a few cycles
  initial begin
    vif.i_rst_n = 1'b0;
    vif.i_data  = 32'h0;
    vif.i_valid = 1'b0;
    vif.i_last  = 1'b0;
    vif.i_ready = 1'b1;
    repeat (5) @(posedge clk);
    vif.i_rst_n = 1'b1;
  end

  initial begin
    string testname;
    ph_vif_pkg::vif = vif;
    if (!$value$plusargs("UVM_TESTNAME=%s", testname))
      testname = "base_test";
    run_test(testname);
  end

  // watchdog
  initial begin
    longint unsigned timeout_ns;
    if (!$value$plusargs("TIMEOUT_NS=%d", timeout_ns))
      timeout_ns = 20_000_000;
    #timeout_ns;
    $display("TEST FAIL (watchdog timeout)");
    $finish;
  end

endmodule
