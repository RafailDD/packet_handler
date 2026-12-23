#!/usr/bin/env bash
# regress.sh — UVM regression driver for verif/uvm.
# Usage: scripts/regress.sh <SEEDS> <NUM_PACKETS>
# Runs the full test list for seeds 1..SEEDS on Verilator, honours
# known_failures.txt, and writes:
#   reports/summary.md              — pass/fail/known-fail/XPASS per test and seed
#   reports/cov/coverage_merged.json — functional coverage merged across seeds
#   reports/cov_html/index.html      — code coverage (Verilator --coverage), merged across seeds
# Result codes: PASS; FAIL (fails the regression); known-fail (listed in
# known_failures.txt, allowed); XPASS (fixed?) (listed but passes — fails
# the regression so the stale entry must be removed).
set -u
cd "$(dirname "$0")/.."

SEEDS=${1:-5}
NUM_PACKETS=${2:-300}
SEED_START=${SEED_START:-1}
STRESS_PACKETS=${STRESS_PACKETS:-80}
REPORTS=${REPORTS:-reports}
RUN_DIR=$REPORTS/runs
COV_DIR=$REPORTS/cov
mkdir -p "$RUN_DIR" "$COV_DIR"

TESTS="base_test smoke_test random_test \
  test_reset_outputs test_reset_async_deassert \
  test_reset_mid_header_w0 test_reset_mid_seq test_reset_mid_payload \
  test_reset_after_last test_reset_right_after_release \
  test_valid_gaps test_valid_gap_mid_packet test_valid_gaps_flowctl test_valid_while_not_ready \
  test_msglength_valid test_msglength_range_low test_msglength_range_high \
  test_msglength_count_mismatch test_msglength_error_timing \
  test_msglength_error_packet_still_emitted \
  fmt_lengths_test fmt_streams_test fmt_packetlost_test \
  fmt_packetlost_stall_test fmt_random_test test_payload_len_37 \
  test_accept_rule test_ready_independence \
  test_buffer_fill_255 test_buffer_full_256 test_buffer_full_hold \
  test_buffer_release_after_consume test_backpressure_random \
  test_output_handshake test_output_stall_hold test_output_valid_gap \
  test_throughput_input test_throughput_output_backtoback \
  test_output_backpressure test_full_buffer_plus_stall test_stall_resume \
  test_backtoback_packets test_backtoback_words \
  test_ordering_random test_latency_min_n4 test_latency_full_rate \
  test_latency_queued test_latency_stalled test_no_timeout_input test_no_timeout_output \
  test_random_stress"

TB_SRC="packet_if.sv ph_rand_pkg.sv ph_vif_pkg.sv ph_items_pkg.sv sva/port_sva.sv \
  env/tx_agent.sv env/rx_agent.sv env/status_monitor.sv \
  env/refmodel.sv env/scoreboard.sv env/cov_collector.sv env/ph_env.sv \
  seq/ph_seqs.sv seq/reset_illegal/ri_seqs.sv seq/format/ph_format_seqs.sv \
  tests/ph_tests.sv tests/reset_illegal/ri_cov_collector.sv \
  tests/reset_illegal/ri_tests.sv tests/format/ph_format_cov.sv \
  tests/format/ph_format_tests.sv \
  seq/flowctl/flowctl_item.sv seq/flowctl/flowctl_driver.sv \
  seq/flowctl/flowctl_seqs.sv \
  tests/flowctl/flowctl_mon.sv tests/flowctl/flowctl_tests.sv \
  seq/system/system_seqs.sv \
  tests/system/system_mon.sv tests/system/system_tests.sv \
  tb_top.sv"
UVM_INC="-Ibuild/uvm-core/src -Ibuild/uvm-core/src/macros"
UVM_SRC="build/uvm-core/src/uvm_pkg.sv"
DUT_SRC="../../packet_handler.v"

make deps >/dev/null

# ---- build once without code coverage for the functional regression ----
# SKIP_BUILD=1 reuses an existing obj_dir/Vtb_top (development only).
if [ "${SKIP_BUILD:-0}" != "1" ]; then
  echo "== building Verilator simulation =="
  verilator --binary -j 2 --timing -Wall -Wno-fatal -CFLAGS -O0 --top-module tb_top \
    +define+UVM_NO_DPI +define+PH_COVERGROUPS $UVM_INC $UVM_SRC $TB_SRC $DUT_SRC -o Vtb_top \
    > "$RUN_DIR/build.log" 2>&1 || { echo "BUILD FAILED"; cat "$RUN_DIR/build.log"; exit 1; }
fi

is_known_fail() {
  local t=$1 s=$2
  [ -f known_failures.txt ] || return 1
  grep -vE '^\s*(#|$)' known_failures.txt | \
    awk -v t="$t" -v s="$s" '$1==t && $2==s {found=1} END{exit !found}'
}

