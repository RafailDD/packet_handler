// port_sva.sv — port-level SystemVerilog assertions for the handshake rules
// in docs/spec.md. Samples ONLY the top-level ports of the DUT (passed in as
// module ports from tb_top; no hierarchical references). Instantiated once in
// tb_top.
//
// Cycle convention (docs/spec.md): "cycle N" is the interval ending at the
// N-th rising edge of i_clk; values read right after @(posedge i_clk) are the
// values present during cycle N, i.e. exactly what the DUT samples at edge N.
module port_sva (
  input logic         i_clk,
  input logic         i_rst_n,
  input logic [31:0]  i_data,
  input logic         i_valid,
  input logic         i_last,
  input logic         o_ready,
  input logic [295:0] o_data,
  input logic         o_valid,
  input logic         i_ready,
  input logic         o_packetLost,
  input logic         o_msgLengthError
);

  // SPEC-1.2: while reset is asserted (asynchronous assertion) the outputs
  // take the reset values.
  always @(i_rst_n) begin
    #1ps;
    if (i_rst_n === 1'b0) begin
      assert (o_ready === 1'b1 && o_valid === 1'b0 && o_data === '0 &&
              o_packetLost === 1'b0 && o_msgLengthError === 1'b0)
        else $error("SVA SPEC-1.2: reset values violated while i_rst_n=0");
    end
  end

  // SPEC-1.2: from the moment reset is released (asynchronous deassertion)
  // until new input arrives, outputs keep the reset values.
  always @(i_rst_n) begin
    #1ps;
    if (i_rst_n === 1'b1) begin
      assert (o_ready === 1'b1 && o_valid === 1'b0 && o_data === '0 &&
              o_packetLost === 1'b0 && o_msgLengthError === 1'b0)
        else $error("SVA SPEC-1.2: reset values violated at reset release");
    end
  end

  // SPEC-5.1: o_packetLost is a one-cycle pulse.
  a_lost_one_cycle: assert property (
    @(posedge i_clk) disable iff (!i_rst_n)
    o_packetLost |=> !o_packetLost
  ) else $error("SVA SPEC-5.1: o_packetLost high for more than one cycle");

  // SPEC-7.1: o_msgLengthError is a one-cycle pulse.
  a_len_one_cycle: assert property (
    @(posedge i_clk) disable iff (!i_rst_n)
    o_msgLengthError |=> !o_msgLengthError
  ) else $error("SVA SPEC-7.1: o_msgLengthError high for more than one cycle");

  // SPEC-4.4: while i_ready = 0, o_valid and o_data hold stable.
  a_out_stable_under_stall: assert property (
    @(posedge i_clk) disable iff (!i_rst_n)
    (o_valid && !i_ready) |=> (o_valid && (o_data === $past(o_data)))
  ) else $error("SVA SPEC-4.4: o_valid/o_data changed while i_ready=0");

  // SPEC-4.4: after a consumed output word, o_valid = 0 for at least one
  // cycle (no back-to-back o_valid cycles).
  a_out_bubble: assert property (
    @(posedge i_clk) disable iff (!i_rst_n)
    (o_valid && i_ready) |=> !o_valid
  ) else $error("SVA SPEC-4.4: back-to-back o_valid cycles");

  // SPEC-4.4: o_data retains its value while o_valid = 0; it only changes
  // in a cycle where o_valid = 1.
  a_data_changes_only_with_valid: assert property (
    @(posedge i_clk) disable iff (!i_rst_n)
    (o_data !== $past(o_data)) |-> o_valid
  ) else $error("SVA SPEC-4.4: o_data changed while o_valid=0");

  // SPEC-2.1: o_ready never depends on i_valid/i_data/i_last. Per SPEC-2.1/
  // SPEC-2.2 it is a function of only (a) how many accepted words are still
  // unconsumed and (b) whether a packet is presented at the output (o_valid).
  // (a) changes only when a word is accepted (i_valid & o_ready) or an output
  // word is consumed (o_valid & i_ready); (b) changes only when o_valid
  // changes. Hence o_ready must be stable across an edge at which neither
  // event happened and o_valid held its value.
  a_ready_fill_only: assert property (
    @(posedge i_clk) disable iff (!i_rst_n)
    (!(i_valid && o_ready) && !(o_valid && i_ready))
    |=> ((o_valid === $past(o_valid)) |-> (o_ready === $past(o_ready)))
  ) else $error("SVA SPEC-2.1: o_ready changed without an unconsumed-count or presentation change");

endmodule
