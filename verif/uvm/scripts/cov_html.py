#!/usr/bin/env python3
"""cov_html.py — fallback HTML code-coverage report from Verilator
--coverage .dat files, used when verilator_coverage --annotate is not
available. Produces <outdir>/index.html with per-file line/toggle summary."""
import re
import sys
from pathlib import Path


def parse_dat(path: Path):
    """Parse a Verilator coverage .dat file -> {file: (covered_lines, total_lines)}."""
    files = {}
    cur = None
    for line in path.read_text(errors="replace").splitlines():
        if line.startswith("file "):
            cur = line[5:].strip()
            files.setdefault(cur, [0, 0])
        elif cur and re.match(r"^\d+\s+\d+", line):
            parts = line.split()
            if len(parts) >= 2:
                files[cur][1] += 1
                if parts[0] != "0":
                    files[cur][0] += 1
    return files


def main():
    dats = [Path(a) for a in sys.argv[1:-1]]
    outdir = Path(sys.argv[-1])
    outdir.mkdir(parents=True, exist_ok=True)
    agg = {}
    for d in dats:
        for f, (cov, tot) in parse_dat(d).items():
            a = agg.setdefault(f, [0, 0])
            a[0] += cov
            a[1] += tot
    rows = []
    for f in sorted(agg):
        cov, tot = agg[f]
        pct = 100.0 * cov / tot if tot else 100.0
        base = f.split("/")[-1]
        link = f'<a href="{base}">{base}</a>' if (outdir / base).exists() else f
        rows.append(f"<tr><td>{link}</td><td>{cov}</td><td>{tot}</td><td>{pct:.1f}%</td></tr>")
    html = ("<html><head><title>packet_handler code coverage (merged)</title></head><body>"
            "<h1>Code coverage merged across seeds (Verilator --coverage)</h1>"
            "<table border='1'><tr><th>file</th><th>covered lines</th><th>total lines</th><th>%</th></tr>"
            + "".join(rows) + "</table></body></html>")
    (outdir / "index.html").write_text(html)
    print(f"wrote {outdir}/index.html")


if __name__ == "__main__":
    main()
