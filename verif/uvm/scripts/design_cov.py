#!/usr/bin/env python3
import argparse
import json
import sys
from collections import defaultdict
from pathlib import Path

METRICS = ("line", "branch", "toggle", "expr")
DUT = "packet_handler.v"
SRAM = "macros/"


def parse_args():
    parser = argparse.ArgumentParser()
    parser.add_argument("--sram", action="store_true")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--holes", type=Path, required=True)
    parser.add_argument("dats", nargs="+", type=Path)
    return parser.parse_args()


def keys_for(point):
    keys = {}
    for field in point.split(b"\x01"):
        if b"\x02" not in field:
            continue
        key, value = field.split(b"\x02", 1)
        keys[key] = value
    return keys


def key(keys, short, long):
    return keys.get(short.encode(), keys.get(long.encode(), b""))


def design_file(filename):
    normalized = filename.replace(b"\\", b"/")
    if normalized == DUT.encode() or normalized.endswith(b"/" + DUT.encode()):
        return DUT
    if normalized.startswith(b"macros/") or b"/macros/" in normalized:
        return SRAM
    return None


def read_points(paths, include_sram):
    points = {}
    for path in paths:
        with path.open("rb") as stream:
            for record_number, raw in enumerate(stream, 1):
                if not raw.startswith(b"C '"):
                    continue
                end = raw.find(b"' ", 3)
                if end < 0:
                    raise ValueError(f"{path}: malformed record {record_number}")
                point = raw[3:end]
                keys = keys_for(point)
                label = design_file(key(keys, "f", "filename"))
                if label is None or (label == SRAM and not include_sram):
                    continue
                metric = key(keys, "t", "type").decode("ascii", "replace")
                if metric not in METRICS:
                    continue
                line_text = key(keys, "l", "lineno")
                try:
                    line = int(line_text or b"0")
                    count = int(raw[end + 2:].strip())
                except ValueError as error:
                    raise ValueError(f"{path}: malformed record {record_number}") from error
                if point not in points:
                    points[point] = [0, label, metric, line]
                points[point][0] += count
    return points


def summarize(points, include_sram):
    grouped = defaultdict(list)
    for count, label, metric, line in points.values():
        grouped[(label, metric)].append((count, line))
    labels = [DUT] + ([SRAM] if include_sram else [])
    result = []
    for label in labels:
        if not any(key_label == label for key_label, _ in grouped):
            raise ValueError(f"no coverage points found for {label}")
        file_result = {"file": label, "metrics": []}
        for metric in METRICS:
            values = grouped.get((label, metric), [])
            covered = sum(count > 0 for count, _ in values)
            total = len(values)
            uncovered_lines = sorted({line for count, line in values if count == 0})
            file_result["metrics"].append({
                "metric": metric,
                "covered": covered,
                "total": total,
                "percent": round(100.0 * covered / total, 1) if total else 0.0,
                "uncovered": total - covered,
                "uncovered_lines": uncovered_lines,
            })
        result.append(file_result)
    return result


def write_holes(path, files):
    lines = ["# Design-only coverage holes", ""]
    for file_result in files:
        lines.extend([
            f"## {file_result['file']}",
            "",
            "| metric | covered | total | percent | uncovered points | unique line numbers |",
            "|---|---:|---:|---:|---:|---|",
        ])
        for metric in file_result["metrics"]:
            line_numbers = ", ".join(str(line) for line in metric["uncovered_lines"])
            lines.append(
                f"| {metric['metric']} | {metric['covered']} | {metric['total']} | "
                f"{metric['percent']:.1f} | {metric['uncovered']} | {line_numbers} |"
            )
        lines.append("")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(lines))


def main():
    args = parse_args()
    try:
        points = read_points(args.dats, args.sram)
        if not points:
            raise ValueError("no design coverage points found")
        files = summarize(points, args.sram)
    except (OSError, ValueError) as error:
        print(str(error), file=sys.stderr)
        return 1
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps({"files": files}, indent=2) + "\n")
    write_holes(args.holes, files)
    for file_result in files:
        for metric in file_result["metrics"]:
            line_numbers = ",".join(str(line) for line in metric["uncovered_lines"])
            print(
                f"{file_result['file']} {metric['metric']} "
                f"{metric['covered']}/{metric['total']} {metric['percent']:.1f}% "
                f"uncovered={metric['uncovered']} lines={line_numbers}"
            )
    return 0


if __name__ == "__main__":
    sys.exit(main())
