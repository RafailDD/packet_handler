// cov_probe.sv — tiny probe: does the pinned Verilator support covergroups?
// Run via `make -C verif/uvm cov-probe`.
module cov_probe;
  logic clk = 0;
  logic [3:0] x = 0;
  covergroup cg @(posedge clk);
    cp : coverpoint x { bins b0 = {0}; bins b1 = {[1:15]}; }
  endgroup
  cg cg_inst;
  initial begin
    cg_inst = new();
    x = 0; #1 clk = 1; #1 clk = 0; x = 5; #1 clk = 1; #1 clk = 0;
    $display("PROBE_DONE");
    $finish;
  end
endmodule
