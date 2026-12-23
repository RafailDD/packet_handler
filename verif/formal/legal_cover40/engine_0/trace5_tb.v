`ifndef VERILATOR
module testbench;
  reg [4095:0] vcdfile;
  reg clock;
`else
module testbench(input clock, output reg genclock);
  initial genclock = 1;
`endif
  reg genclock = 1;
  reg [31:0] cycle = 0;
  reg [31:0] PI_i_data;
  reg [0:0] PI_i_last;
  reg [0:0] PI_i_rst_n;
  reg [0:0] PI_i_valid;
  reg [0:0] PI_i_clk;
  reg [4:0] PI_i_watch_stream;
  reg [5:0] PI_i_watch_len;
  reg [0:0] PI_i_ready;
  ph_wrapper UUT (
    .i_data(PI_i_data),
    .i_last(PI_i_last),
    .i_rst_n(PI_i_rst_n),
    .i_valid(PI_i_valid),
    .i_clk(PI_i_clk),
    .i_watch_stream(PI_i_watch_stream),
    .i_watch_len(PI_i_watch_len),
    .i_ready(PI_i_ready)
  );
`ifndef VERILATOR
  initial begin
    if ($value$plusargs("vcd=%s", vcdfile)) begin
      $dumpfile(vcdfile);
      $dumpvars(0, testbench);
    end
    #5 clock = 0;
    while (genclock) begin
      #5 clock = 0;
      #5 clock = 1;
    end
  end
`endif
  initial begin
`ifndef VERILATOR
    #1;
