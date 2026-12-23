#!/usr/bin/env python3
import json
import sys
from pathlib import Path

NON_GOAL_BINS = {
    "buffer_fill": {"fgt268"},
    "fc_fill": {"fgt268"},
    "fc_interval_lt_2pn": {f"n{i}" for i in range(1, 11)},
    "fc_interval_gt_2pn": {f"n{i}" for i in range(1, 11)},
    "fc_bubble": {"eq1"},
    "fc_x_inter_bubble": {"g0_b1", "g1_b1", "gt1_b1"},
    "sys_ordering_count": {"mismatch"},
    "sys_latency": {"gt4_other", "lt4"},
}


def main():
    if len(sys.argv) != 2:
        print(f"usage: {sys.argv[0]} COVERAGE_MERGED.json", file=sys.stderr)
        return 2
    data = json.loads(Path(sys.argv[1]).read_text())
    failed = False
    required_bins = 0
    hit_bins = 0
    for coverpoint, bins in sorted(data["coverpoints"].items()):
        excluded = NON_GOAL_BINS.get(coverpoint, set())
        required = {name: count for name, count in bins.items() if name not in excluded}
        zero = sorted(name for name, count in required.items() if count == 0)
        hit = len(required) - len(zero)
        required_bins += len(required)
        hit_bins += hit
        status = "PASS" if not zero else "FAIL"
        print(f"{status} {coverpoint}: {hit}/{len(required)} required bins hit")
        if zero:
            failed = True
            print(f"  unhit: {', '.join(zero)}")
    print(f"Required functional coverage: {hit_bins}/{required_bins} bins hit")
    if failed:
        print("FUNCTIONAL COVERAGE GOAL: FAIL")
        return 1
    print("FUNCTIONAL COVERAGE GOAL: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