SUMMARY=$REPORTS/summary.md
{
  echo "# UVM regression summary (packet_handler)"
  echo
  echo "- seeds: $SEED_START..$SEEDS, num_packets(random)=$NUM_PACKETS, stress_packets=$STRESS_PACKETS"
  echo "- simulator: $(verilator --version)"
  echo
  echo "| test | seed | result |"
  echo "|---|---|---|"
} > "$SUMMARY"

overall=0
for t in $TESTS; do
  for s in $(seq "$SEED_START" "$SEEDS"); do
    log="$RUN_DIR/${t}_seed${s}.log"
    covf="$COV_DIR/${t}_seed${s}.json"
    echo "== running $t seed=$s =="
    ./obj_dir/Vtb_top +UVM_TESTNAME=$t +SEED=$s +NUM_PACKETS=$NUM_PACKETS \
      +COV_FILE=$covf +FMT_COV_FILE=$COV_DIR/fmt_${t}_seed${s}.json \
      +FC_COV_FILE=$COV_DIR/flowctl_${t}_seed${s}.json \
      +SYS_COV_FILE=$COV_DIR/sys_${t}_seed${s}.json \
      +STRESS_PACKETS=$STRESS_PACKETS > "$log" 2>&1
    if grep -q "TEST PASS" "$log" && ! grep -q "%Error" "$log"; then
      if is_known_fail "$t" "$s"; then
        # A listed test that passes is an XPASS and fails the regression so
        # the stale known-failure entry is removed rather than ignored.
        res="XPASS (fixed?)"
        overall=1
      else
        res="PASS"
      fi
    else
      if is_known_fail "$t" "$s"; then res="known-fail (known_failures.txt)"; else res="FAIL"; overall=1; fi
    fi
    echo "| $t | $s | $res |" >> "$SUMMARY"
    echo "   -> $res"
  done
done

# ---- merge functional coverage across seeds ----
echo "== merging functional coverage =="
python3 scripts/merge_cov.py "$COV_DIR" "$REPORTS/cov/coverage_merged.json" >> "$SUMMARY" 2>&1 \
  || { echo "coverage merge failed" >> "$SUMMARY"; overall=1; }

# ---- code coverage: rebuild with --coverage, rerun all seeds, merge, HTML ----
# SKIP_COV_BUILD=1 skips the (heavy) coverage build (development only).
cov_data_ok=0
if [ "${SKIP_COV_BUILD:-0}" != "1" ]; then
echo "== collecting code coverage (Verilator --coverage) =="
rm -f obj_dir/Vtb_top_cov
verilator --binary -j 2 --timing -Wall -Wno-fatal -CFLAGS -O0 --coverage --top-module tb_top \
  +define+UVM_NO_DPI +define+PH_COVERGROUPS $UVM_INC $UVM_SRC $TB_SRC $DUT_SRC -o Vtb_top_cov \
  > "$RUN_DIR/build_cov.log" 2>&1 || { echo "code-coverage build failed"; overall=1; }
fi
if [ -x obj_dir/Vtb_top_cov ]; then
  rm -f "$COV_DIR"/code_*.dat
  for t in $TESTS; do
    for s in $(seq "$SEED_START" "$SEEDS"); do
      (cd "$COV_DIR" && ../../obj_dir/Vtb_top_cov +UVM_TESTNAME=$t +SEED=$s \
        +NUM_PACKETS=$NUM_PACKETS +STRESS_PACKETS=$STRESS_PACKETS +COV_FILE=/dev/null +RI_COV_FILE=/dev/null +FMT_COV_FILE=/dev/null +FC_COV_FILE=/dev/null +SYS_COV_FILE=/dev/null > /dev/null 2>&1)
      [ -f "$COV_DIR/coverage.dat" ] && mv "$COV_DIR/coverage.dat" "$COV_DIR/code_${t}_seed${s}.dat"
    done
  done
  if ls "$COV_DIR"/code_*.dat >/dev/null 2>&1; then
    cov_data_ok=1
    mkdir -p "$REPORTS/cov_html"
    # annotated per-file sources (best effort)
    verilator_coverage --annotate "$REPORTS/cov_html" --annotate-all \
      $(ls "$COV_DIR"/code_*.dat) > "$RUN_DIR/cov_report.log" 2>&1 || true
    # HTML index with the merged per-file summary
    python3 scripts/cov_html.py $(ls "$COV_DIR"/code_*.dat) "$REPORTS/cov_html" >> "$RUN_DIR/cov_report.log" 2>&1 || true
    echo "- code coverage HTML: reports/cov_html/index.html (annotated sources in the same dir)" >> "$SUMMARY"
  fi
fi
if [ "${SKIP_COV_BUILD:-0}" != "1" ] && [ "$cov_data_ok" -eq 0 ]; then
  echo "code-coverage data missing" | tee -a "$SUMMARY"
  overall=1
fi

echo >> "$SUMMARY"
if [ $overall -eq 0 ]; then
  echo "REGRESSION RESULT: PASS (known-fails allowed per known_failures.txt)" | tee -a "$SUMMARY"
else
  echo "REGRESSION RESULT: FAIL" | tee -a "$SUMMARY"
fi
exit $overall