`endif
    // UUT.$auto$async2sync.\cc:116:execute$3296  = 1'b1;
    // UUT.$auto$async2sync.\cc:116:execute$3302  = 1'b1;
    // UUT.$auto$async2sync.\cc:116:execute$3308  = 1'b1;
    // UUT.$auto$async2sync.\cc:116:execute$3314  = 1'b1;
    // UUT.$auto$async2sync.\cc:116:execute$3320  = 1'b1;
    // UUT.$auto$async2sync.\cc:116:execute$3326  = 1'b1;
    // UUT.$auto$async2sync.\cc:116:execute$3332  = 1'b1;
    // UUT.$auto$async2sync.\cc:116:execute$3338  = 1'b1;
    // UUT.$auto$async2sync.\cc:116:execute$3344  = 1'b1;
    // UUT.$auto$async2sync.\cc:116:execute$3350  = 1'b1;
    UUT.dut._witness_.anyinit_procdff_2738 = 296'b00000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000;
    UUT.dut._witness_.anyinit_procdff_2743 = 1'b0;
    UUT.dut._witness_.anyinit_procdff_2748 = 16'b0000000000000000;
    UUT.dut._witness_.anyinit_procdff_2763 = 296'b00000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000;
    UUT.dut._witness_.anyinit_procdff_2768 = 4'b0000;
    UUT.dut._witness_.anyinit_procdff_2773 = 4'b0000;
    UUT.dut._witness_.anyinit_procdff_2778 = 2'b00;
    UUT.dut._witness_.anyinit_procdff_2783 = 16'b0000000000000000;
    UUT.dut._witness_.anyinit_procdff_2788 = 16'b0000000000000000;
    UUT.dut._witness_.anyinit_procdff_2793 = 9'b000000000;
    UUT.dut._witness_.anyinit_procdff_2798 = 1'b0;
    UUT.dut._witness_.anyinit_procdff_2803 = 1'b0;
    UUT.dut._witness_.anyinit_procdff_2808 = 32'b00000000000000000000000000000000;
    UUT.dut._witness_.anyinit_procdff_2826 = 33'b000000000000000000000000000000000;
    UUT.dut._witness_.anyinit_procdff_2831 = 33'b000000000000000000000000000000000;
    UUT.dut._witness_.anyinit_procdff_2836 = 2'b00;
    UUT.dut._witness_.anyinit_procdff_2841 = 8'b00000000;
    UUT.dut._witness_.anyinit_procdff_2846 = 8'b00000000;
    UUT.dut._witness_.anyinit_procdff_2851 = 9'b000000000;
    UUT.dut._witness_.anyinit_procdff_2856 = 1'b0;
    UUT.dut.u_fifo_mem.rdata = 33'b111111111111111111111111111111111;
    UUT.m_buf = 9'b000000000;
    UUT.m_checked = 1'b0;
    UUT.m_cyc = 16'b0000000000000000;
    UUT.m_d_accept_last = 1'b0;
    UUT.m_d_idata = 32'b00000000000000000000000000000000;
    UUT.m_d_ilast = 1'b0;
    UUT.m_d_iready = 1'b0;
    UUT.m_d_ivalid = 1'b0;
    UUT.m_d_oready = 1'b0;
    UUT.m_d_ovalid = 1'b0;
    UUT.m_d_wlen = 6'b000000;
    UUT.m_d_wstream = 5'b00000;
    UUT.m_following = 1'b0;
    UUT.m_fp = 1'b0;
    UUT.m_last_seq = 32'b00000000000000000000000000000000;
    UUT.m_ml = 16'b0000000000000000;
    UUT.m_n = 4'b0000;
    UUT.m_pkt_in = 8'b00000000;
    UUT.m_pkt_out = 8'b00000000;
    UUT.m_pl_e = 1'b0;
    UUT.m_pl_v = 1'b0;
    UUT.m_pos = 2'b00;
    UUT.m_pres_words = 6'b000000;
    UUT.m_qcnt = 7'b0000000;
    UUT.m_qhead = 6'b000000;
    UUT.m_qovf = 1'b0;
    UUT.m_qtail = 6'b000000;
    UUT.m_seen = 1'b0;
    UUT.m_stall2 = 1'b0;
    UUT.m_watch_L = 6'b000000;
    UUT.dut.packetTracker[5'b11111] = 32'b00000000000000000000000000000000;
    UUT.dut.packetTracker[5'b11110] = 32'b11111111111111111111111111111111;
    UUT.dut.u_fifo_mem.mem[8'b00000000] = 33'b111111111111111111111111111111111;
    UUT.dut.u_fifo_mem.mem[8'b00000001] = 33'b011111111111111111111111111111111;
    UUT.dut.u_fifo_mem.mem[8'b00000010] = 33'b100000000000000000000000000000000;
    UUT.dut.u_fifo_mem.mem[8'b00000011] = 33'b000001010000000000001111100000000;
    UUT.dut.u_fifo_mem.mem[8'b00000100] = 33'b000000000000000000000000000000000;
    UUT.dut.u_fifo_mem.mem[8'b00000101] = 33'b111111111111111111111111111111111;
    UUT.m_qwords[6'b000000] = 6'b000000;
    UUT.m_qwords[6'b000001] = 6'b000000;

    // state 0
    PI_i_data = 32'b11111111111111111111111111111111;
    PI_i_last = 1'b1;
    PI_i_rst_n = 1'b0;
    PI_i_valid = 1'b1;
    PI_i_clk = 1'b0;
    PI_i_watch_stream = 5'b00000;
    PI_i_watch_len = 6'b000000;
    PI_i_ready = 1'b0;
  end
  always @(posedge clock) begin
    // state 1
    if (cycle == 0) begin
      PI_i_data <= 32'b11111111111111111111111111111111;
      PI_i_last <= 1'b1;
      PI_i_rst_n <= 1'b0;
      PI_i_valid <= 1'b1;
      PI_i_clk <= 1'b0;
      PI_i_watch_stream <= 5'b00000;
      PI_i_watch_len <= 6'b000000;
      PI_i_ready <= 1'b0;
    end

    // state 2
    if (cycle == 1) begin
      PI_i_data <= 32'b00001100000000000001111100000000;
      PI_i_last <= 1'b0;
      PI_i_rst_n <= 1'b1;
      PI_i_valid <= 1'b1;
      PI_i_clk <= 1'b0;
      PI_i_watch_stream <= 5'b11111;
      PI_i_watch_len <= 6'b011111;
      PI_i_ready <= 1'b0;
    end

    // state 3
    if (cycle == 2) begin
      PI_i_data <= 32'b11111111111111111111111111111111;
      PI_i_last <= 1'b0;
      PI_i_rst_n <= 1'b1;
      PI_i_valid <= 1'b1;
      PI_i_clk <= 1'b0;
      PI_i_watch_stream <= 5'b11111;
      PI_i_watch_len <= 6'b011111;
      PI_i_ready <= 1'b0;
    end

    // state 4
    if (cycle == 3) begin
      PI_i_data <= 32'b00000000000000000000000000000000;
      PI_i_last <= 1'b1;
      PI_i_rst_n <= 1'b1;
      PI_i_valid <= 1'b1;
      PI_i_clk <= 1'b0;
      PI_i_watch_stream <= 5'b11111;
      PI_i_watch_len <= 6'b011111;
      PI_i_ready <= 1'b0;
    end

    // state 5
    if (cycle == 4) begin
      PI_i_data <= 32'b00001010000000000001111100000000;
      PI_i_last <= 1'b0;
      PI_i_rst_n <= 1'b1;
      PI_i_valid <= 1'b1;
      PI_i_clk <= 1'b0;
      PI_i_watch_stream <= 5'b11111;
      PI_i_watch_len <= 6'b011111;
      PI_i_ready <= 1'b0;
    end

    // state 6
    if (cycle == 5) begin
      PI_i_data <= 32'b00000000000000000000000000000000;
      PI_i_last <= 1'b0;
      PI_i_rst_n <= 1'b1;
      PI_i_valid <= 1'b1;
      PI_i_clk <= 1'b0;
      PI_i_watch_stream <= 5'b11111;
      PI_i_watch_len <= 6'b011111;
      PI_i_ready <= 1'b0;
    end

    // state 7
    if (cycle == 6) begin
      PI_i_data <= 32'b00000010000000000001111100000000;
      PI_i_last <= 1'b1;
      PI_i_rst_n <= 1'b1;
      PI_i_valid <= 1'b0;
      PI_i_clk <= 1'b0;
      PI_i_watch_stream <= 5'b11111;
      PI_i_watch_len <= 6'b011111;
      PI_i_ready <= 1'b1;
    end

    // state 8
    if (cycle == 7) begin
      PI_i_data <= 32'b00000000000000000000000000000000;
      PI_i_last <= 1'b0;
      PI_i_rst_n <= 1'b1;
      PI_i_valid <= 1'b0;
      PI_i_clk <= 1'b0;
      PI_i_watch_stream <= 5'b11111;
      PI_i_watch_len <= 6'b011111;
      PI_i_ready <= 1'b0;
    end

    // state 9
    if (cycle == 8) begin
      PI_i_data <= 32'b00000001000000000000000000000000;
      PI_i_last <= 1'b0;
      PI_i_rst_n <= 1'b1;
      PI_i_valid <= 1'b0;
      PI_i_clk <= 1'b0;
      PI_i_watch_stream <= 5'b11111;
      PI_i_watch_len <= 6'b011111;
      PI_i_ready <= 1'b0;
    end

    // state 10
    if (cycle == 9) begin
      PI_i_data <= 32'b00010100000000000001111100000000;
      PI_i_last <= 1'b1;
      PI_i_rst_n <= 1'b1;
      PI_i_valid <= 1'b1;
      PI_i_clk <= 1'b0;
      PI_i_watch_stream <= 5'b11111;
      PI_i_watch_len <= 6'b011111;
      PI_i_ready <= 1'b1;
    end

    // state 11
    if (cycle == 10) begin
      PI_i_data <= 32'b00100000000000000001111100000000;
      PI_i_last <= 1'b0;
      PI_i_rst_n <= 1'b1;
      PI_i_valid <= 1'b0;
      PI_i_clk <= 1'b0;
      PI_i_watch_stream <= 5'b11111;
      PI_i_watch_len <= 6'b011111;
      PI_i_ready <= 1'b0;
    end

    genclock <= cycle < 11;
    cycle <= cycle + 1;
  end
endmodule
