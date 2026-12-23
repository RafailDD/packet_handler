#!/bin/bash
# selfcheck.sh — mutation self-check of the formal assertions.
#
# For each assertion in ph_wrapper.sv, make a temporary copy of the wrapper
# with that single assertion broken (inverted / off-by-one) and confirm the
# tool reports a FAIL. The RTL is never modified. Run with OSS CAD Suite on
# PATH. Uses a short depth so each mutation run is quick.
#
# Usage: ./selfcheck.sh [depth]
set -u
cd "$(dirname "$0")"
DEPTH="${1:-20}"
WORK=/tmp/ph_selfcheck
rm -rf "$WORK"; mkdir -p "$WORK"
REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"

# name | python mutation on the wrapper source
run_mut() {
    local name="$1"; shift
    local py="$1"
    python3 - "$py" <<'EOF'
import sys
s = open('ph_wrapper.sv').read()
s = eval(sys.argv[1])
open('/tmp/ph_selfcheck/ph_mut.sv','w').write(s)
EOF
    cat > "$WORK/mut.sby" <<EOF
[options]
mode bmc
depth $DEPTH
timeout 600
[engines]
smtbmc boolector
[script]
read_verilog -sv -DPH_LEGAL packet_handler.v
read_verilog -sv -DPH_LEGAL ph_mut.sv
prep -top ph_wrapper
[files]
$REPO_ROOT/packet_handler.v
/tmp/ph_selfcheck/ph_mut.sv
EOF
    (cd "$WORK" && sby -f mut.sby > mut.out 2>&1)
    local st; st=$(cat "$WORK/mut/status" 2>/dev/null | head -1)
    if echo "$st" | grep -q "^FAIL"; then
        echo "OK   $name -> $st (tool reports the broken check)"
    else
        echo "BAD  $name -> $st (expected FAIL)"
    fi
}

# Each mutation breaks exactly one SPEC rule.
run_mut "SPEC-1.2 reset values" \
  "s.replace('assert (o_ready === 1\'b1);           // SPEC-1.2', 'assert (o_ready === 1\'b0);           // SPEC-1.2', 1)"
run_mut "SPEC-4.4 stall stability o_valid" \
  "s.replace('assert(o_valid === 1\'b1);            // SPEC-4.4', 'assert(o_valid === 1\'b0);            // SPEC-4.4', 1)"
run_mut "SPEC-4.4 stall stability o_data" \
  "s.replace('assert(o_data === m_d_odata);        // SPEC-4.4', 'assert(o_data !== m_d_odata);        // SPEC-4.4', 1)"
run_mut "SPEC-4.4 bubble after consume" \
  "s.replace('assert(o_valid === 1\'b0);           // SPEC-4.4', 'assert(o_valid === 1\'b1);           // SPEC-4.4', 1)"
run_mut "SPEC-5.1 packetLost one-cycle" \
  "s.replace('assert(!(o_packetLost && m_d_opacketLost));', 'assert(!(o_packetLost && !m_d_opacketLost));', 1)"
run_mut "SPEC-7.1 msgLengthError one-cycle" \
  "s.replace('assert(!(o_msgLengthError && m_d_omsgLengthError));', 'assert(!(o_msgLengthError && !m_d_omsgLengthError));', 1)"
run_mut "SPEC-7.1 msgLengthError rule" \
  "s.replace('assert(o_msgLengthError === (m_ml_v ? m_ml_e : 1\'b0));', 'assert(o_msgLengthError === (m_ml_v ? !m_ml_e : 1\'b0));', 1)"
run_mut "SPEC-5.2/5.4 packetLost rule" \
  "s.replace('assert(o_packetLost === (m_pl_v ? m_pl_e : 1\'b0));', 'assert(o_packetLost === (m_pl_v ? !m_pl_e : 1\'b0));', 1)"
run_mut "SPEC-4.5 ordering counts" \
  "s.replace('assert(m_pkt_out <= m_pkt_in);', 'assert(m_pkt_out <= m_pkt_in - 8\'d1);', 1)"
run_mut "SPEC-2.2 o_ready low side" \
  "s.replace('if (m_buf < 9\'d256) assert(o_ready === 1\'b1);        // SPEC-2.2', 'if (m_buf < 9\'d255) assert(o_ready === 1\'b1);        // SPEC-2.2', 1)"
run_mut "SPEC-2.2 o_ready while presented" \
  "s.replace('else                   assert(o_ready === 1\'b0);    // SPEC-2.2', 'else                   assert(o_ready === 1\'b1);    // SPEC-2.2', 1)"
run_mut "SPEC-2.2 buffer 268 bound" \
  "s.replace('assert(m_buf <= 9\'d268);', 'assert(m_buf <= 9\'d267);', 1)"
run_mut "SPEC-6.2 latency >= 4" \
  "s.replace('assert((m_cyc - m_qcyc[m_qhead]) >= 16\'d4);', 'assert((m_cyc - m_qcyc[m_qhead]) >= 16\'d3);', 1)"
run_mut "SPEC-6.2 latency == 4 never stalled" \
  "s.replace('assert((m_cyc - m_qcyc[m_qhead]) == 16\'d4);', 'assert((m_cyc - m_qcyc[m_qhead]) == 16\'d5);', 1)"
run_mut "SPEC-4.2 data placement" \
  "s.replace('assert(o_data === m_exp_data);', 'assert(o_data !== m_exp_data);', 1)"
