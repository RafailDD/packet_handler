#!/usr/bin/env python3
"""merge_cov.py — merge per-seed coverage.json files (written by the
coverage subscriber) into one merged JSON, and print a per-coverpoint
summary (bin hit counts and % of bins hit)."""
import json
import sys
from pathlib import Path


def merge(cov_dir: Path) -> dict:
    merged = {"tool": "ph_cov_collector", "seeds": [], "coverpoints": {}}
    files = sorted(cov_dir.glob("*_seed*.json"))
    if not files:
        # fall back to any json
        files = sorted(cov_dir.glob("*.json"))
    for f in files:
        try:
            d = json.loads(f.read_text())
        except Exception:
            continue
        merged["seeds"].append(f.name)
        for cp, bins in d.get("coverpoints", {}).items():
            tgt = merged["coverpoints"].setdefault(cp, {})
            for b, v in bins.items():
                tgt[b] = tgt.get(b, 0) + v
    return merged


def main():
    cov_dir = Path(sys.argv[1])
    out = Path(sys.argv[2])
    merged = merge(cov_dir)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(merged, indent=2) + "\n")
    print(f"- functional coverage: merged {len(merged['seeds'])} run(s) -> {out}")
    for cp, bins in merged["coverpoints"].items():
        hit = sum(1 for v in bins.values() if v > 0)
        total = len(bins)
        pct = 100.0 * hit / total if total else 100.0
        print(f"  - {cp}: {hit}/{total} bins hit ({pct:.0f}%)")


if __name__ == "__main__":
    main()
