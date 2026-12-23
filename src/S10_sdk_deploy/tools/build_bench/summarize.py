"""Summarise bench.sh results (TSV on stdin) as Markdown tables.

Reads the results.tsv written by bench.sh and prints, per tree (tag), the
full-build time A and the kp/kd incremental time B (min / median / max over
all rounds that were measured without compiler tracing) and the CPU time of
the builds; then the candidate/baseline ratio against the bounty thresholds
0.20 x A and 0.10 x B, and the same for every experiment (a tag that is
neither baseline nor candidate, for example a build with a switch off).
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


def peak(rows, column):
    """The largest value of a column (the memory a build needed at its peak)."""
    values = numbers(rows, column)
    return "{:.0f}".format(max(values)) if values else "n/a"


def verdicts(name, base, cand, limit):
    """Rows of the ratio table for one metric; base and cand are lists of seconds."""
    if not base or not cand:
        return
    typical = statistics.median(cand) / statistics.median(base)
    worst = max(cand) / min(base)
    verdict = "PASS" if worst <= limit else ("PASS (median only)" if typical <= limit else "FAIL")
    print(f"| {name} | {fmt(base)} | {fmt(cand)} | median {typical:.3f}, worst {worst:.3f} "
          f"| <= {limit:.2f} | {verdict} |")


def main() -> None:
    rows = [row for row in csv.DictReader(sys.stdin, delimiter="\t")]
    measured = [row for row in rows if row.get("trace") == "0"]
    by_tag = {}
    for row in measured:
        by_tag.setdefault(row["tag"], []).append(row)

    def of(prefix):
        return [row for tag, group in by_tag.items() if tag.startswith(prefix) for row in group]

    baseline = of("baseline")
    candidate = of("candidate")
    experiments = [(tag, group) for tag, group in by_tag.items()
                   if not tag.startswith("baseline") and not tag.startswith("candidate")]

    print("| tree | rounds | A: full build, s (min / median / max) | B: kp/kd rebuild, s | CPU of the full build, s | CPU of the kp/kd rebuild, s | peak memory of the full build, MB | jobs |")
    print("|---|---|---|---|---|---|---|---|")
    trees = [("baseline", baseline), ("candidate", candidate)] + experiments
    for name, group in trees:
        if not group:
            continue
        jobs = group[0]["jobs"]
        print(f"| {name} | {len(group)} | {fmt(numbers(group, 'full_total'))} | "
              f"{fmt(numbers(group, 'inc_total'))} | {fmt(numbers(group, 'full_cpu'))} | "
              f"{fmt(numbers(group, 'inc_cpu'))} | {peak(group, 'full_peak_mb')} | {jobs} |")

    print()
    print("| tree | package | full build, s | kp/kd rebuild, s |")
    print("|---|---|---|---|")
    # results.tsv abbreviates two column names to keep the lines short
    columns = {"drdds": "drdds", "s10_control_core": "core", "s10_sdk_deploy": "s10"}
    for name, group in trees:
        for package, column in columns.items():
            if not group:
                continue
            print(f"| {name} | {package} | {fmt(numbers(group, 'full_' + column))} | "
                  f"{fmt(numbers(group, 'inc_' + column))} |")

    print()
    if not baseline:
        print("_This run built the candidate only (commit message with [quick]); there is no baseline to compare with._")
    if baseline and (candidate or experiments):
        print("| metric | baseline | this tree | ratio | limit | verdict |")
        print("|---|---|---|---|---|---|")
        for name, group in [("candidate", candidate)] + experiments:
            if not group:
                continue
            verdicts(f"A: full build ({name})", numbers(baseline, "full_total"), numbers(group, "full_total"), FULL_LIMIT)
            verdicts(f"B: kp/kd rebuild ({name})", numbers(baseline, "inc_total"), numbers(group, "inc_total"), INC_LIMIT)

    print()
    print("## Files rebuilt after the kp/kd change")
    for name, group in trees:
        if not group:
            continue
        last = group[-1]
        # rows of the traced rounds have fewer columns than the measured ones
        rebuilt = [step for step in (last.get("recompiled") or "").split(";") if step]
        print(f"- {name} (`{last['tag']}` round {last['round']}, B = {last.get('inc_total')} s): "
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
