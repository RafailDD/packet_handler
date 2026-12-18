// packet_if.sv — DUT interface. Carries ONLY the top-level ports of the DUT
// (SPEC-1.1). The DUT is instantiated in tb_top.sv with named port
// connections to this interface's signals; nothing else is referenced.
interface packet_if(input logic i_clk);
  logic         i_rst_n;
  logic [31:0]  i_data;
  logic         i_valid;
  logic         i_last;
  logic         o_ready;
  logic [295:0] o_data;
  logic         o_valid;
  logic         i_ready;
  logic         o_packetLost;
  logic         o_msgLengthError;
endinterface
