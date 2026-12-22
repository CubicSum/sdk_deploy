"""Summarise bench.sh results (TSV on stdin) as a Markdown table.

Reads the results.tsv written by bench.sh and prints, per mode, the full-build
time A and the kp/kd incremental time B (min / median / max over all rounds
that were measured without compiler tracing), and the candidate/baseline ratio
against the bounty thresholds 0.20 x A and 0.10 x B.
"""

import csv
import statistics
import sys

FULL_LIMIT = 0.20
INC_LIMIT = 0.10


def numbers(rows, column):
    values = []
    for row in rows:
        try:
            values.append(float(row[column]))
        except (KeyError, TypeError, ValueError):
            continue
    return values


def fmt(values):
    if not values:
        return "n/a"
    return "{:.2f} / {:.2f} / {:.2f}".format(min(values), statistics.median(values), max(values))


def main() -> None:
    rows = [row for row in csv.DictReader(sys.stdin, delimiter="\t")]
    measured = [row for row in rows if row.get("trace") == "0"]
    by_mode = {}
    for row in measured:
        by_mode.setdefault(row["mode"], []).append(row)

    print("| mode | rounds | A: full build, s (min / median / max) | B: kp/kd rebuild, s | jobs |")
    print("|---|---|---|---|---|")
    for mode in ("baseline", "candidate"):
        group = by_mode.get(mode, [])
        jobs = group[0]["jobs"] if group else "n/a"
        print(f"| {mode} | {len(group)} | {fmt(numbers(group, 'full_total'))} | "
              f"{fmt(numbers(group, 'inc_total'))} | {jobs} |")

    print()
    print("| mode | package | full build, s | kp/kd rebuild, s |")
    print("|---|---|---|---|")
    # results.tsv abbreviates two column names to keep the lines short
    columns = {"drdds": "drdds", "s10_control_core": "core", "s10_sdk_deploy": "s10"}
    for mode in ("baseline", "candidate"):
        group = by_mode.get(mode, [])
        for package, column in columns.items():
            print(f"| {mode} | {package} | {fmt(numbers(group, 'full_' + column))} | "
                  f"{fmt(numbers(group, 'inc_' + column))} |")

    # how much work a build is, independent of the cores it ran on
    print()
    print("| mode | CPU time of the full build, s (user + system) | CPU time of the kp/kd rebuild, s |")
    print("|---|---|---|")
    for mode in ("baseline", "candidate"):
        group = by_mode.get(mode, [])
        print(f"| {mode} | {fmt(numbers(group, 'full_cpu'))} | {fmt(numbers(group, 'inc_cpu'))} |")

    print()
    baseline = by_mode.get("baseline", [])
    candidate = by_mode.get("candidate", [])
    if not baseline:
        print("_This run built the candidate only (commit message with [quick]); there is no baseline to compare with._")
    if baseline and candidate:
        print("| metric | baseline | candidate | candidate / baseline | limit | verdict |")
        print("|---|---|---|---|---|---|")
        for name, column, limit in (("A: full build", "full_total", FULL_LIMIT),
                                    ("B: kp/kd rebuild", "inc_total", INC_LIMIT)):
            base = numbers(baseline, column)
            cand = numbers(candidate, column)
            if not base or not cand:
                continue
            typical = statistics.median(cand) / statistics.median(base)
            worst = max(cand) / min(base)
            verdict = "PASS" if worst <= limit else ("PASS (median only)" if typical <= limit else "FAIL")
            print(f"| {name} | {fmt(base)} | {fmt(cand)} | median {typical:.3f}, worst {worst:.3f} "
                  f"| <= {limit:.2f} | {verdict} |")

    print()
    print("## Files rebuilt after the kp/kd change")
    for mode in ("baseline", "candidate"):
        group = by_mode.get(mode, [])
        if not group:
            continue
        last = group[-1]
        # rows of the traced rounds have fewer columns than the measured ones
        rebuilt = [step for step in (last.get("recompiled") or "").split(";") if step]
        print(f"- {mode} (`{last['tag']}` round {last['round']}, B = {last.get('inc_total')} s): "
              f"{len(rebuilt)} build steps")
        for step in rebuilt:
            print(f"  - `{step}`")

    probes = [row for row in rows if "PROBE_FAILED" in (row.get("gains_probe") or "") or
              "MISMATCH" in (row.get("gains_probe") or "")]
    print()
    if probes:
        print(f"## Gains probe: FAILED in {len(probes)} round(s)")
        for row in probes:
            print(f"- {row['tag']} round {row['round']}: {row['gains_probe']}")
        sys.exit(1)
    print("## Gains probe: OK in every round (80 / 2 after the full build, 82 / 2.2 after the kp/kd change)")


if __name__ == "__main__":
    main()
