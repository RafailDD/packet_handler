package ph_ri_cov_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import ph_vif_pkg::*;

  class ri_cov_collector extends uvm_component;
    virtual packet_if vif;
    int unsigned cycle;
    int unsigned seed;
    string cov_file;

    int unsigned rst_phase[5];
    int unsigned rst_phase_outputs[5];
    int unsigned rst_async[2];
    int unsigned ml_check[4];
    int unsigned ml_error_timing[1];
    int unsigned ml_error_emitted[2];
    int unsigned gap_cross[7][3];
    int unsigned valid_not_ready[3];

    int unsigned word_index;
    int unsigned last_word_index;
    bit have_accepted;
    bit post_last;
    bit release_pending;
    int unsigned invalid_run;
    int unsigned current_msg_length;
    int unsigned payload_words;
    bit flagged_q[$];
    int unsigned expected_error_cycle_q[$];
    int unsigned error_pulses;
    int unsigned error_packets_emitted;
    bit hold_active;
    bit [31:0] hold_data;
    bit hold_last;

    `uvm_component_utils(ri_cov_collector)

    function new(string name, uvm_component parent);
      super.new(name, parent);
      cycle = 0;
      seed = 1;
      cov_file = "reports/cov/ri_coverage_seed1.json";
      word_index = 0;
      last_word_index = 0;
      have_accepted = 0;
      post_last = 0;
      release_pending = 0;
      invalid_run = 0;
      current_msg_length = 0;
      payload_words = 0;
      error_pulses = 0;
      error_packets_emitted = 0;
      hold_active = 0;
      hold_data = 0;
      hold_last = 0;
      for (int i = 0; i < 5; i++) begin
        rst_phase[i] = 0;
        rst_phase_outputs[i] = 0;
      end
      for (int i = 0; i < 2; i++) begin
        rst_async[i] = 0;
        ml_error_emitted[i] = 0;
      end
      for (int i = 0; i < 4; i++) ml_check[i] = 0;
      ml_error_timing[0] = 0;
      for (int g = 0; g < 7; g++)
        for (int p = 0; p < 3; p++) gap_cross[g][p] = 0;
      for (int i = 0; i < 3; i++) valid_not_ready[i] = 0;
    endfunction

    function void build_phase(uvm_phase phase);
      string testname;
      string value;
      super.build_phase(phase);
      vif = ph_vif_pkg::vif;
      if (vif == null) `uvm_fatal("RI_COV", "no vif")
      if (!$value$plusargs("UVM_TESTNAME=%s", testname)) testname = "ri_test";
      if (!$value$plusargs("SEED=%d", seed)) seed = 1;
      cov_file = $sformatf("reports/cov/ri_%s_seed%0d.json", testname, seed);
      if ($value$plusargs("RI_COV_FILE=%s", value)) cov_file = value;
    endfunction

    function automatic bit outputs_at_reset_values();
      return (vif.o_ready === 1'b1 && vif.o_valid === 1'b0 &&
              vif.o_data === '0 && vif.o_packetLost === 1'b0 &&
              vif.o_msgLengthError === 1'b0);
    endfunction

    function automatic int gap_class(input int unsigned gap);
      if (gap == 0) return 0;
      if (gap == 1) return 1;
      if (gap == 2) return 2;
      if (gap == 3) return 3;
      if (gap <= 15) return 4;
      if (gap <= 255) return 5;
      if (gap > 256) return 6;
      return -1;
    endfunction

    function automatic string phase_name(input int unsigned idx);
      case (idx)
        0: return "header_word_0";
        1: return "header_word_1";
        2: return "payload";
        3: return "after_last";
        default: return "right_after_release";
      endcase
    endfunction

    function automatic string gap_name(input int unsigned idx);
      case (idx)
        0: return "g0";
        1: return "g1";
        2: return "g2";
        3: return "g3";
        4: return "g4_15";
        5: return "g16_255";
        default: return "gt256";
      endcase
    endfunction

    function automatic string position_name(input int unsigned idx);
      case (idx)
        0: return "header";
        1: return "payload";
        default: return "between_packets";
      endcase
    endfunction

    task automatic clear_sample_state();
      word_index = 0;
      last_word_index = 0;
      have_accepted = 0;
      post_last = 0;
      release_pending = 0;
      invalid_run = 0;
      current_msg_length = 0;
      payload_words = 0;
      flagged_q.delete();
      expected_error_cycle_q.delete();
      error_pulses = 0;
      error_packets_emitted = 0;
      hold_active = 0;
    endtask

    task automatic sample_reset_change();
      int unsigned phase;
      bit values_ok;
      #1;
      values_ok = outputs_at_reset_values();
      if (vif.i_rst_n === 1'b0) begin
        if (values_ok) rst_async[0]++;
        if (release_pending) phase = 4;
        else if (post_last) phase = 3;
        else if (!have_accepted || last_word_index == 0) phase = 0;
        else if (last_word_index == 1) phase = 1;
        else phase = 2;
        rst_phase[phase]++;
        if (values_ok) rst_phase_outputs[phase]++;
        release_pending = 0;
      end else begin
        if (values_ok) rst_async[1]++;
        release_pending = 1;
      end
    endtask

    task automatic sample_cycle();
      int unsigned gap;
      int gclass;
      int unsigned position;
      int unsigned ml_class;
      bit flagged;
      cycle++;
      if (vif.i_rst_n === 1'b0) begin
        clear_sample_state();
      end else begin
        release_pending = 0;
        if (vif.i_valid === 1'b0) invalid_run++;

        if (vif.o_msgLengthError === 1'b1) begin
          error_pulses++;
          if (expected_error_cycle_q.size() != 0) begin
            if (expected_error_cycle_q[0] == cycle) ml_error_timing[0]++;
            expected_error_cycle_q.pop_front();
          end
        end

        if (vif.o_valid === 1'b1 && vif.i_ready === 1'b1 && flagged_q.size() != 0) begin
          flagged = flagged_q.pop_front();
          if (flagged) begin
            if (error_packets_emitted < error_pulses) begin
              ml_error_emitted[0]++;
              error_packets_emitted++;
            end
          end else begin
            ml_error_emitted[1]++;
          end
        end

        if (vif.i_valid === 1'b1 && vif.o_ready === 1'b0) begin
          valid_not_ready[0]++;
          if (!hold_active) begin
            hold_active = 1;
            hold_data = vif.i_data;
            hold_last = vif.i_last;
          end else if (vif.i_data === hold_data && vif.i_last === hold_last) begin
            valid_not_ready[1]++;
          end
        end else if (hold_active) begin
          if (vif.i_valid === 1'b1 && vif.o_ready === 1'b1 &&
              vif.i_data === hold_data && vif.i_last === hold_last)
            valid_not_ready[2]++;
          hold_active = 0;
        end

        if (vif.i_valid === 1'b1 && vif.o_ready === 1'b1) begin
          if (have_accepted) begin
            gap = invalid_run;
            gclass = gap_class(gap);
            if (word_index == 0) position = 2;
            else if (word_index == 1) position = 0;
            else position = 1;
            if (gclass >= 0) gap_cross[gclass][position]++;
          end
          invalid_run = 0;
          have_accepted = 1;
          last_word_index = word_index;
          post_last = vif.i_last;

          if (word_index == 0) begin
            current_msg_length = {16'h0, vif.i_data[23:16], vif.i_data[31:24]};
            payload_words = 0;
          end else if (word_index >= 2) begin
            payload_words++;
          end

          if (vif.i_last) begin
            if (current_msg_length < 9) ml_class = 1;
            else if (current_msg_length > 45) ml_class = 2;
            else if (payload_words != ((current_msg_length - 8) + 3) / 4) ml_class = 3;
            else ml_class = 0;
            ml_check[ml_class]++;
            flagged_q.push_back(ml_class != 0);
            if (ml_class != 0) expected_error_cycle_q.push_back(cycle + 1);
            word_index = 0;
            payload_words = 0;
          end else begin
            word_index++;
          end
        end
      end
    endtask

    task run_phase(uvm_phase phase);
      fork
        forever begin
          @(posedge vif.i_clk);
          sample_cycle();
        end
        forever begin
          @(vif.i_rst_n);
          sample_reset_change();
        end
      join_none
    endtask

    function void report_phase(uvm_phase phase);
      int fh;
      bit first;
      super.report_phase(phase);
      fh = $fopen(cov_file, "w");
      if (fh == 0) begin
        `uvm_error("RI_COV", $sformatf("cannot open %s", cov_file))
        return;
      end
      $fwrite(fh, "{\n  \"tool\": \"ph_ri_cov_collector\",\n  \"seed\": %0d,\n  \"coverpoints\": {\n", seed);
      $fwrite(fh, "    \"ri_reset_phase\": {");
      for (int i = 0; i < 5; i++)
        $fwrite(fh, "%s\"%s\": %0d", (i == 0) ? "" : ", ", phase_name(i), rst_phase[i]);
      $fwrite(fh, "},\n");
      $fwrite(fh, "    \"ri_reset_phase_x_outputs_reset\": {");
      for (int i = 0; i < 5; i++)
        $fwrite(fh, "%s\"%s_outputs_reset\": %0d", (i == 0) ? "" : ", ", phase_name(i), rst_phase_outputs[i]);
      $fwrite(fh, "},\n");
      $fwrite(fh, "    \"ri_reset_async\": {\"assert_values\": %0d, \"deassert_values\": %0d},\n",
              rst_async[0], rst_async[1]);
      $fwrite(fh, "    \"ri_msg_length_check\": {\"pass\": %0d, \"range_low\": %0d, \"range_high\": %0d, \"count_mismatch\": %0d},\n",
              ml_check[0], ml_check[1], ml_check[2], ml_check[3]);
      $fwrite(fh, "    \"ri_msg_error_timing\": {\"cycle_after_last\": %0d},\n", ml_error_timing[0]);
      $fwrite(fh, "    \"ri_msg_error_x_packet_emitted\": {\"error_and_packet_emitted\": %0d, \"no_error_and_packet_emitted\": %0d},\n",
              ml_error_emitted[0], ml_error_emitted[1]);
      $fwrite(fh, "    \"ri_i_valid_gap_x_position\": {");
      first = 1;
      for (int g = 0; g < 7; g++) begin
        for (int p = 0; p < 3; p++) begin
          $fwrite(fh, "%s\"%s_%s\": %0d", first ? "" : ", ", gap_name(g), position_name(p), gap_cross[g][p]);
          first = 0;
        end
      end
      $fwrite(fh, "},\n");
      $fwrite(fh, "    \"ri_valid_while_not_ready\": {\"offered\": %0d, \"held_stable\": %0d, \"accepted_after_hold\": %0d}\n",
              valid_not_ready[0], valid_not_ready[1], valid_not_ready[2]);
      $fwrite(fh, "  }\n}\n");
      $fclose(fh);
    endfunction
  endclass

endpackage
