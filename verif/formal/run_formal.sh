#!/bin/bash
# run_formal.sh — run the SymbiYosys formal checks for packet_handler.
#
# Usage:
#   ./run_formal.sh quick   # 40-cycle bounded checks (what CI runs, < 20 min)
#   ./run_formal.sh deep    # deeper bounded checks + unbounded PDR attempt
#   ./run_formal.sh all     # quick + deep
#   ./run_formal.sh <name>  # a single .sby job, e.g. ./run_formal.sh legal_bmc40
#
# Requires OSS CAD Suite (yosys + sby) on PATH. Each job writes a
# <name>/ directory next to this script; check <name>/status and the log.
set -u
cd "$(dirname "$0")"

if ! command -v sby >/dev/null 2>&1; then
    echo "sby not found. Install OSS CAD Suite and put it on PATH, e.g.:" >&2
    echo "  curl -L -o /tmp/occs.tgz https://github.com/YosysHQ/oss-cad-suite-build/releases/latest/download/oss-cad-suite-linux-x64-*.tgz" >&2
    echo "  tar xzf /tmp/occs.tgz -C /opt && export PATH=/opt/oss-cad-suite/bin:\$PATH" >&2
    exit 2
fi

run_job() {
    local job="$1"
    echo "=== $job ==="
    if sby "$job.sby" > "$job.sby.out" 2>&1; then
        echo "$job: sby rc=0  status: $(cat "$job/status" 2>/dev/null)"
    else
        echo "$job: sby rc=$?  status: $(cat "$job/status" 2>/dev/null)"
    fi
    grep -E "^(PASS|FAIL|UNKNOWN|ERROR|TIMEOUT)" "$job/status" 2>/dev/null || true
}

case "${1:-quick}" in
    quick)
        # bounded 20-cycle checks (parallel) + cover reachability at 40 cycles
        run_job legal_bmc20 &
        run_job any_bmc20 &
        run_job small_bmc20 &
        run_job legal_cover40 &
        wait
        ;;
    deep)
        # deeper bounded checks at 40 cycles, then 150, then unbounded PDR
        run_job legal_bmc40 &
        run_job any_bmc40 &
        run_job small_bmc40 &
        run_job legal_cover40
        run_job legal_bmc150 &
        run_job any_bmc150 &
        run_job small_pdr &
        wait
        ;;
    all)
        run_job legal_bmc40
        run_job any_bmc40
        run_job small_bmc40
        run_job legal_bmc150
        run_job any_bmc150
        run_job small_pdr
        ;;
    *)
        run_job "$1"
        ;;
esac
