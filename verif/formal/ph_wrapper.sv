// ph_wrapper.sv — black-box formal wrapper for packet_handler.
//
// Connects to the DUT exclusively through the top-level ports listed in
// SPEC-1.1 of docs/spec.md. All checks cite their SPEC section.
//
// Macros:
//   PH_LEGAL : "legal packet" configuration — adds the SPEC-3 packet-format
//              assumptions and the checks that need them (sequence model,
//              per-packet o_data watch, covers).
//   PH_SMALL : "small rules" configuration for unbounded proof attempts —
//              only the universal port rules, no data watch, no covers.
//   (neither): "any input" configuration — only the contract-boundary
//              assumptions (SPEC-7.2/7.4), checks the rules that must hold
//              for any input.
//
// Style: immediate assert/assume/cover inside clocked blocks plus helper
// registers (no SVA sequences), so free Yosys can read it.

module ph_wrapper (
    input  wire        i_clk,
    input  wire        i_rst_n,
    input  wire [31:0] i_data,
    input  wire        i_valid,
    input  wire        i_last,
    output wire        o_ready,
    output wire [295:0] o_data,
    output wire        o_valid,
    input  wire        i_ready,
    output wire        o_packetLost,
    output wire        o_msgLengthError,
    input  wire [4:0]  i_watch_stream,  // wrapper-only: stream to follow (1..32)
    input  wire [5:0]  i_watch_len      // wrapper-only: payload length to follow (1..37)
);

    packet_handler dut (
        .i_clk            (i_clk),
        .i_rst_n          (i_rst_n),
        .i_data           (i_data),
        .i_valid          (i_valid),
        .i_last           (i_last),
        .o_ready          (o_ready),
        .o_data           (o_data),
        .o_valid          (o_valid),
        .i_ready          (i_ready),
        .o_packetLost     (o_packetLost),
        .o_msgLengthError (o_msgLengthError)
    );

    // ------------------------------------------------------------------
    // Combinational views of the current cycle (sampled at the edge)
    // ------------------------------------------------------------------
    wire        w_accept  = i_valid && o_ready;                 // SPEC-2.1
    wire [15:0] w_msglen  = {i_data[23:16], i_data[31:24]};      // SPEC-3.2 (LE)
    wire [15:0] w_stream  = {i_data[7:0],   i_data[15:8]};        // SPEC-3.2 (LE)
    wire [31:0] w_seq     = {i_data[7:0], i_data[15:8],
                             i_data[23:16], i_data[31:24]};     // SPEC-3.2 (LE)
    wire [15:0] w_nexp    = (m_ml - 16'd5) / 16'd4;              // ceil((msgLength-8)/4), SPEC-3.4
    wire [319:0] w_pnew   = {m_p[287:0], i_data};                // P after this word, SPEC-4.2
    wire [8:0]  w_pres_now = (o_valid && !m_d_ovalid)
                             ? {3'd0, m_qwords[m_qhead]} : {3'd0, m_pres_words};
    wire [8:0]  w_behind  = m_buf - w_pres_now;                  // words behind a presented packet

    // ------------------------------------------------------------------
    // Helper state (asynchronously reset like the DUT)
    // ------------------------------------------------------------------
    reg         m_fp;             // past-valid for the formal model
    reg [15:0]  m_cyc;            // cycles since reset release
    reg         m_clean;          // reset released, no input offered yet
    reg         m_never_stalled; // i_ready was 1 in every cycle since reset

    reg         m_d_ivalid, m_d_ilast, m_d_iready, m_d_ovalid, m_d_oready;
    reg         m_d_accept_last;
    reg [31:0]  m_d_idata;
    reg [295:0] m_d_odata;
    reg         m_d_opacketLost, m_d_omsgLengthError;
    reg [4:0]   m_d_wstream;
    reg [5:0]   m_d_wlen;
    reg         m_stall2;         // output stalled in the previous cycle too

    reg [1:0]   m_pos;            // 0: header word 0, 1: header word 1, 2: payload
    reg [15:0]  m_ml;             // msgLength of the current packet
    reg [3:0]   m_n;              // payload words accepted so far
    reg [319:0] m_p;              // payload accumulator P (SPEC-4.2)
    reg [7:0]   m_pkt_in;         // completed input packets

    reg         m_seen;           // watched stream seen since reset (SPEC-5.5)
    reg [31:0]  m_last_seq;       // last seqNumber of the watched stream
    reg         m_pl_v;           // o_packetLost expected during this cycle
    reg         m_pl_e;           // expected value

    reg         m_ml_v;            // o_msgLengthError expected during this cycle
    reg         m_ml_e;

    reg [7:0]   m_pkt_out;        // consumed output packets
    reg [7:0]   m_pres_cnt;       // presented output packets
    reg [8:0]   m_buf;            // accepted, still unconsumed words (SPEC-2.2)
    reg [5:0]   m_pres_words;     // word count of the presented packet

    reg [15:0]  m_qcyc   [0:15];  // per completed packet: cycle of last-word acceptance
    reg [5:0]   m_qwords [0:15];  // per completed packet: total word count
    reg [5:0]   m_qhead, m_qtail;
    reg [6:0]   m_qcnt;
    reg         m_qovf;

    reg         m_following, m_checked;
    reg [7:0]   m_watch_idx;
    reg [295:0] m_exp_data;
    reg [5:0]   m_watch_L;

    // blocking next-state temps for the queue (push and pop can coincide)
    reg [5:0]   qh_nx, qt_nx;
    reg [6:0]   qc_nx;

    integer qi;

    // ------------------------------------------------------------------
    // SPEC-1.2 reset output values. Sampled at the clock edge: while
    // i_rst_n = 0 during a cycle, the outputs must be the reset values.
    // ------------------------------------------------------------------
    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            assert (o_ready === 1'b1);           // SPEC-1.2
            assert (o_valid === 1'b0);           // SPEC-1.2
            assert (o_data === 296'd0);          // SPEC-1.2
            assert (o_packetLost === 1'b0);      // SPEC-1.2
            assert (o_msgLengthError === 1'b0); // SPEC-1.2
        end
    end

    // Initial values for the model registers (step 0 of BMC).
    initial begin
        m_fp = 1'b0; m_cyc = 16'd0; m_clean = 1'b1; m_never_stalled = 1'b1;
        m_d_ivalid = 1'b0; m_d_ilast = 1'b0; m_d_iready = 1'b0;
        m_d_ovalid = 1'b0; m_d_oready = 1'b0; m_d_accept_last = 1'b0;
        m_d_idata = 32'd0; m_d_odata = 296'd0;
        m_d_opacketLost = 1'b0; m_d_omsgLengthError = 1'b0;
        m_d_wstream = 5'd0; m_d_wlen = 6'd0; m_stall2 = 1'b0;
        m_pos = 2'd0; m_ml = 16'd0; m_n = 4'd0; m_p = 320'd0; m_pkt_in = 8'd0;
        m_seen = 1'b0; m_last_seq = 32'd0; m_pl_v = 1'b0; m_pl_e = 1'b0;
        m_ml_v = 1'b0; m_ml_e = 1'b0;
        m_pkt_out = 8'd0; m_pres_cnt = 8'd0; m_buf = 9'd0; m_pres_words = 6'd0;
        m_qhead = 6'd0; m_qtail = 6'd0; m_qcnt = 7'd0; m_qovf = 1'b0;
        m_following = 1'b0; m_checked = 1'b0; m_watch_idx = 8'd0;
        m_exp_data = 296'd0; m_watch_L = 6'd0;
    end

    // ------------------------------------------------------------------
    // Main formal block (posedge-only so free Yosys async2sync accepts the
    // formal cells; the DUT keeps its asynchronous reset)
    // ------------------------------------------------------------------
    always @(posedge i_clk) begin
        m_cyc <= m_cyc + 16'd1;   // counts every cycle, reset or not
        if (!i_rst_n) begin
            m_fp <= 1'b0; m_clean <= 1'b1; m_never_stalled <= 1'b1;
            m_d_ivalid <= 1'b0; m_d_ilast <= 1'b0; m_d_iready <= 1'b0;
            m_d_ovalid <= 1'b0; m_d_oready <= 1'b0; m_d_accept_last <= 1'b0;
            m_d_idata <= 32'd0; m_d_odata <= 296'd0;
            m_d_opacketLost <= 1'b0; m_d_omsgLengthError <= 1'b0;
            m_d_wstream <= 5'd0; m_d_wlen <= 6'd0; m_stall2 <= 1'b0;
            m_pos <= 2'd0; m_ml <= 16'd0; m_n <= 4'd0; m_p <= 320'd0;
            m_pkt_in <= 8'd0;
            m_seen <= 1'b0; m_last_seq <= 32'd0; m_pl_v <= 1'b0; m_pl_e <= 1'b0;
            m_ml_v <= 1'b0; m_ml_e <= 1'b0;
            m_pkt_out <= 8'd0; m_pres_cnt <= 8'd0; m_buf <= 9'd0; m_pres_words <= 6'd0;
            m_qhead <= 6'd0; m_qtail <= 6'd0; m_qcnt <= 7'd0; m_qovf <= 1'b0;
            for (qi = 0; qi < 16; qi = qi + 1) begin
                m_qcyc[qi] <= 16'd0;
                m_qwords[qi] <= 6'd0;
            end
            m_following <= 1'b0; m_checked <= 1'b0; m_watch_idx <= 8'd0;
            m_exp_data <= 296'd0; m_watch_L <= 6'd0;
        end else begin
            // ==========================================================
            // ASSUMPTIONS — kept in this one place, each with its SPEC
            // ==========================================================

            // ASM-RST (task): clean reset at the start — i_rst_n low for the
            // first cycles, then high forever.
            if (m_cyc < 16'd2) assume(!i_rst_n);
            else               assume(i_rst_n);

            // ASM-HOLD SPEC-2.2 / SPEC-7.6: a word offered while o_ready = 0
            // is not accepted; the transmitter must hold i_valid, i_data
            // and i_last stable until it is accepted.
            if (m_fp && m_d_ivalid && !m_d_oready) begin
                assume(i_valid === 1'b1);
                assume(i_data  === m_d_idata);
                assume(i_last  === m_d_ilast);
            end

`ifdef PH_LEGAL
            // ASM-WATCH: one freely chosen stream and payload length,
            // held constant (legal subset of SPEC-3.3).
            assume(i_watch_stream >= 5'd1 && i_watch_stream <= 6'd32);
            assume(i_watch_len >= 6'd1 && i_watch_len <= 6'd37);
            if (m_fp) begin
                assume(i_watch_stream === m_d_wstream);
                assume(i_watch_len    === m_d_wlen);
            end

            // ASM-PKT SPEC-3.2/3.3/3.4/7.4: legal packet format on every
            // accepted word.
            if (w_accept) begin
                if (m_pos == 2'd0) begin
                    assume(i_last === 1'b0);                          // SPEC-7.4
                    assume(w_msglen >= 16'd9 && w_msglen <= 16'd45);  // SPEC-3.3
                    assume(w_stream == {11'd0, i_watch_stream});      // single watched stream
                end else if (m_pos == 2'd1) begin
                    assume(i_last === 1'b0);                          // SPEC-7.4
                end else begin
                    assume(i_last === ((m_n + 4'd1) == w_nexp));     // SPEC-3.4
                end
            end
`else
            // ASM-BOUND SPEC-7.2/7.4 ("any input" config): stay inside the
            // contract — framing by i_last with 1..10 payload words, no
            // i_last on a header word. msgLength / streamId / seqNumber
            // are NOT constrained.
            if (w_accept) begin
                if (m_pos != 2'd2) assume(i_last === 1'b0);          // SPEC-7.4
                else               assume(m_n <= 4'd9);              // SPEC-7.2
            end
`endif

            // ==========================================================
            // ASSERTIONS
            // ==========================================================

            // SPEC-1.2: from reset release until new input arrives the
            // outputs keep the reset values.
            if (m_fp && m_clean) begin
                assert(o_ready === 1'b1);
                assert(o_valid === 1'b0);
                assert(o_data === 296'd0);
                assert(o_packetLost === 1'b0);
                assert(o_msgLengthError === 1'b0);
            end

            // SPEC-4.4: while the output is stalled, o_valid and o_data
            // hold their values stable.
            if (m_fp && m_d_ovalid && !m_d_iready) begin
                assert(o_valid === 1'b1);            // SPEC-4.4
                assert(o_data === m_d_odata);        // SPEC-4.4
            end

            // SPEC-4.4: o_data only changes when a new packet is presented.
            if (m_fp && !o_valid)
                assert(o_data === m_d_odata);       // SPEC-4.4

            // SPEC-4.4: o_valid is 0 in the cycle after a consume.
            if (m_fp && m_d_ovalid && m_d_iready)
                assert(o_valid === 1'b0);           // SPEC-4.4

            // SPEC-5.1 / SPEC-7.1: both status outputs are one-cycle pulses.
            if (m_fp) begin
                assert(!(o_packetLost && m_d_opacketLost));       // SPEC-5.1
                assert(!(o_msgLengthError && m_d_omsgLengthError)); // SPEC-7.1
            end

            // SPEC-7.1: o_msgLengthError pulses exactly in the cycle after
            // the final word of a packet whose msgLength check fails
            // (valid for any input: framing is solely by i_last).
            if (m_fp)
                assert(o_msgLengthError === (m_ml_v ? m_ml_e : 1'b0)); // SPEC-7.1

`ifdef PH_LEGAL
            // SPEC-5.2/5.3/5.4: o_packetLost pulses exactly in the cycle
            // after the seqNumber word of a gapped packet of the watched
            // stream (wrap-around is modulo 2^32 in m_last_seq + 1).
            if (m_fp)
                assert(o_packetLost === (m_pl_v ? m_pl_e : 1'b0)); // SPEC-5.2/5.4
`endif

            // SPEC-4.5: packets come out in order, none repeated, none
            // spurious — consumed outputs never exceed completed inputs,
            // and a presented packet always has a matching input.
            if (m_fp) begin
                assert(m_pkt_out <= m_pkt_in);                   // SPEC-4.5
                if (o_valid) assert(m_pkt_out < m_pkt_in);       // SPEC-4.5
            end

            // SPEC-2.2: o_ready = 1 whenever fewer than 256 words are
            // unconsumed; while a packet is presented its own words do not
            // count and o_ready = 0 exactly when 256 further words wait
            // behind it. (While o_valid = 0 with >= 256 unconsumed words
            // the spec allows o_ready = 0 or 1, so only the < 256 side is
            // asserted there.)
            if (m_fp) begin
                if (!o_valid) begin
                    if (m_buf < 9'd256) assert(o_ready === 1'b1);        // SPEC-2.2
                end else begin
                    if (w_behind < 9'd256) assert(o_ready === 1'b1);    // SPEC-2.2
                    else                   assert(o_ready === 1'b0);    // SPEC-2.2
                end
            end

            // SPEC-2.2: a full buffer returns o_ready to 1 in the cycle
            // after a packet is consumed (checked when fewer than 256
            // words then remain unconsumed).
            if (m_fp && !m_d_oready && m_d_ovalid && m_d_iready && (m_buf < 9'd256))
                assert(o_ready === 1'b1);                               // SPEC-2.2

`ifdef PH_LEGAL
            // SPEC-2.2: legal packets never leave more than 268
            // unconsumed words.
            if (m_fp) assert(m_buf <= 9'd268);                          // SPEC-2.2
`endif

            // SPEC-6.2: latency is never below 4 cycles; exactly 4 when
            // the output was never stalled.
            if (o_valid && !m_d_ovalid && m_qcnt > 0 && !m_qovf && m_fp) begin
                assert((m_cyc - m_qcyc[m_qhead]) >= 16'd4);              // SPEC-6.2
                if (m_never_stalled)
                    assert((m_cyc - m_qcyc[m_qhead]) == 16'd4);          // SPEC-6.2
            end

`ifndef PH_SMALL
`ifdef PH_LEGAL
            // SPEC-4.2: the one followed packet (payload length
            // i_watch_len) appears bit-exact on o_data when presented,
            // including L = 37.
            if (o_valid && !m_d_ovalid && m_following && !m_checked
                && (m_pres_cnt == m_watch_idx) && m_fp) begin
                assert(o_data === m_exp_data);                           // SPEC-4.2
                m_checked <= 1'b1;
            end
`endif

            // ==========================================================
            // COVERS — each checked situation must be reachable
            // ==========================================================
            // an output packet is presented at all
            cover(m_fp && o_valid && !m_d_ovalid);
            // SPEC-4.4: the output is stalled for one / for two+ cycles
            cover(m_fp && m_d_ovalid && !m_d_iready);
            cover(m_fp && m_d_ovalid && !m_d_iready && m_stall2);
            // SPEC-2.3/SPEC-4.5: two packets back to back at the input
            cover(m_fp && m_d_accept_last && w_accept && (m_pos == 2'd0));
            // SPEC-4.5: every completed input packet was consumed, buffer empty
            cover(m_fp && !o_valid && (m_pkt_out == m_pkt_in) && (m_pkt_in > 0) && (m_buf == 0));
`ifdef PH_LEGAL
            // SPEC-4.2: followed packet of length L = 1 / 36 / 37 checked
            cover(m_following && m_checked && (m_watch_L == 6'd1));
            cover(m_following && m_checked && (m_watch_L == 6'd36));
            cover(m_following && m_checked && (m_watch_L == 6'd37));
            // SPEC-5.2: a sequence gap on the watched stream raises the pulse
            cover(m_pl_v && m_pl_e && o_packetLost);
            // SPEC-5.3: wrap-around 0xFFFFFFFF -> 0 is continuous (no pulse)
            cover(w_accept && (m_pos == 2'd1) && m_seen
                  && (w_seq == 32'd0) && (m_last_seq == 32'hFFFFFFFF));
`endif
`endif

            // ==========================================================
            // MODEL UPDATES
            // ==========================================================
            m_pl_v <= 1'b0;   // SPEC-5.4: pulse only in the cycle after
            m_ml_v <= 1'b0;   // SPEC-5.4/7.1: the accepting cycle
            qh_nx = m_qhead; qt_nx = m_qtail; qc_nx = m_qcnt;

            // input side
            if (w_accept) begin
                if (o_valid && i_ready)
                    m_buf <= (m_buf + 9'd1) - {3'd0, m_pres_words};
                else
                    m_buf <= m_buf + 9'd1;

                if (m_pos == 2'd0) begin
                    m_ml  <= w_msglen;
                    m_pos <= 2'd1;
                    m_n   <= 4'd0;
                    m_p   <= 320'd0;
                end else if (m_pos == 2'd1) begin
                    m_pos <= 2'd2;
`ifdef PH_LEGAL
                    // SPEC-5.2/5.3 model for the watched stream
                    m_pl_v     <= 1'b1;
                    m_pl_e     <= (m_seen && (w_seq != (m_last_seq + 32'd1)));
                    m_seen     <= 1'b1;
                    m_last_seq <= w_seq;
`endif
                end else begin
                    m_p <= w_pnew;
                    m_n <= m_n + 4'd1;
                    if (i_last) begin
                        m_pos    <= 2'd0;
                        m_pkt_in <= m_pkt_in + 8'd1;
                        // SPEC-7.1 model: check at final-word acceptance
                        m_ml_v <= 1'b1;
                        m_ml_e <= !((m_ml >= 16'd9) && (m_ml <= 16'd45)
                                     && ((m_n + 4'd1) == w_nexp));
                        // SPEC-6.2 latency queue push
                        if (qc_nx < 7'd16) begin
                            m_qcyc[qt_nx]   <= m_cyc;
                            m_qwords[qt_nx] <= {2'b00, m_n} + 6'd3;
                            qt_nx = qt_nx + 6'd1;
                            qc_nx = qc_nx + 7'd1;
                        end else begin
                            m_qovf <= 1'b1;
                        end
`ifdef PH_LEGAL
                        // SPEC-4.2 data watch: follow the first packet whose
                        // payload length equals i_watch_len
                        if (!m_following && ((m_ml - 16'd8) == {10'd0, i_watch_len})) begin
                            m_following <= 1'b1;
                            m_watch_idx <= m_pkt_in;
                            m_watch_L   <= i_watch_len;
                            m_exp_data  <= ((m_ml - 16'd8) == 16'd37)
                                            ? w_pnew[319:24]   // L = 37: drop 3 padding bytes
                                            : w_pnew[295:0];   // L <= 36: P mod 2^296
                        end
`endif
                    end
                end
            end

            // output side
            if (o_valid && !m_d_ovalid) begin
                m_pres_cnt <= m_pres_cnt + 8'd1;
                if (qc_nx > 0 && !m_qovf) begin
                    m_pres_words <= m_qwords[qh_nx];
                    qh_nx = qh_nx + 6'd1;
                    qc_nx = qc_nx - 7'd1;
                end
            end
            if (o_valid && i_ready) begin
                m_pkt_out  <= m_pkt_out + 8'd1;
                m_pres_words <= 6'd0;
                if (!w_accept)
                    m_buf <= m_buf - {3'd0, m_pres_words};
            end

            m_qhead <= qh_nx; m_qtail <= qt_nx; m_qcnt <= qc_nx;

            // delayed port samples
            m_d_ivalid <= i_valid;  m_d_ilast <= i_last;   m_d_iready <= i_ready;
            m_d_ovalid <= o_valid;  m_d_oready <= o_ready;
            m_d_idata  <= i_data;   m_d_odata <= o_data;
            m_d_opacketLost <= o_packetLost; m_d_omsgLengthError <= o_msgLengthError;
            m_d_wstream <= i_watch_stream; m_d_wlen <= i_watch_len;
            m_d_accept_last <= w_accept && i_last;
            m_stall2 <= m_d_ovalid && !m_d_iready;

            m_fp  <= 1'b1;
            if (i_valid)  m_clean <= 1'b0;
            if (!i_ready) m_never_stalled <= 1'b0;
        end
    end

endmodule
