package ph_ri_tests_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import ph_vif_pkg::*;
  import ph_tests_pkg::*;
  import ph_rx_agent_pkg::*;
  import ph_ri_cov_pkg::*;
  import ph_ri_seqs_pkg::*;

  class ri_base_test extends ph_base_test;
    ri_cov_collector ri_cov;
    int unsigned accepted_words;

    `uvm_component_utils(ri_base_test)

    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = 0;
      reset_phase_sel = 3;
      accepted_words = 0;
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      ri_cov = ri_cov_collector::type_id::create("ri_cov", this);
    endfunction

    function automatic bit [31:0] make_header0(input int unsigned msg_length,
                                                input int unsigned stream_id);
      return {msg_length[7:0], msg_length[15:8], stream_id[7:0], stream_id[15:8]};
    endfunction

    function automatic bit [31:0] make_header1(input bit [31:0] seq);
      return {seq[7:0], seq[15:8], seq[23:16], seq[31:24]};
    endfunction

    function automatic bit [31:0] make_payload(input bit [31:0] tag,
                                                input int unsigned index);
      return 32'h9e37_0000 ^ tag ^ (32'h0101_0101 * index);
    endfunction

    task automatic drive_idle();
      ph_vif_pkg::vif.i_valid = 1'b0;
      ph_vif_pkg::vif.i_last = 1'b0;
      ph_vif_pkg::vif.i_data = 32'h0;
    endtask

    task automatic wait_initial_reset();
      wait (ph_vif_pkg::vif.i_rst_n === 1'b1);
      @(negedge ph_vif_pkg::vif.i_clk);
      drive_idle();
      accepted_words = 0;
    endtask

    task automatic drive_word(input bit [31:0] data, input bit last);
      int unsigned waited;
      ph_vif_pkg::vif.i_data = data;
      ph_vif_pkg::vif.i_last = last;
      ph_vif_pkg::vif.i_valid = 1'b1;
      waited = 0;
      do begin
        @(posedge ph_vif_pkg::vif.i_clk);
        waited++;
        if (waited > 1000) begin
          `uvm_error("RI_BASE", $sformatf("timed out offering data=%h last=%0b", data, last))
          @(negedge ph_vif_pkg::vif.i_clk);
          return;
        end
      end while (!(ph_vif_pkg::vif.i_valid === 1'b1 && ph_vif_pkg::vif.o_ready === 1'b1));
      accepted_words++;
      @(negedge ph_vif_pkg::vif.i_clk);
    endtask

    task automatic drive_gap(input int unsigned cycles);
      drive_idle();
      if (cycles > 0) begin
        repeat (cycles) @(posedge ph_vif_pkg::vif.i_clk);
        @(negedge ph_vif_pkg::vif.i_clk);
      end
    endtask

    task automatic send_packet_with_gap(input int unsigned msg_length,
                                        input int unsigned stream_id,
                                        input bit [31:0] seq,
                                        input int unsigned payload_len,
                                        input int unsigned gap,
                                        input int unsigned gap_position);
      int unsigned n;
      n = (payload_len + 3) / 4;
      if (gap_position == 2) drive_gap(gap);
      drive_word(make_header0(msg_length, stream_id), 1'b0);
      if (gap_position == 0) drive_gap(gap);
      drive_word(make_header1(seq), 1'b0);
      for (int unsigned j = 0; j < n; j++) begin
        if ((gap_position == 1 && ((n > 1 && j == 1) || (n == 1 && j == 0))) ||
            (gap_position == 3 && j == 0))
          drive_gap(gap);
        drive_word(make_payload(seq, j), j == n - 1);
      end
      drive_idle();
    endtask

    task automatic send_packet(input int unsigned msg_length,
                               input int unsigned stream_id,
                               input bit [31:0] seq,
                               input int unsigned payload_len);
      send_packet_with_gap(msg_length, stream_id, seq, payload_len, 0, 4);
    endtask

    task automatic check_reset_outputs(input string where);
      if (!(ph_vif_pkg::vif.o_ready === 1'b1 &&
            ph_vif_pkg::vif.o_valid === 1'b0 &&
            ph_vif_pkg::vif.o_data === '0 &&
            ph_vif_pkg::vif.o_packetLost === 1'b0 &&
            ph_vif_pkg::vif.o_msgLengthError === 1'b0)) begin
        `uvm_error("RI_RESET", $sformatf("%s: ready=%b valid=%b data=%h lost=%b length_error=%b",
                   where, ph_vif_pkg::vif.o_ready, ph_vif_pkg::vif.o_valid,
                   ph_vif_pkg::vif.o_data, ph_vif_pkg::vif.o_packetLost,
                   ph_vif_pkg::vif.o_msgLengthError))
      end
    endtask

    task automatic assert_reset();
      drive_idle();
      #2;
      ph_vif_pkg::vif.i_rst_n = 1'b0;
      #1;
      check_reset_outputs("asynchronous assertion");
    endtask

    task automatic hold_reset(input int unsigned cycles);
      repeat (cycles) begin
        @(posedge ph_vif_pkg::vif.i_clk);
        #1;
        check_reset_outputs("reset held");
      end
      @(negedge ph_vif_pkg::vif.i_clk);
    endtask

    task automatic release_reset();
      #2;
      ph_vif_pkg::vif.i_rst_n = 1'b1;
      #1;
      check_reset_outputs("asynchronous deassertion");
      @(posedge ph_vif_pkg::vif.i_clk);
      #1;
      check_reset_outputs("after release before input");
      @(negedge ph_vif_pkg::vif.i_clk);
    endtask

    task automatic drain_output(input int unsigned max_cycles);
      bit done;
      int unsigned waited;
      done = 0;
      waited = 0;
      while (!done && waited < max_cycles) begin
        @(posedge ph_vif_pkg::vif.i_clk);
        #1;
        waited++;
        done = (env.m_sb.exp_q.size() == 0 && env.m_sb.xpulse_q.size() == 0 &&
                ph_vif_pkg::vif.o_valid === 1'b0);
      end
      if (!done) `uvm_error("RI_DRAIN", $sformatf("output did not drain in %0d cycles", max_cycles))
      repeat (2) @(posedge ph_vif_pkg::vif.i_clk);
      @(negedge ph_vif_pkg::vif.i_clk);
    endtask

    task automatic prepare_history();
      send_packet(12, 3, 32'd10, 4);
      drain_output(500);
    endtask

    task automatic send_recovery_packet();
      send_packet(12, 3, 32'd99, 4);
      drain_output(500);
    endtask
  endclass

  class test_reset_outputs extends ri_base_test;
    `uvm_component_utils(test_reset_outputs)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      reset_phase_sel = 1;
    endfunction
    task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      wait_initial_reset();
      send_packet(12, 1, 32'd1, 4);
      drain_output(500);
      assert_reset();
      hold_reset(2);
      release_reset();
      repeat (2) begin
        @(posedge ph_vif_pkg::vif.i_clk);
        #1;
        check_reset_outputs("reset values without new input");
      end
      @(negedge ph_vif_pkg::vif.i_clk);
      send_packet(12, 1, 32'd50, 4);
      drain_output(500);
      phase.drop_objection(this);
    endtask
  endclass

  class test_reset_async_deassert extends ri_base_test;
    `uvm_component_utils(test_reset_async_deassert)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      reset_phase_sel = 1;
    endfunction
    task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      wait_initial_reset();
      send_packet(45, 2, 32'd7, 37);
      drain_output(500);
      assert_reset();
      hold_reset(1);
      #1;
      ph_vif_pkg::vif.i_rst_n = 1'b1;
      #1;
      check_reset_outputs("immediate asynchronous release");
      repeat (3) begin
        @(posedge ph_vif_pkg::vif.i_clk);
        #1;
        check_reset_outputs("released with idle input");
      end
      @(negedge ph_vif_pkg::vif.i_clk);
      send_packet(12, 2, 32'd100, 4);
      drain_output(500);
      phase.drop_objection(this);
    endtask
  endclass

  class test_reset_mid_header_w0 extends ri_base_test;
    `uvm_component_utils(test_reset_mid_header_w0)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      reset_phase_sel = 2;
    endfunction
    task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      wait_initial_reset();
      prepare_history();
      drive_word(make_header0(24, 3), 1'b0);
      assert_reset();
      hold_reset(2);
      release_reset();
      send_recovery_packet();
      phase.drop_objection(this);
    endtask
  endclass

  class test_reset_mid_seq extends ri_base_test;
    `uvm_component_utils(test_reset_mid_seq)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      reset_phase_sel = 2;
    endfunction
    task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      wait_initial_reset();
      prepare_history();
      drive_word(make_header0(24, 3), 1'b0);
      drive_word(make_header1(32'd20), 1'b0);
      assert_reset();
      hold_reset(2);
      release_reset();
      send_recovery_packet();
      phase.drop_objection(this);
    endtask
  endclass

  class test_reset_mid_payload extends ri_base_test;
    `uvm_component_utils(test_reset_mid_payload)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      reset_phase_sel = 2;
    endfunction
    task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      wait_initial_reset();
      prepare_history();
      drive_word(make_header0(24, 3), 1'b0);
      drive_word(make_header1(32'd20), 1'b0);
      drive_word(make_payload(32'd20, 0), 1'b0);
      drive_word(make_payload(32'd20, 1), 1'b0);
      assert_reset();
      hold_reset(2);
      release_reset();
      send_recovery_packet();
      phase.drop_objection(this);
    endtask
  endclass

  class test_reset_after_last extends ri_base_test;
    `uvm_component_utils(test_reset_after_last)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      wait_initial_reset();
      prepare_history();
      send_packet(24, 3, 32'd20, 16);
      assert_reset();
      hold_reset(2);
      release_reset();
      send_recovery_packet();
      phase.drop_objection(this);
    endtask
  endclass

  class test_reset_right_after_release extends ri_base_test;
    `uvm_component_utils(test_reset_right_after_release)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      wait_initial_reset();
      prepare_history();
      drive_word(make_header0(24, 3), 1'b0);
      drive_word(make_header1(32'd20), 1'b0);
      assert_reset();
      hold_reset(1);
      #1;
      ph_vif_pkg::vif.i_rst_n = 1'b1;
      #1;
      check_reset_outputs("short asynchronous release");
      #1;
      ph_vif_pkg::vif.i_rst_n = 1'b0;
      #1;
      check_reset_outputs("assertion immediately after release");
      hold_reset(2);
      release_reset();
      send_recovery_packet();
      phase.drop_objection(this);
    endtask
  endclass

  class test_valid_gaps extends ri_base_test;
    `uvm_component_utils(test_valid_gaps)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_phase(uvm_phase phase);
      int unsigned gaps[10] = '{0, 1, 2, 3, 4, 15, 16, 255, 256, 257};
      phase.raise_objection(this);
      wait_initial_reset();
      send_packet(12, 1, 32'd1, 4);
      for (int unsigned i = 0; i < 10; i++)
        send_packet_with_gap(12, 1, i + 2, 4, gaps[i], 2);
      drain_output(10000);
      phase.drop_objection(this);
    endtask
  endclass

  class test_valid_gap_mid_packet extends ri_base_test;
    `uvm_component_utils(test_valid_gap_mid_packet)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_phase(uvm_phase phase);
      int unsigned gaps[10] = '{0, 1, 2, 3, 4, 15, 16, 255, 256, 257};
      int unsigned seq;
      phase.raise_objection(this);
      wait_initial_reset();
      seq = 1;
      for (int unsigned p = 0; p < 2; p++) begin
        for (int unsigned i = 0; i < 10; i++) begin
          send_packet_with_gap(24, 2, seq, 16, gaps[i], p);
          seq++;
        end
      end
      send_packet_with_gap(24, 2, seq, 16, 5, 3);
      drain_output(20000);
      phase.drop_objection(this);
    endtask
  endclass

  class test_valid_while_not_ready extends ri_base_test;
    `uvm_component_utils(test_valid_while_not_ready)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ready_pattern_sel = 1;
    endfunction
    task run_phase(uvm_phase phase);
      int unsigned waited;
      bit [31:0] offered_data;
      bit accepted;
      phase.raise_objection(this);
      wait_initial_reset();
      env.m_rx.ready_drv.pattern = READY_HOLD0;
      ph_vif_pkg::vif.i_ready = 1'b0;
      accepted_words = 0;
      // Fill to the SPEC-2.2 (decision A) full point with the output
      // stalled: the first packet (11 words: 2 header + 9 payload,
      // msgLength=41) is presented at the output (o_valid=1) and does not
      // count its own words; 256 further words wait behind it, so full is
      // 267 unconsumed words in total. 24 packets of 11 words + one
      // 3-word packet (msgLength=9) = 267 words. All packets are legal
      // (consistent msgLength, payload <= 36 bytes).
      for (int unsigned i = 0; i < 24; i++)
        send_packet(41, 1, i + 1, 33);
      send_packet(9, 1, 32'd25, 1);
      if (accepted_words != 267)
        `uvm_error("RI_READY", $sformatf("accepted %0d words before full, expected 267 (11 presented + 256 behind)", accepted_words))
      #1;
      if (ph_vif_pkg::vif.o_ready !== 1'b0) begin
        `uvm_error("RI_READY", $sformatf("after 267 unconsumed words (256 behind the presented packet): ready=%b valid=%b data=%h i_ready=%b lost=%b length_error=%b",
                   ph_vif_pkg::vif.o_ready, ph_vif_pkg::vif.o_valid,
                   ph_vif_pkg::vif.o_data, ph_vif_pkg::vif.i_ready,
                   ph_vif_pkg::vif.o_packetLost, ph_vif_pkg::vif.o_msgLengthError))
        env.m_rx.ready_drv.pattern = READY_HOLD1;
        ph_vif_pkg::vif.i_ready = 1'b1;
        drive_idle();
        drain_output(5000);
        phase.drop_objection(this);
        return;
      end
      offered_data = make_header0(12, 1);
      ph_vif_pkg::vif.i_data = offered_data;
      ph_vif_pkg::vif.i_last = 1'b0;
      ph_vif_pkg::vif.i_valid = 1'b1;
      repeat (4) begin
        @(posedge ph_vif_pkg::vif.i_clk);
        #1;
        if (ph_vif_pkg::vif.o_ready !== 1'b0)
          `uvm_error("RI_READY", "o_ready rose while the output remained stalled")
        if (ph_vif_pkg::vif.i_valid !== 1'b1 || ph_vif_pkg::vif.i_data !== offered_data ||
            ph_vif_pkg::vif.i_last !== 1'b0)
          `uvm_error("RI_READY", "offered word changed while o_ready was low")
        @(negedge ph_vif_pkg::vif.i_clk);
      end
      env.m_rx.ready_drv.pattern = READY_HOLD1;
      ph_vif_pkg::vif.i_ready = 1'b1;
      // wait for the consume edge (o_valid && i_ready during a cycle)
      waited = 0;
      do begin
        @(posedge ph_vif_pkg::vif.i_clk);
        waited++;
        if (waited > 100) begin
          `uvm_error("RI_READY", "no output consumption after releasing i_ready")
          drive_idle();
          drain_output(5000);
          phase.drop_objection(this);
          return;
        end
      end while (!(ph_vif_pkg::vif.o_valid === 1'b1 && ph_vif_pkg::vif.i_ready === 1'b1));
      // the cycle after the consume: SPEC-2.2 requires o_ready = 1
      @(posedge ph_vif_pkg::vif.i_clk);
      if (ph_vif_pkg::vif.o_ready !== 1'b1)
        `uvm_error("RI_READY", $sformatf("o_ready=%b in the cycle after a consume while full; SPEC-2.2 requires 1",
                   ph_vif_pkg::vif.o_ready))
      // the held word is accepted at the first edge sampling i_valid&&o_ready;
      // advance the offered word at the following negedge so it is accepted
      // exactly once
      accepted = 0;
      waited = 0;
      while (!accepted && waited < 20) begin
        if (ph_vif_pkg::vif.i_valid === 1'b1 && ph_vif_pkg::vif.o_ready === 1'b1) begin
          accepted = 1'b1;
          accepted_words++;
        end else begin
          @(posedge ph_vif_pkg::vif.i_clk);
          waited++;
        end
      end
      @(negedge ph_vif_pkg::vif.i_clk);
      if (!accepted) begin
        `uvm_error("RI_READY", "offered word was not accepted after output consumption")
        drive_idle();
      end else begin
        drive_word(make_header1(32'd26), 1'b0);
        drive_word(make_payload(32'd26, 0), 1'b1);
        drive_idle();
      end
      drain_output(5000);
      phase.drop_objection(this);
    endtask
  endclass

  class ri_msglength_test extends ri_base_test;
    ri_ml_kind_e ml_kind;
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ml_kind = RI_ML_VALID;
    endfunction
    task run_phase(uvm_phase phase);
      ri_msglength_seq seq;
      phase.raise_objection(this);
      seq = ri_msglength_seq::type_id::create("seq");
      seq.kind = ml_kind;
      seq.seed = seed;
      seq.start(env.m_tx.sequencer);
      drain_output(5000);
      phase.drop_objection(this);
    endtask
  endclass

  class test_msglength_valid extends ri_msglength_test;
    `uvm_component_utils(test_msglength_valid)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ml_kind = RI_ML_VALID;
    endfunction
  endclass

  class test_msglength_range_low extends ri_msglength_test;
    `uvm_component_utils(test_msglength_range_low)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ml_kind = RI_ML_RANGE_LOW;
    endfunction
  endclass

  class test_msglength_range_high extends ri_msglength_test;
    `uvm_component_utils(test_msglength_range_high)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ml_kind = RI_ML_RANGE_HIGH;
    endfunction
  endclass

  class test_msglength_count_mismatch extends ri_msglength_test;
    `uvm_component_utils(test_msglength_count_mismatch)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ml_kind = RI_ML_COUNT_MISMATCH;
    endfunction
  endclass

  class test_msglength_error_timing extends ri_msglength_test;
    `uvm_component_utils(test_msglength_error_timing)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ml_kind = RI_ML_TIMING;
    endfunction
  endclass

  class test_msglength_error_packet_still_emitted extends ri_msglength_test;
    `uvm_component_utils(test_msglength_error_packet_still_emitted)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ml_kind = RI_ML_STILL_EMITTED;
    endfunction
  endclass

endpackage
