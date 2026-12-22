// flowctl_mon.sv — flow-control monitor for the feature group
// (vplan VP-03/04/05/10/15/19/20). Samples ONLY the DUT top-level ports at
// every rising edge and implements:
//   - a buffer fill model written from docs/spec.md SPEC-2.2: buffered words
//     = accepted words whose packet has not yet been consumed on the output
//     side (o_valid && i_ready at a rising edge, SPEC-4.4); a consumption
//     frees the whole packet (2 header + n payload words); o_ready must read
//     1 exactly when fewer than 256 words are buffered and 0 exactly when
//     256 are buffered, reflected from the following cycle (SPEC-2.2);
//   - functional coverage bins for the group's vplan rows;
//   - a consume log for test-body throughput checks.
// Any mismatch is reported with `uvm_error` (never weakened): a DUT
// disagreement with the spec is reported via bugs/BUG-NNN.md.
package ph_flowctl_mon_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import ph_flowctl_item_pkg::*;
  import ph_vif_pkg::*;

  class flowctl_mon extends uvm_component;
    virtual packet_if vif;

    int unsigned cycle;
    int unsigned errors;

    // ---- fill model state (SPEC-2.2) ----
    int unsigned fill;                  // buffered words during the current cycle
    int unsigned word_idx;              // index of the next expected word in the packet
    int unsigned completed_wc[$];       // word counts of completed, unconsumed packets
    int unsigned inter_gap_of_completed[$]; // inter-packet input gap per completed packet
    int unsigned prev_accept_cycle;
    bit          have_prev_accept;
    int unsigned prev_word_idx;
    bit          prev_word_last;
    int unsigned prev_pkt_last_cycle;
    bit          have_prev_pkt_last;
    int unsigned cur_pkt_inter_gap;
    bit          cur_pkt_inter_gap_valid;
    int unsigned prev_consume_cycle;
    bit          have_prev_consume;
    int unsigned last_ovalid_cycle;
    bit          have_last_ovalid;
    bit          consume_while_full_prev;

    // ---- observables for test-body checks ----
    int unsigned accept_count;
    int unsigned consume_count;
    int unsigned stall_cycles;          // cycles with i_valid=1 && o_ready=0 (out of reset)
    bit [31:0]   last_accept_data;
    int unsigned consume_cycle_log[$];
    int unsigned consume_n_log[$];
    int unsigned consume_interval_log[$];
    int unsigned consume_ig_log[$];

    // ---- coverage bins (vplan rows of the flow-control group) ----
    int unsigned bin_iv_or[4];          // VP-03: {i_valid,o_ready} = 00,01,10,11
    int unsigned bin_fill[6];           // VP-04: fill 0,1,254,255,256,>256
    int unsigned bin_full_offered;      // VP-04: cycles o_ready=0 && i_valid=1 (offered while full)
    int unsigned bin_ready_full0;       // VP-04: cycles fill=256 && o_ready=0
    int unsigned bin_ready_release1;    // VP-04: cycle after consume-while-full with o_ready=1
    int unsigned bin_gap_len[7];        // VP-05: gap 0,1,2,3,4-15,16-255,>256
    int unsigned bin_gap_pos[3];        // VP-05: gap position header/payload/between
    int unsigned bin_gap_cross[3][7];   // VP-05: position x length
    int unsigned bin_ready_pat[4];      // VP-10: i_ready pattern hold1/hold0/toggle/random
    int unsigned bin_bubble[3];         // VP-10: o_valid=0 cycles between o_valid=1: 1,2,>2
    int unsigned bin_inter_gap[3];      // VP-20: inter-packet input gap 0,1,>1
    int unsigned bin_interval_eq[11];   // VP-15: consume interval == 2+n, per n=1..10
    int unsigned bin_interval_lt[11];   // VP-15: interval < 2+n
    int unsigned bin_interval_gt[11];   // VP-15: interval > 2+n
    int unsigned bin_x_ready_fill[4][2];// VP-19: i_ready pattern x {not full, full}
    int unsigned bin_x_inter_bubble[3][3]; // VP-20: inter-packet gap class x bubble class

    // ---- config ----
    int unsigned seed;
    string       cov_file;
    bit          trace;

    `uvm_component_utils_begin(flowctl_mon)
    `uvm_field_int(seed, UVM_ALL_ON)
    `uvm_component_utils_end

    function new(string name, uvm_component parent);
      super.new(name, parent);
      cycle = 0;
      errors = 0;
      fill = 0;
      word_idx = 0;
      prev_accept_cycle = 0;
      have_prev_accept = 0;
      prev_word_idx = 0;
      prev_word_last = 0;
      prev_pkt_last_cycle = 0;
      have_prev_pkt_last = 0;
      cur_pkt_inter_gap = 0;
      cur_pkt_inter_gap_valid = 0;
      prev_consume_cycle = 0;
      have_prev_consume = 0;
      last_ovalid_cycle = 0;
      have_last_ovalid = 0;
      consume_while_full_prev = 0;
      accept_count = 0;
      consume_count = 0;
      stall_cycles = 0;
      last_accept_data = 0;
      seed = 1;
      cov_file = "flowctl_cov.json";
      trace = 0;
      for (int i = 0; i < 4; i++) begin
        bin_iv_or[i] = 0;
        bin_ready_pat[i] = 0;
        for (int j = 0; j < 2; j++) bin_x_ready_fill[i][j] = 0;
      end
      for (int i = 0; i < 6; i++) bin_fill[i] = 0;
      for (int i = 0; i < 7; i++) begin
        bin_gap_len[i] = 0;
        for (int j = 0; j < 3; j++) bin_gap_cross[j][i] = 0;
      end
      for (int i = 0; i < 3; i++) begin
        bin_gap_pos[i] = 0;
        bin_bubble[i] = 0;
        bin_inter_gap[i] = 0;
        for (int j = 0; j < 3; j++) bin_x_inter_bubble[i][j] = 0;
      end
      for (int i = 0; i < 11; i++) begin
        bin_interval_eq[i] = 0;
        bin_interval_lt[i] = 0;
        bin_interval_gt[i] = 0;
      end
      bin_full_offered = 0;
      bin_ready_full0 = 0;
      bin_ready_release1 = 0;
    endfunction

    function void build_phase(uvm_phase phase);
      int tmp;
      string s;
      super.build_phase(phase);
      vif = ph_vif_pkg::vif;
      if (vif == null)
        `uvm_fatal("FCMON", "no vif")
      if ($value$plusargs("SEED=%d", tmp)) seed = tmp;
      if ($value$plusargs("FC_COV_FILE=%s", s)) cov_file = s;
      if ($value$plusargs("FC_TRACE=%d", tmp)) trace = (tmp != 0);
    endfunction

    function int unsigned pending_packets();
      return completed_wc.size();
    endfunction

    function int unsigned gap_len_bin(int unsigned g);
      if      (g == 0)   return 0;
      else if (g == 1)   return 1;
      else if (g == 2)   return 2;
      else if (g == 3)   return 3;
      else if (g <= 15)  return 4;
      else if (g <= 255) return 5;
      else               return 6;
    endfunction

    // returns -1 when the fill value has no dedicated bin (2..253)
    function int gap_fill_bin(int unsigned f);
      if      (f == 0)   return 0;
      else if (f == 1)   return 1;
      else if (f == 254) return 2;
      else if (f == 255) return 3;
      else if (f == 256) return 4;
      else if (f > 256)  return 5;
      else               return -1;
    endfunction

    function void clear_model();
      fill = 0;
      word_idx = 0;
      completed_wc.delete();
      inter_gap_of_completed.delete();
      have_prev_accept = 0;
      have_prev_pkt_last = 0;
      cur_pkt_inter_gap_valid = 0;
      have_prev_consume = 0;
      have_last_ovalid = 0;
      consume_while_full_prev = 0;
    endfunction

    task run_phase(uvm_phase phase);
      // asynchronous reset assertion clears the model immediately (SPEC-1.2/7.5)
      fork
        forever begin
          @(vif.i_rst_n);
          if (vif.i_rst_n === 1'b0) clear_model();
        end
      join_none
      forever begin
        @(posedge vif.i_clk);
        cycle++;
        sample();
      end
    endtask

    task sample();
      bit accepts, consumes;
      bit iv, or_, ov, ir;
      int unsigned fill_at_cycle;
      int unsigned next_fill;
      int unsigned wc;
      iv = (vif.i_valid === 1'b1);
      or_ = (vif.o_ready === 1'b1);
      ov = (vif.o_valid === 1'b1);
      ir = (vif.i_ready === 1'b1);
      accepts  = (vif.i_rst_n === 1'b1) && iv && or_;
      consumes = (vif.i_rst_n === 1'b1) && ov && ir;
      fill_at_cycle = fill;

      if (trace)
        $display("FCTRACE cycle=%0d rst_n=%b i_valid=%b o_ready=%b i_last=%b o_valid=%b i_ready=%b accept=%0d consume=%0d fill=%0d i_data=%h",
                 cycle, vif.i_rst_n, iv, or_, (vif.i_last === 1'b1), ov, ir,
                 accepts, consumes, fill_at_cycle, vif.i_data);

      if (vif.i_rst_n === 1'b1) begin
        // ---- SPEC-2.2: o_ready = 1 iff fewer than 256 words buffered ----
        if (vif.o_ready !== ((fill_at_cycle < 256) ? 1'b1 : 1'b0)) begin
          errors++;
          `uvm_error("FCMON", $sformatf(
            "cycle %0d: o_ready=%b but SPEC-2.2 expects %b (buffered words=%0d)",
            cycle, vif.o_ready, (fill_at_cycle < 256), fill_at_cycle))
        end
        // ---- per-cycle coverage ----
        bin_iv_or[(iv ? 2 : 0) + (or_ ? 1 : 0)]++;
        begin
          int fb = gap_fill_bin(fill_at_cycle);
          if (fb >= 0) bin_fill[fb]++;
        end
        if (!or_ && iv) bin_full_offered++;
        if (fill_at_cycle == 256 && !or_) bin_ready_full0++;
        if (consume_while_full_prev && or_) bin_ready_release1++;
        bin_ready_pat[g_ready_pattern % 4]++;
        bin_x_ready_fill[g_ready_pattern % 4][(fill_at_cycle < 256) ? 0 : 1]++;
        if (iv && !or_) stall_cycles++;
        // o_valid bubble tracking (VP-10) and inter-gap x bubble cross (VP-20)
        if (ov) begin
          if (have_last_ovalid && cycle > last_ovalid_cycle + 1) begin
            int unsigned bub = cycle - last_ovalid_cycle - 1;
            int unsigned bb = (bub == 1) ? 0 : ((bub == 2) ? 1 : 2);
            bin_bubble[bb]++;
            if (inter_gap_of_completed.size() > 0) begin
              int unsigned ig = inter_gap_of_completed[0];
              int unsigned igc = (ig == 0) ? 0 : ((ig == 1) ? 1 : 2);
              bin_x_inter_bubble[igc][bb]++;
            end
          end
          last_ovalid_cycle = cycle;
          have_last_ovalid = 1;
        end
      end

      // ---- edge event processing (updates the model for the next cycle) ----
      if (vif.i_rst_n === 1'b0) begin
        clear_model();
      end else begin
        consume_while_full_prev = consumes && (fill_at_cycle == 256);
        next_fill = fill_at_cycle;
        if (accepts) begin
          accept_count++;
          last_accept_data = vif.i_data;
          if (have_prev_accept) begin
            int unsigned g = (cycle > prev_accept_cycle) ? (cycle - prev_accept_cycle - 1) : 0;
            int unsigned gl = gap_len_bin(g);
            int unsigned gp = prev_word_last ? 2 : ((prev_word_idx <= 1) ? 0 : 1);
            bin_gap_len[gl]++;
            bin_gap_pos[gp]++;
            bin_gap_cross[gp][gl]++;
          end
          prev_accept_cycle = cycle;
          have_prev_accept = 1;
          prev_word_idx = word_idx;
          prev_word_last = (vif.i_last === 1'b1);
          if (word_idx == 0) begin
            if (have_prev_pkt_last) begin
              int unsigned ig = (cycle > prev_pkt_last_cycle) ? (cycle - prev_pkt_last_cycle - 1) : 0;
              cur_pkt_inter_gap = ig;
              cur_pkt_inter_gap_valid = 1;
              bin_inter_gap[(ig == 0) ? 0 : ((ig == 1) ? 1 : 2)]++;
            end else begin
              cur_pkt_inter_gap = 0;
              cur_pkt_inter_gap_valid = 0;
            end
          end
          next_fill++;
          if (vif.i_last === 1'b1) begin
            completed_wc.push_back(word_idx + 1);
            inter_gap_of_completed.push_back(cur_pkt_inter_gap_valid ? cur_pkt_inter_gap : 0);
            prev_pkt_last_cycle = cycle;
            have_prev_pkt_last = 1;
            word_idx = 0;
            cur_pkt_inter_gap_valid = 0;
          end else begin
            word_idx++;
          end
        end
        if (consumes) begin
          consume_count++;
          if (completed_wc.size() == 0) begin
            errors++;
            `uvm_error("FCMON", $sformatf(
              "cycle %0d: output word consumed but no completed input packet is pending", cycle))
          end else begin
            wc = completed_wc[0];
            completed_wc.pop_front();
            begin
              int unsigned n = (wc >= 2) ? (wc - 2) : 0;
              int unsigned ig = inter_gap_of_completed[0];
              inter_gap_of_completed.pop_front();
              consume_cycle_log.push_back(cycle);
              consume_n_log.push_back(n);
              consume_ig_log.push_back(ig);
              if (have_prev_consume) begin
                int unsigned ivl = cycle - prev_consume_cycle;
                consume_interval_log.push_back(ivl);
                if (ig == 0 && n >= 1 && n <= 10) begin
                  if (ivl == 2 + n)      bin_interval_eq[n]++;
                  else if (ivl < 2 + n)  bin_interval_lt[n]++;
                  else                   bin_interval_gt[n]++;
                end
              end else begin
                consume_interval_log.push_back(0);
              end
              prev_consume_cycle = cycle;
              have_prev_consume = 1;
            end
            next_fill = (next_fill >= wc) ? (next_fill - wc) : 0;
          end
        end
        fill = next_fill;
      end
    endtask

    // ---- coverage JSON writer ----
    function void report_phase(uvm_phase phase);
      int fh;
      super.report_phase(phase);
      fh = $fopen(cov_file, "w");
      if (fh == 0) begin
        `uvm_error("FCMON", $sformatf("cannot open %s for writing", cov_file))
        return;
      end
      $fwrite(fh, "{\n  \"tool\": \"flowctl_mon\",\n  \"seed\": %0d,\n  \"coverpoints\": {\n", seed);
      $fwrite(fh, "    \"fc_iv_x_or\": {\"00\": %0d, \"01\": %0d, \"10\": %0d, \"11\": %0d},\n",
              bin_iv_or[0], bin_iv_or[1], bin_iv_or[2], bin_iv_or[3]);
      $fwrite(fh, "    \"fc_fill\": {\"f0\": %0d, \"f1\": %0d, \"f254\": %0d, \"f255\": %0d, \"f256\": %0d, \"fgt256\": %0d},\n",
              bin_fill[0], bin_fill[1], bin_fill[2], bin_fill[3], bin_fill[4], bin_fill[5]);
      $fwrite(fh, "    \"fc_full_offered\": {\"cycles\": %0d},\n", bin_full_offered);
      $fwrite(fh, "    \"fc_ready_after_full\": {\"full0\": %0d, \"release1\": %0d},\n",
              bin_ready_full0, bin_ready_release1);
      $fwrite(fh, "    \"fc_gap_len\": {\"g0\": %0d, \"g1\": %0d, \"g2\": %0d, \"g3\": %0d, \"g4_15\": %0d, \"g16_255\": %0d, \"gt256\": %0d},\n",
              bin_gap_len[0], bin_gap_len[1], bin_gap_len[2], bin_gap_len[3],
              bin_gap_len[4], bin_gap_len[5], bin_gap_len[6]);
      $fwrite(fh, "    \"fc_gap_pos\": {\"header\": %0d, \"payload\": %0d, \"between\": %0d},\n",
              bin_gap_pos[0], bin_gap_pos[1], bin_gap_pos[2]);
      $fwrite(fh, "    \"fc_gap_cross\": {\"header_g0\": %0d, \"header_g1\": %0d, \"header_g2\": %0d, \"header_g3\": %0d, \"header_g4_15\": %0d, \"header_g16_255\": %0d, \"header_gt256\": %0d, \"payload_g0\": %0d, \"payload_g1\": %0d, \"payload_g2\": %0d, \"payload_g3\": %0d, \"payload_g4_15\": %0d, \"payload_g16_255\": %0d, \"payload_gt256\": %0d, \"between_g0\": %0d, \"between_g1\": %0d, \"between_g2\": %0d, \"between_g3\": %0d, \"between_g4_15\": %0d, \"between_g16_255\": %0d, \"between_gt256\": %0d},\n",
              bin_gap_cross[0][0], bin_gap_cross[0][1], bin_gap_cross[0][2], bin_gap_cross[0][3],
              bin_gap_cross[0][4], bin_gap_cross[0][5], bin_gap_cross[0][6],
              bin_gap_cross[1][0], bin_gap_cross[1][1], bin_gap_cross[1][2], bin_gap_cross[1][3],
              bin_gap_cross[1][4], bin_gap_cross[1][5], bin_gap_cross[1][6],
              bin_gap_cross[2][0], bin_gap_cross[2][1], bin_gap_cross[2][2], bin_gap_cross[2][3],
              bin_gap_cross[2][4], bin_gap_cross[2][5], bin_gap_cross[2][6]);
      $fwrite(fh, "    \"fc_ready_pattern\": {\"hold1\": %0d, \"hold0\": %0d, \"toggle\": %0d, \"random\": %0d},\n",
              bin_ready_pat[0], bin_ready_pat[1], bin_ready_pat[2], bin_ready_pat[3]);
      $fwrite(fh, "    \"fc_bubble\": {\"eq1\": %0d, \"eq2\": %0d, \"gt2\": %0d},\n",
              bin_bubble[0], bin_bubble[1], bin_bubble[2]);
      $fwrite(fh, "    \"fc_inter_pkt_gap\": {\"g0\": %0d, \"g1\": %0d, \"gt1\": %0d},\n",
              bin_inter_gap[0], bin_inter_gap[1], bin_inter_gap[2]);
      $fwrite(fh, "    \"fc_interval_eq_2pn\": {");
      for (int n = 1; n <= 10; n++) $fwrite(fh, "%s\"n%0d\": %0d", (n > 1) ? ", " : "", n, bin_interval_eq[n]);
      $fwrite(fh, "},\n");
      $fwrite(fh, "    \"fc_interval_lt_2pn\": {");
      for (int n = 1; n <= 10; n++) $fwrite(fh, "%s\"n%0d\": %0d", (n > 1) ? ", " : "", n, bin_interval_lt[n]);
      $fwrite(fh, "},\n");
      $fwrite(fh, "    \"fc_interval_gt_2pn\": {");
      for (int n = 1; n <= 10; n++) $fwrite(fh, "%s\"n%0d\": %0d", (n > 1) ? ", " : "", n, bin_interval_gt[n]);
      $fwrite(fh, "},\n");
      $fwrite(fh, "    \"fc_x_ready_fill\": {\"hold1_notfull\": %0d, \"hold1_full\": %0d, \"hold0_notfull\": %0d, \"hold0_full\": %0d, \"toggle_notfull\": %0d, \"toggle_full\": %0d, \"random_notfull\": %0d, \"random_full\": %0d},\n",
              bin_x_ready_fill[0][0], bin_x_ready_fill[0][1], bin_x_ready_fill[1][0], bin_x_ready_fill[1][1],
              bin_x_ready_fill[2][0], bin_x_ready_fill[2][1], bin_x_ready_fill[3][0], bin_x_ready_fill[3][1]);
      $fwrite(fh, "    \"fc_x_inter_bubble\": {\"g0_b1\": %0d, \"g0_b2\": %0d, \"g0_bgt2\": %0d, \"g1_b1\": %0d, \"g1_b2\": %0d, \"g1_bgt2\": %0d, \"gt1_b1\": %0d, \"gt1_b2\": %0d, \"gt1_bgt2\": %0d}\n",
              bin_x_inter_bubble[0][0], bin_x_inter_bubble[0][1], bin_x_inter_bubble[0][2],
              bin_x_inter_bubble[1][0], bin_x_inter_bubble[1][1], bin_x_inter_bubble[1][2],
              bin_x_inter_bubble[2][0], bin_x_inter_bubble[2][1], bin_x_inter_bubble[2][2]);
      $fwrite(fh, "  }\n}\n");
      $fclose(fh);
      `uvm_info("FCMON", $sformatf(
        "flowctl mon done: cycle=%0d accepts=%0d consumes=%0d stall_cycles=%0d errors=%0d cov=%s",
        cycle, accept_count, consume_count, stall_cycles, errors, cov_file), UVM_LOW)
    endfunction
  endclass

endpackage
