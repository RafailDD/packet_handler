package ph_system_mon_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import ph_vif_pkg::*;
  import ph_flowctl_item_pkg::*;

  class system_mon extends uvm_component;
    virtual packet_if vif;
    int unsigned cycle;
    int unsigned errors;
    int unsigned seed;
    string cov_file;
    bit stress_coverage;
    bit quiet_check;

    int unsigned word_idx;
    int unsigned msgLength;
    int unsigned streamId;
    int unsigned payload_words;
    int unsigned current_delta;
    int unsigned current_L;
    bit current_legal;
    bit current_input_stall;
    int unsigned current_input_stall_cycles;
    bit prev_input_stalling;
    bit seen[32];
    bit [31:0] last_seq[32];

    int unsigned accept_cycle_q[$];
    int unsigned first_valid_cycle_q[$];
    bit queued_q[$];
    bit backlog_q[$];
    bit lat_stall_q[$];
    bit input_stall_q[$];
    bit output_stall_q[$];
    int unsigned output_stall_total_q[$];
    int unsigned cov_l_q[$];
    int unsigned cov_stream_q[$];
    int unsigned cov_delta_q[$];
    int unsigned cov_ready_q[$];
    bit cov_legal_q[$];
    int unsigned packet_words_q[$];
    int unsigned unconsumed_words;

    int unsigned accept_cycle_log[$];
    int unsigned first_valid_cycle_log[$];
    int unsigned consume_cycle_log[$];
    int unsigned first_valid_latency_log[$];
    int unsigned consume_latency_log[$];
    int unsigned output_stall_log[$];
    bit queued_log[$];
    bit backlog_log[$];
    bit input_stall_log[$];
    bit output_stall_flag_log[$];
    bit [295:0] consume_data_log[$];
    int unsigned consume_l_log[$];   // payload length L of each consumed packet
    int unsigned accept_packet_count;
    int unsigned consume_count;

    int unsigned current_output_stall_cycles;
    bit prev_output_stalling;
    bit stall_backlog;
    bit presentation_backlog;
    bit prev_ovalid;
    bit [295:0] prev_output_data;

    int unsigned bin_ordering[2];
    int unsigned bin_ordering_cross[4];
    int unsigned bin_latency[5];
    int unsigned bin_stall_duration[3];
    int unsigned bin_stall_cross[6];
    int unsigned bin_length[38];
    int unsigned bin_stream[33];
    int unsigned bin_delta[5];
    int unsigned bin_ready[4];
    int unsigned stress_cross[38][33][4][4];
    int unsigned stress_cross_hits;

    `uvm_component_utils_begin(system_mon)
      `uvm_field_int(seed, UVM_ALL_ON)
    `uvm_component_utils_end

    function new(string name = "system_mon", uvm_component parent);
      super.new(name, parent);
      cycle = 0;
      errors = 0;
      seed = 1;
      cov_file = "system_cov.json";
      stress_coverage = 1'b0;
      quiet_check = 1'b0;
      accept_packet_count = 0;
      consume_count = 0;
      current_output_stall_cycles = 0;
      prev_output_stalling = 1'b0;
      stall_backlog = 1'b0;
      presentation_backlog = 1'b0;
      unconsumed_words = 0;
      prev_ovalid = 1'b0;
      prev_output_data = '0;
      stress_cross_hits = 0;
      word_idx = 0;
      msgLength = 0;
      streamId = 0;
      payload_words = 0;
      current_delta = 4;
      current_L = 0;
      current_legal = 1'b0;
      current_input_stall = 1'b0;
      current_input_stall_cycles = 0;
      prev_input_stalling = 1'b0;
      for (int unsigned i = 0; i < 2; i++) bin_ordering[i] = 0;
      for (int unsigned i = 0; i < 4; i++) begin
        bin_ordering_cross[i] = 0;
        bin_ready[i] = 0;
      end
      for (int unsigned i = 0; i < 5; i++) begin
        bin_latency[i] = 0;
        bin_delta[i] = 0;
      end
      for (int unsigned i = 0; i < 3; i++) bin_stall_duration[i] = 0;
      for (int unsigned i = 0; i < 6; i++) bin_stall_cross[i] = 0;
      for (int unsigned i = 0; i < 38; i++) bin_length[i] = 0;
      for (int unsigned i = 0; i < 33; i++) bin_stream[i] = 0;
      for (int unsigned i = 0; i < 32; i++) begin
        seen[i] = 1'b0;
        last_seq[i] = 32'd0;
      end
      for (int unsigned l = 0; l < 38; l++)
        for (int unsigned s = 0; s < 33; s++)
          for (int unsigned d = 0; d < 4; d++)
            for (int unsigned r = 0; r < 4; r++)
              stress_cross[l][s][d][r] = 0;
    endfunction

    function void build_phase(uvm_phase phase);
      int unsigned s;
      string f;
      super.build_phase(phase);
      vif = ph_vif_pkg::vif;
      if (vif == null)
        `uvm_fatal("SYSMON", "no virtual interface")
      if ($value$plusargs("SEED=%d", s)) seed = s;
      if ($value$plusargs("SYS_COV_FILE=%s", f)) cov_file = f;
      if (cov_file == "/dev/null") stress_coverage = 1'b0;
    endfunction

    function int unsigned pending_packets();
      return accept_cycle_q.size();
    endfunction

    task automatic clear_model();
      word_idx = 0;
      payload_words = 0;
      current_delta = 4;
      current_L = 0;
      current_legal = 1'b0;
      current_input_stall = 1'b0;
      current_input_stall_cycles = 0;
      prev_input_stalling = 1'b0;
      current_output_stall_cycles = 0;
      prev_output_stalling = 1'b0;
      stall_backlog = 1'b0;
      presentation_backlog = 1'b0;
      unconsumed_words = 0;
      prev_ovalid = 1'b0;
      accept_cycle_q.delete();
      first_valid_cycle_q.delete();
      queued_q.delete();
      backlog_q.delete();
      lat_stall_q.delete();
      input_stall_q.delete();
      output_stall_q.delete();
      output_stall_total_q.delete();
      cov_l_q.delete();
      cov_stream_q.delete();
      cov_delta_q.delete();
      cov_ready_q.delete();
      cov_legal_q.delete();
      packet_words_q.delete();
      for (int unsigned i = 0; i < 32; i++) begin
        seen[i] = 1'b0;
        last_seq[i] = 32'd0;
      end
    endtask

    function automatic void record_stall(input bit output_side,
                                         input int unsigned duration);
      int unsigned d;
      if (duration != 0) begin
        if (duration < 100)
          d = 0;
        else if (duration < 1000)
          d = 1;
        else
          d = 2;
        bin_stall_duration[d]++;
        if (output_side)
          bin_stall_cross[3+d]++;
        else
          bin_stall_cross[d]++;
      end
    endfunction

    task automatic sample();
      bit iv;
      bit or_;
      bit ov;
      bit ir;
      bit accepts;
      bit consumes;
      bit in_stall_now;
      bit out_stall_now;
      bit [31:0] seq;
      bit [31:0] delta;
      int signed signed_delta;
      int unsigned latency;
      int unsigned cross_idx;
      int unsigned pending_after_consume;
      iv = (vif.i_valid === 1'b1);
      or_ = (vif.o_ready === 1'b1);
      ov = (vif.o_valid === 1'b1);
      ir = (vif.i_ready === 1'b1);
      accepts = iv && or_;
      consumes = ov && ir;
      pending_after_consume = accept_cycle_q.size();
      if (consumes && pending_after_consume != 0)
        pending_after_consume--;

      if (vif.i_rst_n !== 1'b1) begin
        clear_model();
      end else begin
        if (prev_output_stalling) begin
          if (!ov) begin
            errors++;
            `uvm_error("SYSMON", $sformatf("cycle %0d: o_valid dropped after an output stall", cycle))
          end
          if (vif.o_data !== prev_output_data) begin
            errors++;
            `uvm_error("SYSMON", $sformatf("cycle %0d: o_data changed after an output stall", cycle))
          end
        end
        if (quiet_check && (ov || (vif.o_packetLost === 1'b1) ||
                            (vif.o_msgLengthError === 1'b1))) begin
          errors++;
          `uvm_error("SYSMON", $sformatf("cycle %0d: output or status pulse during a quiet input stall", cycle))
        end

        in_stall_now = (word_idx != 0) && !iv;
        out_stall_now = ov && !ir;
        if (prev_input_stalling && !in_stall_now) begin
          record_stall(1'b0, current_input_stall_cycles);
          current_input_stall_cycles = 0;
        end
        if (in_stall_now) begin
          current_input_stall_cycles++;
          current_input_stall = 1'b1;
        end
        prev_input_stalling = in_stall_now;

        if (prev_output_stalling && !out_stall_now) begin
          record_stall(1'b1, current_output_stall_cycles);
          current_output_stall_cycles = 0;
        end
        if (out_stall_now) begin
          current_output_stall_cycles++;
          presentation_backlog = 1'b1;
          stall_backlog = 1'b1;
          if (accept_cycle_q.size() != 0) begin
            output_stall_q[0] = 1'b1;
            output_stall_total_q[0]++;
            for (int unsigned i = 1; i < accept_cycle_q.size(); i++)
              backlog_q[i] = 1'b1;
          end
        end
        if (!ir && unconsumed_words != 0)
          stall_backlog = 1'b1;
        prev_output_stalling = out_stall_now;
        bin_ready[g_ready_pattern % 4]++;

        if (accepts) begin
          unconsumed_words++;
          if (word_idx == 0) begin
            msgLength = {vif.i_data[23:16], vif.i_data[31:24]};
            streamId = {vif.i_data[7:0], vif.i_data[15:8]};
            if (streamId >= 1 && streamId <= 32)
              bin_stream[streamId]++;
            payload_words = 0;
            current_delta = 4;
            current_L = 0;
            current_legal = 1'b0;
            current_input_stall = 1'b0;
            word_idx = 1;
          end else if (word_idx == 1) begin
            seq = {vif.i_data[7:0], vif.i_data[15:8], vif.i_data[23:16], vif.i_data[31:24]};
            current_delta = 4;
            if (streamId >= 1 && streamId <= 32) begin
              if (seen[streamId-1]) begin
                delta = seq - last_seq[streamId-1];
                signed_delta = $signed(delta);
                if (signed_delta == 1)
                  current_delta = 0;
                else if (signed_delta > 1)
                  current_delta = 1;
                else if (signed_delta == 0)
                  current_delta = 2;
                else
                  current_delta = 3;
              end
              seen[streamId-1] = 1'b1;
              last_seq[streamId-1] = seq;
            end
            bin_delta[current_delta]++;
            word_idx = 2;
          end else begin
            payload_words++;
            if (vif.i_last === 1'b1) begin
              current_legal = (msgLength >= 9 && msgLength <= 45 &&
                               payload_words == ((msgLength - 8) + 3) / 4);
              current_L = current_legal ? msgLength - 8 : 0;
              if (current_legal)
                bin_length[current_L]++;
              queued_q.push_back(accept_cycle_q.size() != 0);
              backlog_q.push_back(presentation_backlog && pending_after_consume != 0);
              lat_stall_q.push_back(stall_backlog || !ir);
              accept_cycle_q.push_back(cycle);
              first_valid_cycle_q.push_back(0);
              input_stall_q.push_back(current_input_stall);
              output_stall_q.push_back(1'b0);
              output_stall_total_q.push_back(0);
              cov_l_q.push_back(current_L);
              cov_stream_q.push_back(streamId);
              cov_delta_q.push_back(current_delta);
              cov_ready_q.push_back(g_ready_pattern % 4);
              cov_legal_q.push_back(current_legal);
              packet_words_q.push_back(payload_words + 2);
              accept_cycle_log.push_back(cycle);
              accept_packet_count++;
              word_idx = 0;
              current_input_stall = 1'b0;
              current_input_stall_cycles = 0;
            end else begin
              word_idx++;
            end
          end
        end

        if (ov && !prev_ovalid) begin
          if (accept_cycle_q.size() == 0) begin
            errors++;
            `uvm_error("SYSMON", $sformatf("cycle %0d: spurious output presentation", cycle))
          end else begin
            if (first_valid_cycle_q[0] == 0)
              first_valid_cycle_q[0] = cycle;
            latency = cycle - accept_cycle_q[0];
            if (latency < 4) begin
              errors++;
              `uvm_error("SYSMON", $sformatf("cycle %0d: first-valid latency %0d is shorter than 4", cycle, latency))
            end
          end
        end

        if (consumes) begin
          if (accept_cycle_q.size() == 0) begin
            errors++;
            `uvm_error("SYSMON", $sformatf("cycle %0d: output consumed with no input packet pending", cycle))
          end else begin
            if (first_valid_cycle_q[0] == 0)
              first_valid_cycle_q[0] = cycle;
            latency = cycle - accept_cycle_q[0];
            if (latency < 4) begin
              errors++;
              `uvm_error("SYSMON", $sformatf("cycle %0d: consume latency %0d is shorter than 4", cycle, latency))
              bin_latency[4]++;
            end else if (latency == 4) begin
              bin_latency[0]++;
            end else if (output_stall_q[0]) begin
              bin_latency[2]++;
            end else if (backlog_q[0]) begin
              bin_latency[1]++;
            end else if (lat_stall_q[0]) begin
              if (queued_q[0])
                bin_latency[1]++;
              else
                bin_latency[2]++;
            end else begin
              bin_latency[3]++;
              errors++;
              `uvm_error("SYSMON", $sformatf("cycle %0d: latency %0d exceeds 4 without an output stall or earlier-stall backlog (accept=%0d first_valid=%0d queued=%0b backlog=%0b output_stall_cycles=%0d unconsumed=%0d)",
                        cycle, latency, accept_cycle_q[0], first_valid_cycle_q[0],
                        queued_q[0], backlog_q[0], output_stall_total_q[0], unconsumed_words))
            end
            cross_idx = (input_stall_q[0] ? 1 : 0) + (output_stall_q[0] ? 2 : 0);
            bin_ordering_cross[cross_idx]++;
            if (stress_coverage && cov_legal_q[0] && cov_delta_q[0] < 4 &&
                cov_l_q[0] >= 1 && cov_l_q[0] <= 37 &&
                cov_stream_q[0] >= 1 && cov_stream_q[0] <= 32) begin
              if (stress_cross[cov_l_q[0]][cov_stream_q[0]][cov_delta_q[0]][cov_ready_q[0]] == 0)
                stress_cross_hits++;
              stress_cross[cov_l_q[0]][cov_stream_q[0]][cov_delta_q[0]][cov_ready_q[0]]++;
            end
            first_valid_cycle_log.push_back(first_valid_cycle_q[0]);
            consume_cycle_log.push_back(cycle);
            first_valid_latency_log.push_back(first_valid_cycle_q[0] - accept_cycle_q[0]);
            consume_latency_log.push_back(latency);
            output_stall_log.push_back(output_stall_total_q[0]);
            queued_log.push_back(queued_q[0]);
            backlog_log.push_back(backlog_q[0]);
            input_stall_log.push_back(input_stall_q[0]);
            output_stall_flag_log.push_back(output_stall_q[0]);
            consume_data_log.push_back(vif.o_data);
            consume_l_log.push_back(cov_l_q[0]);
            consume_count++;
            if (unconsumed_words >= packet_words_q[0])
              unconsumed_words -= packet_words_q[0];
            else
              unconsumed_words = 0;
            accept_cycle_q.delete(0);
            first_valid_cycle_q.delete(0);
            queued_q.delete(0);
            backlog_q.delete(0);
            lat_stall_q.delete(0);
            input_stall_q.delete(0);
            output_stall_q.delete(0);
            output_stall_total_q.delete(0);
            cov_l_q.delete(0);
            cov_stream_q.delete(0);
            cov_delta_q.delete(0);
            cov_ready_q.delete(0);
            cov_legal_q.delete(0);
            packet_words_q.delete(0);
            if (pending_after_consume == 0)
              presentation_backlog = 1'b0;
          end
        end
        if (unconsumed_words == 0)
          stall_backlog = 1'b0;
        prev_ovalid = ov;
        prev_output_data = vif.o_data;
      end
    endtask

    task run_phase(uvm_phase phase);
      fork
        forever begin
          @(vif.i_rst_n);
          if (vif.i_rst_n === 1'b0)
            clear_model();
        end
      join_none
      forever begin
        @(posedge vif.i_clk);
        cycle++;
        sample();
      end
    endtask

    function void report_phase(uvm_phase phase);
      int fh;
      bit first;
      int unsigned count;
      super.report_phase(phase);
      if (prev_input_stalling)
        record_stall(1'b0, current_input_stall_cycles);
      if (prev_output_stalling)
        record_stall(1'b1, current_output_stall_cycles);
      if (accept_cycle_q.size() != 0) begin
        errors++;
        `uvm_error("SYSMON", $sformatf("%0d completed input packet(s) had no output", accept_cycle_q.size()))
      end
      if (accept_packet_count == consume_count && accept_cycle_q.size() == 0)
        bin_ordering[0]++;
      else
        bin_ordering[1]++;
      fh = $fopen(cov_file, "w");
      if (fh == 0) begin
        `uvm_error("SYSMON", $sformatf("cannot open %s", cov_file))
        return;
      end
      $fwrite(fh, "{\n  \"tool\": \"system_mon\",\n  \"seed\": %0d,\n  \"coverpoints\": {\n", seed);
      $fwrite(fh, "    \"sys_ordering_count\": {\"equal\": %0d, \"mismatch\": %0d},\n", bin_ordering[0], bin_ordering[1]);
      $fwrite(fh, "    \"sys_ordering_x_stall\": {\"no_stall\": %0d, \"input_only\": %0d, \"output_only\": %0d, \"both\": %0d},\n",
              bin_ordering_cross[0], bin_ordering_cross[1], bin_ordering_cross[2], bin_ordering_cross[3]);
      $fwrite(fh, "    \"sys_latency\": {\"eq4\": %0d, \"gt4_queued\": %0d, \"gt4_stalled\": %0d, \"gt4_other\": %0d, \"lt4\": %0d},\n",
              bin_latency[0], bin_latency[1], bin_latency[2], bin_latency[3], bin_latency[4]);
      $fwrite(fh, "    \"sys_stall_duration\": {\"short\": %0d, \"long\": %0d, \"very_long\": %0d},\n",
              bin_stall_duration[0], bin_stall_duration[1], bin_stall_duration[2]);
      $fwrite(fh, "    \"sys_stall_cross\": {\"input_short\": %0d, \"input_long\": %0d, \"input_very_long\": %0d, \"output_short\": %0d, \"output_long\": %0d, \"output_very_long\": %0d},\n",
              bin_stall_cross[0], bin_stall_cross[1], bin_stall_cross[2],
              bin_stall_cross[3], bin_stall_cross[4], bin_stall_cross[5]);
      $fwrite(fh, "    \"sys_stress_length\": {");
      for (int unsigned l = 1; l <= 37; l++)
        $fwrite(fh, "%s\"%0d\": %0d", (l > 1) ? ", " : "", l, bin_length[l]);
      $fwrite(fh, "},\n    \"sys_stress_stream\": {");
      for (int unsigned s = 1; s <= 32; s++)
        $fwrite(fh, "%s\"%0d\": %0d", (s > 1) ? ", " : "", s, bin_stream[s]);
      $fwrite(fh, "},\n    \"sys_stress_seq_delta\": {\"eq_plus1\": %0d, \"gap\": %0d, \"duplicate\": %0d, \"backward\": %0d, \"first\": %0d},\n",
              bin_delta[0], bin_delta[1], bin_delta[2], bin_delta[3], bin_delta[4]);
      if (stress_coverage)
        $fwrite(fh, "    \"sys_stress_ready\": {\"hold1\": %0d, \"hold0\": %0d, \"toggle\": %0d, \"random\": %0d},\n",
                bin_ready[0], bin_ready[1], bin_ready[2], bin_ready[3]);
      else
        $fwrite(fh, "    \"sys_stress_ready\": {\"hold1\": %0d, \"hold0\": %0d, \"toggle\": %0d, \"random\": %0d}\n",
                bin_ready[0], bin_ready[1], bin_ready[2], bin_ready[3]);
      if (stress_coverage) begin
        first = 1'b1;
        $fwrite(fh, "    \"sys_stress_cross\": {");
        for (int unsigned l = 1; l <= 37; l++) begin
          for (int unsigned s = 1; s <= 32; s++) begin
            for (int unsigned d = 0; d < 4; d++) begin
              for (int unsigned r = 0; r < 4; r++) begin
                count = stress_cross[l][s][d][r];
                $fwrite(fh, "%s\"L%0d_s%0d_d%0d_r%0d\": %0d",
                        first ? "" : ", ", l, s, d, r, count);
                first = 1'b0;
              end
            end
          end
        end
        $fwrite(fh, "}\n");
      end
      $fwrite(fh, "  }\n}\n");
      $fclose(fh);
      `uvm_info("SYSMON", $sformatf("done: inputs=%0d outputs=%0d errors=%0d cross_hits=%0d cov=%s",
                accept_packet_count, consume_count, errors, stress_cross_hits, cov_file), UVM_LOW)
    endfunction
  endclass

endpackage
