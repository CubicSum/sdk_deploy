"""Reconstruct the timeline of a traced build from its compiler log.

Reads the log written by timeit.sh on stdin, one line per timed process:
"<start> <elapsed> <command>" with the start in seconds since the epoch.
Prints how long each kind of process ran, how many ran at the same time,
when no timed process ran at all (make, CMake and install overhead), and a
compact timeline. Read-only; no files are opened.
"""

import collections
import statistics
import sys

BUCKET = 0.5  # seconds per timeline cell

# timeline letters, in the order they win a cell when several kinds overlap
KINDS = collections.OrderedDict([
    ("G", "rosidl generators (Python)"),
    ("P", "other Python processes"),
    ("S", "compile s10_sdk_deploy"),
    ("C", "compile s10_control_core"),
    ("D", "compile generated drdds code"),
    ("L", "link"),
    ("O", "other compiler calls"),
])


def classify(command):
    """Return (kind, label) of a timed command."""
    words = command.split()
    if not words:
        return "O", ""
    program = words[0].rsplit("/", 1)[-1]
    if program.startswith("python"):
        script = words[1].rsplit("/", 1)[-1] if len(words) > 1 else "python"
        if script.startswith(("rosidl_generator_", "rosidl_typesupport_")):
            return "G", script
        return "P", script
    if program in ("g++", "gcc", "c++", "cc", "aarch64-linux-gnu-g++", "aarch64-linux-gnu-gcc"):
        if " -c " not in " " + command + " ":
            target = next((w for i, w in enumerate(words) if words[i - 1] == "-o" and i > 0), "")
            return "L", target.rsplit("/", 1)[-1]
        target = next((w for i, w in enumerate(words) if words[i - 1] == "-o" and i > 0), "")
        if "s10_control_core" in target:
            return "C", target.rsplit("/", 1)[-1]
        if "rl_deploy" in target or "s10_sdk_deploy" in target or "interface.dir" in target:
            return "S", target.rsplit("/", 1)[-1]
        return "D", target.rsplit("/", 1)[-1]
    return "O", program


def union_length(intervals):
    total, end = 0.0, None
    for start, stop in sorted(intervals):
        if end is None or start > end:
            total += stop - start
            end = stop
        elif stop > end:
            total += stop - end
            end = stop
    return total


def main():
    processes = []
    for line in sys.stdin:
        parts = line.rstrip("\n").split("\t", 2)
        if len(parts) != 3:
            continue
        try:
            start, elapsed = float(parts[0]), float(parts[1])
        except ValueError:
            continue
        kind, label = classify(parts[2])
        processes.append((start, start + elapsed, elapsed, kind, label))
    if not processes:
        print("no timed processes in this log")
        return

    origin = min(p[0] for p in processes)
    processes = [(s - origin, e - origin, d, k, l) for s, e, d, k, l in processes]
    span = max(p[1] for p in processes)
    busy = union_length([(s, e) for s, e, _, _, _ in processes])

    print(f"timed processes: {len(processes)}   span: {span:.1f} s   "
          f"some timed process running: {busy:.1f} s   none running: {span - busy:.1f} s")

    print()
    print("| kind | processes | sum of wall time | covered time | average parallel | longest |")
    print("|---|---|---|---|---|---|")
    for letter, name in KINDS.items():
        group = [p for p in processes if p[3] == letter]
        if not group:
            continue
        total = sum(p[2] for p in group)
        covered = union_length([(p[0], p[1]) for p in group])
        longest = max(group, key=lambda p: p[2])
        print(f"| {name} | {len(group)} | {total:.1f} s | {covered:.1f} s | "
              f"{total / covered if covered else 0:.1f} | {longest[2]:.2f} s {longest[4]} |")

    # how many timed processes run at the same time, time weighted
    boundaries = sorted({p[0] for p in processes} | {p[1] for p in processes})
    weighted = collections.Counter()
    for a, b in zip(boundaries, boundaries[1:]):
        running = sum(1 for p in processes if p[0] <= a and p[1] >= b)
        weighted[running] += b - a
    print()
    print("time with N timed processes running: " + ", ".join(
        f"{n}: {weighted[n]:.1f} s" for n in sorted(weighted)))

    # timeline: one cell per bucket; first the dominant kind, then the count
    cells = int(span / BUCKET) + 1
    kinds, counts = [" "] * cells, [" "] * cells
    for i in range(cells):
        a, b = i * BUCKET, (i + 1) * BUCKET
        running = [p for p in processes if p[0] < b and p[1] > a]
        if running:
            counts[i] = str(len(running)) if len(running) < 10 else "+"
            kinds[i] = next(letter for letter in KINDS if any(p[3] == letter for p in running))
    print()
    per_line = 20
    print(f"timeline, one cell = {BUCKET} s: kind, then number of processes running")
    for i in range(0, cells, per_line):
        print(f"{i * BUCKET:6.1f} s |{''.join(kinds[i:i + per_line])}|")
        print(f"       |{''.join(counts[i:i + per_line])}|")

    # the generators in the order they started: the serial chain of the build
    print()
    print("rosidl generators in order of start (start, wall):")
    for start, _, elapsed, kind, label in sorted((p for p in processes if p[3] == "G"), key=lambda p: p[0]):
        print(f"  {start:7.2f} s  {elapsed:5.2f} s  {label}")


if __name__ == "__main__":
    main()
