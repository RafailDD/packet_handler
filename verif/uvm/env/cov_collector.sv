// cov_collector.sv — functional coverage. Two mechanisms:
//  - explicit bins -> coverage.json on every simulator (merged across seeds
//    by the regression script into the summary);
//  - tool-native covergroups under `ifdef PH_COVERGROUPS` (the pinned
//    simulator v5.052 supports them — see `make cov-probe`; xezim and older
//    simulators fall back to the explicit bins only).
package ph_cov_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import ph_items_pkg::*;
  import ph_vif_pkg::*;

`ifdef PH_COVERGROUPS
  // Tool-native functional coverage (the pinned simulator v5.052+ supports
  // covergroups — see `make cov-probe`). Shadow variables are updated in the
  // collector's write_* functions and sampled via the cg_ev event.
  int unsigned sh_len;      // payload length L of the completed packet
  int unsigned sh_n;        // payload word count n
  int unsigned sh_stream;   // streamId
  int          sh_delta;    // seq delta class: 0=+1, 1=gap, 2=dup, 3=back
  int          sh_ml;        // msgLength check class: 0=pass,1=low,2=high,3=mismatch
  int          sh_gap;       // i_valid gap class 0..6
  int unsigned sh_fill;     // buffer fill class 0..8 (8 = 2..253, no dedicated bin)
  int          sh_lat;      // output latency class 0=eq4, 1=gt4
  int          sh_ready;    // i_ready pattern
  bit          sh_sample;    // pulse: sample the covergroup this cycle
  event cg_ev;
  covergroup ph_cg @(cg_ev);
    cp_len:    coverpoint sh_len    { bins b[] = {[1:37]}; }
    cp_n:      coverpoint sh_n      { bins b[] = {[1:10]}; }
    cp_stream: coverpoint sh_stream { bins b[] = {[1:32]}; }
    cp_delta:  coverpoint sh_delta  { bins b[] = {[0:3]}; }
    cp_ml:     coverpoint sh_ml     { bins b[] = {[0:3]}; }
    cp_gap:    coverpoint sh_gap    { bins b[] = {[0:6]}; }
    cp_fill:   coverpoint sh_fill   { bins b[] = {[0:8]}; }
    cp_lat:    coverpoint sh_lat    { bins b[] = {[0:1]}; }
    cp_ready:  coverpoint sh_ready  { bins b[] = {[0:3]}; }
  endgroup
  ph_cg cg_inst;
`endif

  `uvm_analysis_imp_decl(_word)
  `uvm_analysis_imp_decl(_out)
  `uvm_analysis_imp_decl(_pul)
  `uvm_analysis_imp_decl(_ev)
  class cov_collector extends uvm_component;
    virtual packet_if vif;

    uvm_analysis_imp_word #(ph_word,      cov_collector) imp_word;
    uvm_analysis_imp_out  #(ph_out,       cov_collector) imp_out;
    uvm_analysis_imp_pul  #(ph_pulse,    cov_collector) imp_pul;
    uvm_analysis_imp_ev   #(ph_cov_event, cov_collector) imp_ev;

    // ---- explicit bins ----
    int unsigned bins_len[38];      // payload length L = 1..37 (from msgLength-8)
    int unsigned bins_n[11];        // payload words n = ceil(L/4) = 1..10
    int unsigned bins_lmod[4];       // L mod 4 = 0..3 (padding, SPEC-4.3)
    int unsigned bins_stream[33];   // streamId 1..32 (SPEC-3.3)
    int unsigned bins_delta[4];     // seq delta: 0=+1, 1=gap(>1), 2=duplicate, 3=backward
    int unsigned bins_ml[4];         // msgLength check: 0=pass, 1=range_low, 2=range_high, 3=count_mismatch
    int unsigned bins_pulse[3];      // 0=o_packetLost pulses, 1=o_msgLengthError pulses, 2=total
    int unsigned bins_gap[7];        // i_valid gap: 0,1,2,3,4-15,16-255,>256
    int unsigned bins_ready[4];     // i_ready pattern used: 0=hold1,1=hold0,2=toggle,3=random
    int unsigned bins_fill[8];      // unconsumed words (SPEC-2.2): 0,1,254,255,256,257-267,268,>268
    int unsigned bins_lat[2];       // output latency: 0 = exactly 4, 1 = >4 (SPEC-6.2)
    int unsigned bins_rst[4];       // reset phase exercised by the test: 0=start,1=after_traffic,2=mid_packet,3=all

    // ---- bookkeeping ----
    int unsigned prev_accept_cycle;
    bit          have_prev_accept;
    int unsigned fill;
    int unsigned word_cnt;          // payload words of the packet in progress
    int unsigned msgLength;
    int unsigned streamId;
    bit          seen[32];
    bit [31:0]   last_seq[32];
    int          ready_pattern;
    int          reset_phase;
    int unsigned seed;
    string       cov_file;

    `uvm_component_utils(cov_collector)

    function new(string name, uvm_component parent);
      super.new(name, parent);
      imp_word = new("imp_word", this);
      imp_out  = new("imp_out", this);
      imp_pul  = new("imp_pul", this);
      imp_ev   = new("imp_ev", this);
      for (int i = 0; i < 38; i++) bins_len[i] = 0;
      for (int i = 0; i < 11; i++) bins_n[i] = 0;
      for (int i = 0; i < 4; i++)  begin bins_lmod[i] = 0; bins_delta[i] = 0; bins_ml[i] = 0; bins_rst[i] = 0; end
      for (int i = 0; i < 33; i++) bins_stream[i] = 0;
      for (int i = 0; i < 3; i++)  bins_pulse[i] = 0;
      for (int i = 0; i < 7; i++)  bins_gap[i] = 0;
      for (int i = 0; i < 4; i++)  bins_ready[i] = 0;
      for (int i = 0; i < 8; i++)  bins_fill[i] = 0;
      for (int i = 0; i < 2; i++)  bins_lat[i] = 0;
      fill = 0; word_cnt = 0; msgLength = 0; streamId = 0;
      prev_accept_cycle = 0; have_prev_accept = 1'b0;
      ready_pattern = 0; reset_phase = 0; seed = 1;
      cov_file = "coverage.json";
      for (int i = 0; i < 32; i++) begin seen[i] = 1'b0; last_seq[i] = 32'h0; end
`ifdef PH_COVERGROUPS
      if (cg_inst == null) cg_inst = new();
      sh_len = 0; sh_n = 0; sh_stream = 0; sh_delta = 0; sh_ml = 0;
      sh_gap = 0; sh_fill = 0; sh_lat = 0; sh_ready = ready_pattern;
      sh_sample = 1'b0;
