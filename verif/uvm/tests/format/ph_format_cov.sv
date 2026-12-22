package ph_format_cov_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import ph_vif_pkg::*;

  localparam int unsigned FMT_FIRST = 0;
  localparam int unsigned FMT_IN_ORDER = 1;
  localparam int unsigned FMT_GAP = 2;
  localparam int unsigned FMT_DUPLICATE = 3;
  localparam int unsigned FMT_BACKWARD = 4;
  localparam int unsigned FMT_WRAP_CONTINUOUS = 5;
  localparam int unsigned FMT_WRAP_GAP = 6;
  localparam int unsigned FMT_WRAP_DUPLICATE = 7;

  class fmt_cov_collector extends uvm_component;
    virtual packet_if vif;

    int unsigned len_bins[38];
    int unsigned output_len_bins[38];
    int unsigned n_bins[11];
    int unsigned output_n_bins[11];
    int unsigned pad_bins[4];
    int unsigned output_pad_bins[4];
    int unsigned header_ml_bins[3];
    int unsigned header_seq_bins[4];
    int unsigned header_stream_bins[33];
    int unsigned stream_first_bins[33];
    int unsigned stream_in_order_bins[33];
    int unsigned stream_gap_bins[33];
    int unsigned stream_duplicate_bins[33];
    int unsigned post_reset_first_bins[33];
    int unsigned behavior_bins[8];
    int unsigned timing_bins[8];
    int unsigned ready_bins[4];
    int unsigned interleave_bins[2];

    bit seen[32];
    bit [31:0] last_seq[32];
    bit post_reset[32];
    bit seen_traffic;
    int unsigned word_idx;
    int unsigned msgLength;
    int unsigned streamId;
    int unsigned payload_words;
    int unsigned last_packet_stream;
    bit have_last_packet;
    bit pending;
    int unsigned pending_behavior;
    int unsigned out_len_q[$];
    int unsigned out_n_q[$];
    int unsigned seed;
    string cov_file;

    `uvm_component_utils(fmt_cov_collector)

    function new(string name, uvm_component parent);
      super.new(name, parent);
      for (int unsigned i = 0; i < 38; i++) begin
        len_bins[i] = 0;
        output_len_bins[i] = 0;
      end
      for (int unsigned i = 0; i < 11; i++) begin
        n_bins[i] = 0;
        output_n_bins[i] = 0;
      end
      for (int unsigned i = 0; i < 4; i++) begin
        pad_bins[i] = 0;
        output_pad_bins[i] = 0;
        header_seq_bins[i] = 0;
        ready_bins[i] = 0;
      end
      for (int unsigned i = 0; i < 3; i++)
        header_ml_bins[i] = 0;
      for (int unsigned i = 0; i < 33; i++) begin
        header_stream_bins[i] = 0;
        stream_first_bins[i] = 0;
        stream_in_order_bins[i] = 0;
        stream_gap_bins[i] = 0;
        stream_duplicate_bins[i] = 0;
        post_reset_first_bins[i] = 0;
      end
      for (int unsigned i = 0; i < 8; i++) begin
        behavior_bins[i] = 0;
        timing_bins[i] = 0;
      end
      for (int unsigned i = 0; i < 2; i++)
        interleave_bins[i] = 0;
      for (int unsigned i = 0; i < 32; i++) begin
        seen[i] = 1'b0;
        last_seq[i] = 32'd0;
        post_reset[i] = 1'b0;
      end
      seen_traffic = 1'b0;
      word_idx = 0;
      msgLength = 0;
      streamId = 0;
      payload_words = 0;
      last_packet_stream = 0;
      have_last_packet = 1'b0;
      pending = 1'b0;
      pending_behavior = 0;
      seed = 1;
      cov_file = "fmt_coverage.json";
    endfunction

    function void build_phase(uvm_phase phase);
      int unsigned s;
      string f;
      super.build_phase(phase);
      vif = ph_vif_pkg::vif;
      if (vif == null)
        `uvm_fatal("FMT_COV", "no virtual interface")
      if ($value$plusargs("SEED=%d", s))
        seed = s;
      if ($value$plusargs("FMT_COV_FILE=%s", f))
        cov_file = f;
    endfunction

    function automatic bit behavior_pulses(input int unsigned behavior);
      return behavior == FMT_GAP || behavior == FMT_DUPLICATE ||
             behavior == FMT_BACKWARD || behavior == FMT_WRAP_GAP ||
             behavior == FMT_WRAP_DUPLICATE;
    endfunction

    function automatic int unsigned classify_seq(input bit [31:0] seq,
                                                  input int unsigned stream);
      bit [31:0] previous;
      previous = last_seq[stream-1];
      if (!seen[stream-1])
        return FMT_FIRST;
      if (seq == previous + 32'd1) begin
        if (previous == 32'hFFFFFFFF)
          return FMT_WRAP_CONTINUOUS;
        return FMT_IN_ORDER;
      end
      if (seq == previous) begin
        if (previous == 32'hFFFFFFFF)
          return FMT_WRAP_DUPLICATE;
        return FMT_DUPLICATE;
      end
      if (previous == 32'hFFFFFFFF && seq == 32'd2)
        return FMT_WRAP_GAP;
      if (seq > previous)
        return FMT_GAP;
      return FMT_BACKWARD;
    endfunction

    task automatic reset_state();
      word_idx = 0;
      payload_words = 0;
      pending = 1'b0;
      have_last_packet = 1'b0;
      out_len_q.delete();
      out_n_q.delete();
      for (int unsigned i = 0; i < 32; i++) begin
        seen[i] = 1'b0;
        last_seq[i] = 32'd0;
        if (seen_traffic)
          post_reset[i] = 1'b1;
      end
    endtask

    task automatic sample_ports();
      bit [31:0] seq;
      bit expected_pulse;
      int unsigned behavior;
      int unsigned L;
      int unsigned n;
      if (vif.i_rst_n !== 1'b1)
        return;
      if (pending) begin
        expected_pulse = behavior_pulses(pending_behavior);
        if (vif.o_packetLost === expected_pulse)
          timing_bins[pending_behavior]++;
        if (vif.o_packetLost === 1'b1) begin
          if (vif.i_ready === 1'b0)
            ready_bins[0]++;
          else if (vif.i_ready === 1'b1)
            ready_bins[1]++;
        end else if (vif.o_packetLost === 1'b0) begin
          if (vif.i_ready === 1'b0)
            ready_bins[2]++;
          else if (vif.i_ready === 1'b1)
            ready_bins[3]++;
        end
        pending = 1'b0;
      end
      if (vif.i_valid === 1'b1 && vif.o_ready === 1'b1) begin
        seen_traffic = 1'b1;
        if (word_idx == 0) begin
          msgLength = {vif.i_data[23:16], vif.i_data[31:24]};
          streamId = {vif.i_data[7:0], vif.i_data[15:8]};
          if (msgLength == 9)
            header_ml_bins[0]++;
          else if (msgLength == 45)
            header_ml_bins[1]++;
          else if (msgLength > 9 && msgLength < 45)
            header_ml_bins[2]++;
          if (streamId >= 1 && streamId <= 32)
            header_stream_bins[streamId]++;
          if (have_last_packet) begin
            if (streamId == last_packet_stream)
              interleave_bins[0]++;
            else
              interleave_bins[1]++;
          end
          last_packet_stream = streamId;
          have_last_packet = 1'b1;
          payload_words = 0;
          word_idx = 1;
        end else if (word_idx == 1) begin
          seq = {vif.i_data[7:0], vif.i_data[15:8], vif.i_data[23:16], vif.i_data[31:24]};
          if (seq == 32'd0)
            header_seq_bins[0]++;
          else if (seq == 32'd1)
            header_seq_bins[1]++;
          else if (seq == 32'hFFFFFFFF)
            header_seq_bins[2]++;
          else
            header_seq_bins[3]++;
          if (streamId >= 1 && streamId <= 32) begin
            behavior = classify_seq(seq, streamId);
            behavior_bins[behavior]++;
            case (behavior)
              FMT_FIRST: begin
                stream_first_bins[streamId]++;
                if (post_reset[streamId-1]) begin
                  post_reset_first_bins[streamId]++;
                  post_reset[streamId-1] = 1'b0;
                end
              end
              FMT_IN_ORDER, FMT_WRAP_CONTINUOUS: stream_in_order_bins[streamId]++;
              FMT_GAP, FMT_WRAP_GAP: stream_gap_bins[streamId]++;
              FMT_DUPLICATE, FMT_WRAP_DUPLICATE: stream_duplicate_bins[streamId]++;
              default: begin end
            endcase
            seen[streamId-1] = 1'b1;
            last_seq[streamId-1] = seq;
            pending = 1'b1;
            pending_behavior = behavior;
          end
          word_idx = 2;
        end else begin
          payload_words++;
          if (vif.i_last === 1'b1) begin
            if (msgLength >= 9 && msgLength <= 45) begin
              L = msgLength - 8;
              len_bins[L]++;
              pad_bins[L % 4]++;
              out_len_q.push_back(L);
            end else begin
              out_len_q.push_back(0);
            end
            if (payload_words >= 1 && payload_words <= 10)
              n_bins[payload_words]++;
            out_n_q.push_back(payload_words);
            word_idx = 0;
          end
        end
      end
      if (vif.o_valid === 1'b1 && out_len_q.size() != 0) begin
        L = out_len_q[0];
        n = out_n_q[0];
        if (L >= 1 && L <= 37) begin
          output_len_bins[L]++;
          output_pad_bins[L % 4]++;
        end
        if (n >= 1 && n <= 10)
          output_n_bins[n]++;
        if (vif.i_ready === 1'b1) begin
          out_len_q.delete(0);
          out_n_q.delete(0);
        end
      end
    endtask

    task run_phase(uvm_phase phase);
      fork
        forever begin
          @(posedge vif.i_clk);
          sample_ports();
        end
        forever begin
          @(vif.i_rst_n);
          if (vif.i_rst_n === 1'b0)
            reset_state();
        end
      join_none
      super.run_phase(phase);
    endtask

    function void report_phase(uvm_phase phase);
      int fh;
      super.report_phase(phase);
      fh = $fopen(cov_file, "w");
      if (fh == 0) begin
        `uvm_error("FMT_COV", $sformatf("cannot open %s", cov_file))
        return;
      end
      $fwrite(fh, "{\n  \"tool\": \"fmt_port_sampler\",\n  \"seed\": %0d,\n  \"coverpoints\": {\n", seed);
      $fwrite(fh, "    \"fmt_payload_length\": {");
      for (int unsigned i = 1; i <= 37; i++)
        $fwrite(fh, "%s\"%0d\": %0d", (i > 1) ? ", " : "", i, len_bins[i]);
      $fwrite(fh, "},\n");
      $fwrite(fh, "    \"fmt_output_length\": {");
      for (int unsigned i = 1; i <= 37; i++)
        $fwrite(fh, "%s\"%0d\": %0d", (i > 1) ? ", " : "", i, output_len_bins[i]);
      $fwrite(fh, "},\n");
      $fwrite(fh, "    \"fmt_payload_words\": {");
      for (int unsigned i = 1; i <= 10; i++)
        $fwrite(fh, "%s\"%0d\": %0d", (i > 1) ? ", " : "", i, n_bins[i]);
      $fwrite(fh, "},\n");
      $fwrite(fh, "    \"fmt_output_words\": {");
      for (int unsigned i = 1; i <= 10; i++)
        $fwrite(fh, "%s\"%0d\": %0d", (i > 1) ? ", " : "", i, output_n_bins[i]);
      $fwrite(fh, "},\n");
      $fwrite(fh, "    \"fmt_padding\": {");
      for (int unsigned i = 0; i <= 3; i++)
        $fwrite(fh, "%s\"%0d\": %0d", (i > 0) ? ", " : "", i, pad_bins[i]);
      $fwrite(fh, "},\n");
      $fwrite(fh, "    \"fmt_output_padding\": {");
      for (int unsigned i = 0; i <= 3; i++)
        $fwrite(fh, "%s\"%0d\": %0d", (i > 0) ? ", " : "", i, output_pad_bins[i]);
      $fwrite(fh, "},\n");
      $fwrite(fh, "    \"fmt_header_msg_length\": {\"min_9\": %0d, \"max_45\": %0d, \"other_legal\": %0d},\n",
              header_ml_bins[0], header_ml_bins[1], header_ml_bins[2]);
      $fwrite(fh, "    \"fmt_header_seq\": {\"zero\": %0d, \"one\": %0d, \"max\": %0d, \"other\": %0d},\n",
              header_seq_bins[0], header_seq_bins[1], header_seq_bins[2], header_seq_bins[3]);
      $fwrite(fh, "    \"fmt_header_stream_id\": {");
      for (int unsigned i = 1; i <= 32; i++)
        $fwrite(fh, "%s\"%0d\": %0d", (i > 1) ? ", " : "", i, header_stream_bins[i]);
      $fwrite(fh, "},\n");
      $fwrite(fh, "    \"fmt_stream_first\": {");
      for (int unsigned i = 1; i <= 32; i++)
        $fwrite(fh, "%s\"%0d\": %0d", (i > 1) ? ", " : "", i, stream_first_bins[i]);
      $fwrite(fh, "},\n");
      $fwrite(fh, "    \"fmt_stream_in_order\": {");
      for (int unsigned i = 1; i <= 32; i++)
        $fwrite(fh, "%s\"%0d\": %0d", (i > 1) ? ", " : "", i, stream_in_order_bins[i]);
      $fwrite(fh, "},\n");
      $fwrite(fh, "    \"fmt_stream_gap\": {");
      for (int unsigned i = 1; i <= 32; i++)
        $fwrite(fh, "%s\"%0d\": %0d", (i > 1) ? ", " : "", i, stream_gap_bins[i]);
      $fwrite(fh, "},\n");
      $fwrite(fh, "    \"fmt_stream_duplicate\": {");
      for (int unsigned i = 1; i <= 32; i++)
        $fwrite(fh, "%s\"%0d\": %0d", (i > 1) ? ", " : "", i, stream_duplicate_bins[i]);
      $fwrite(fh, "},\n");
      $fwrite(fh, "    \"fmt_post_reset_first\": {");
      for (int unsigned i = 1; i <= 32; i++)
        $fwrite(fh, "%s\"%0d\": %0d", (i > 1) ? ", " : "", i, post_reset_first_bins[i]);
      $fwrite(fh, "},\n");
      $fwrite(fh, "    \"fmt_seq_behavior\": {\"first\": %0d, \"in_order\": %0d, \"gap\": %0d, \"duplicate\": %0d, \"backward\": %0d, \"wrap_continuous\": %0d, \"wrap_gap\": %0d, \"wrap_duplicate\": %0d},\n",
              behavior_bins[0], behavior_bins[1], behavior_bins[2], behavior_bins[3],
              behavior_bins[4], behavior_bins[5], behavior_bins[6], behavior_bins[7]);
      $fwrite(fh, "    \"fmt_packetlost_timing\": {\"first\": %0d, \"in_order\": %0d, \"gap\": %0d, \"duplicate\": %0d, \"backward\": %0d, \"wrap_continuous\": %0d, \"wrap_gap\": %0d, \"wrap_duplicate\": %0d},\n",
              timing_bins[0], timing_bins[1], timing_bins[2], timing_bins[3],
              timing_bins[4], timing_bins[5], timing_bins[6], timing_bins[7]);
      $fwrite(fh, "    \"fmt_packetlost_ready\": {\"pulse_ready0\": %0d, \"pulse_ready1\": %0d, \"no_pulse_ready0\": %0d, \"no_pulse_ready1\": %0d},\n",
              ready_bins[0], ready_bins[1], ready_bins[2], ready_bins[3]);
      $fwrite(fh, "    \"fmt_interleaved_stream\": {\"same\": %0d, \"different\": %0d}\n",
              interleave_bins[0], interleave_bins[1]);
      $fwrite(fh, "  }\n}\n");
      $fclose(fh);
    endfunction
  endclass

endpackage