`endif
    endfunction

    function void build_phase(uvm_phase phase);
      int tmp;
      string s;
      super.build_phase(phase);
      vif = ph_vif_pkg::vif;
      if (vif == null)
        `uvm_fatal("COV", "no vif in config_db")
      if (uvm_config_db#(int)::get(this, "", "ready_pattern", tmp)) ready_pattern = tmp;
      if (uvm_config_db#(int)::get(this, "", "reset_phase", tmp))   reset_phase = tmp;
      if (uvm_config_db#(int)::get(this, "", "seed", tmp))          seed = tmp;
      if ($value$plusargs("COV_FILE=%s", s)) cov_file = s;
    endfunction

    task run_phase(uvm_phase phase);
      fork
        forever begin
          @(vif.i_rst_n);
          if (vif.i_rst_n === 1'b0) begin
            for (int i = 0; i < 32; i++) begin seen[i] = 1'b0; last_seq[i] = 32'h0; end
            word_cnt = 0;
            have_prev_accept = 1'b0;
          end
        end
      join_none
      super.run_phase(phase);
    endtask

    function void bin_fill(int unsigned f);
      if      (f == 0)               bins_fill[0]++;
      else if (f == 1)               bins_fill[1]++;
      else if (f == 254)             bins_fill[2]++;
      else if (f == 255)             bins_fill[3]++;
      else if (f == 256)             bins_fill[4]++;
      else if (f >= 257 && f <= 267) bins_fill[5]++;
      else if (f == 268)             bins_fill[6]++;
      else if (f > 268)              bins_fill[7]++;
      // fills 2..253 have no dedicated bin
    endfunction

    // accepted input word
    function void write_word(ph_word w);
      int unsigned gap;
      if (have_prev_accept) begin
        gap = (w.cycle > prev_accept_cycle) ? (w.cycle - prev_accept_cycle - 1) : 0;
        if      (gap == 0)          bins_gap[0]++;
        else if (gap == 1)          bins_gap[1]++;
        else if (gap == 2)          bins_gap[2]++;
        else if (gap == 3)          bins_gap[3]++;
        else if (gap <= 15)         bins_gap[4]++;
        else if (gap <= 255)        bins_gap[5]++;
        else                        bins_gap[6]++;
`ifdef PH_COVERGROUPS
        sh_gap = (gap == 0) ? 0 : (gap == 1) ? 1 : (gap == 2) ? 2 : (gap == 3) ? 3
                 : (gap <= 15) ? 4 : (gap <= 255) ? 5 : 6;
        sh_sample = 1'b1;
`endif
      end
      prev_accept_cycle = w.cycle;
      have_prev_accept = 1'b1;

      fill++;
      bin_fill(fill);

`ifdef PH_COVERGROUPS
      if (sh_sample) begin ->cg_ev; sh_sample = 1'b0; end
`endif
      if (w.pkt_index == 0) begin
        msgLength = {w.data[23:16], w.data[31:24]};
        streamId  = {w.data[7:0], w.data[15:8]};
        word_cnt  = 0;
        if (streamId >= 1 && streamId <= 32) bins_stream[streamId]++;
`ifdef PH_COVERGROUPS
        sh_stream = streamId;
`endif
      end else if (w.pkt_index == 1) begin
        bit [31:0] seq = {w.data[7:0], w.data[15:8], w.data[23:16], w.data[31:24]};
        if (streamId >= 1 && streamId <= 32 && seen[streamId-1]) begin
          bit [31:0] d = seq - last_seq[streamId-1];   // signed compare via cast
          int ds = $signed(d);
          if      (ds == 0)  bins_delta[2]++;
          else if (ds == 1)  bins_delta[0]++;
          else if (ds > 1)  bins_delta[1]++;
          else               bins_delta[3]++;
`ifdef PH_COVERGROUPS
          sh_delta = (ds == 0) ? 2 : (ds == 1) ? 0 : (ds > 1) ? 1 : 3;
          sh_sample = 1'b1;
`endif
        end
        if (streamId >= 1 && streamId <= 32) begin
          seen[streamId-1] = 1'b1;
          last_seq[streamId-1] = seq;
        end
      end else begin
        word_cnt++;
        if (w.last_) begin
          int unsigned L = (msgLength >= 8) ? (msgLength - 8) : 0;
          if (msgLength >= 9 && msgLength <= 45) begin
            if (L >= 1 && L <= 37) bins_len[L]++;
            bins_lmod[L % 4]++;
          end
          if (word_cnt >= 1 && word_cnt <= 10) bins_n[word_cnt]++;
          if      (msgLength < 9)  bins_ml[1]++;
          else if (msgLength > 45) bins_ml[2]++;
          else if (word_cnt != ((msgLength - 8) + 3) / 4) bins_ml[3]++;
          else bins_ml[0]++;
          word_cnt = 0;
`ifdef PH_COVERGROUPS
          if      (msgLength < 9)  sh_ml = 1;
          else if (msgLength > 45) sh_ml = 2;
          else if (word_cnt != ((msgLength - 8) + 3) / 4) sh_ml = 3;
          else sh_ml = 0;
          if (msgLength >= 9 && msgLength <= 45) sh_len = msgLength - 8;
          sh_n = (msgLength >= 8) ? (((msgLength - 8) + 3) / 4) : 0;
          sh_sample = 1'b1;
`endif
        end
      end
`ifdef PH_COVERGROUPS
      if (sh_sample) begin ->cg_ev; sh_sample = 1'b0; end
`endif
    endfunction

    function void write_out(ph_out o);
      // fill is decremented via write_ev (which knows the packet's word count)
    endfunction

    function void write_pul(ph_pulse p);
      if (p.kind == 0) bins_pulse[0]++;
      else            bins_pulse[1]++;
      bins_pulse[2]++;
    endfunction

    function void write_ev(ph_cov_event e);
      if (e.latency == 4) bins_lat[0]++;
      else                 bins_lat[1]++;
      // a consumption frees the whole packet (2 header + n payload words,
      // SPEC-2.2); e.n_words carries that total
      if (fill >= e.n_words) fill -= e.n_words; else fill = 0;
      bin_fill(fill);
`ifdef PH_COVERGROUPS
      sh_lat = (e.latency == 4) ? 0 : 1;
      sh_fill = (fill == 0) ? 0 : (fill == 1) ? 1 : (fill == 254) ? 2
                : (fill == 255) ? 3 : (fill == 256) ? 4
                : (fill >= 257 && fill <= 267) ? 5
                : (fill == 268) ? 6 : (fill > 268) ? 7 : 8; // 8 = 2..253 (no dedicated bin)
      sh_sample = 1'b1;
`endif
`ifdef PH_COVERGROUPS
      if (sh_sample) begin ->cg_ev; sh_sample = 1'b0; end
`endif
    endfunction

    // ---- coverage.json writer ----
    function void report_phase(uvm_phase phase);
      int fh;
      super.report_phase(phase);
      bins_ready[ready_pattern % 4]++;
      bins_rst[reset_phase % 4]++;
      fh = $fopen(cov_file, "w");
      if (fh == 0) begin
        `uvm_error("COV", $sformatf("cannot open %s for writing", cov_file))
        return;
      end
      $fwrite(fh, "{\n  \"tool\": \"ph_cov_collector\",\n  \"seed\": %0d,\n  \"coverpoints\": {\n", seed);
      $fwrite(fh, "    \"payload_len_L\": {");
      for (int i = 1; i <= 37; i++) $fwrite(fh, "%s\"%0d\": %0d", (i>1)?", ":"", i, bins_len[i]);
      $fwrite(fh, "},\n");
      $fwrite(fh, "    \"payload_words_n\": {");
      for (int i = 1; i <= 10; i++) $fwrite(fh, "%s\"%0d\": %0d", (i>1)?", ":"", i, bins_n[i]);
      $fwrite(fh, "},\n");
      $fwrite(fh, "    \"payload_len_mod4\": {");
      for (int i = 0; i <= 3; i++) $fwrite(fh, "%s\"%0d\": %0d", (i>0)?", ":"", i, bins_lmod[i]);
      $fwrite(fh, "},\n");
      $fwrite(fh, "    \"stream_id\": {");
      for (int i = 1; i <= 32; i++) $fwrite(fh, "%s\"%0d\": %0d", (i>1)?", ":"", i, bins_stream[i]);
      $fwrite(fh, "},\n");
      $fwrite(fh, "    \"seq_delta\": {\"eq_plus1\": %0d, \"gap_gt1\": %0d, \"duplicate\": %0d, \"backward\": %0d},\n",
              bins_delta[0], bins_delta[1], bins_delta[2], bins_delta[3]);
      $fwrite(fh, "    \"msg_length_check\": {\"pass\": %0d, \"range_low\": %0d, \"range_high\": %0d, \"count_mismatch\": %0d},\n",
              bins_ml[0], bins_ml[1], bins_ml[2], bins_ml[3]);
      $fwrite(fh, "    \"pulses\": {\"packet_lost\": %0d, \"msg_length_error\": %0d, \"total\": %0d},\n",
              bins_pulse[0], bins_pulse[1], bins_pulse[2]);
      $fwrite(fh, "    \"i_valid_gap\": {\"g0\": %0d, \"g1\": %0d, \"g2\": %0d, \"g3\": %0d, \"g4_15\": %0d, \"g16_255\": %0d, \"gt256\": %0d},\n",
              bins_gap[0], bins_gap[1], bins_gap[2], bins_gap[3], bins_gap[4], bins_gap[5], bins_gap[6]);
      $fwrite(fh, "    \"i_ready_pattern\": {\"hold1\": %0d, \"hold0\": %0d, \"toggle\": %0d, \"random\": %0d},\n",
              bins_ready[0], bins_ready[1], bins_ready[2], bins_ready[3]);
      $fwrite(fh, "    \"buffer_fill\": {\"f0\": %0d, \"f1\": %0d, \"f254\": %0d, \"f255\": %0d, \"f256\": %0d, \"f257_267\": %0d, \"f268\": %0d, \"fgt268\": %0d},\n",
              bins_fill[0], bins_fill[1], bins_fill[2], bins_fill[3], bins_fill[4], bins_fill[5], bins_fill[6], bins_fill[7]);
      $fwrite(fh, "    \"output_latency\": {\"eq4\": %0d, \"gt4\": %0d},\n", bins_lat[0], bins_lat[1]);
      $fwrite(fh, "    \"reset_phase\": {\"at_start\": %0d, \"after_traffic\": %0d, \"mid_packet\": %0d, \"all\": %0d}\n",
              bins_rst[0], bins_rst[1], bins_rst[2], bins_rst[3]);
      $fwrite(fh, "  }\n}\n");
      $fclose(fh);
      `uvm_info("COV", $sformatf("functional coverage written to %s", cov_file), UVM_LOW)
    endfunction

  endclass

endpackage
