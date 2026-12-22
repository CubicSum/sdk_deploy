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
    ("H", "build the precompiled header"),
    ("S", "compile rl_deploy, s10_dds_interfaces, interface"),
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
        if script == "-m" and len(words) > 2:
            script = "python -m " + words[2]
        if script.startswith(("rosidl_generator_", "rosidl_typesupport_", "rosidl_batch")):
            return "G", script
        return "P", script
    if program in ("g++", "gcc", "c++", "cc", "aarch64-linux-gnu-g++", "aarch64-linux-gnu-gcc"):
        if " -c " not in " " + command + " ":
            target = next((w for i, w in enumerate(words) if words[i - 1] == "-o" and i > 0), "")
            return "L", target.rsplit("/", 1)[-1]
        target = next((w for i, w in enumerate(words) if words[i - 1] == "-o" and i > 0), "")
        if ".gch" in target or "cmake_pch" in target:
            return "H", target.rsplit("/", 1)[-1]
        if "s10_control_core" in target:
            return "C", target.rsplit("/", 1)[-1]
        if "rl_deploy" in target or "s10_sdk_deploy" in target or "interface.dir" in target \
                or "s10_dds_interfaces" in target or "s10_policy_gains" in target:
            return "S", target.rsplit("/", 1)[-1]
        return "D", target.rsplit("/", 1)[-1]
    return "O", program


def target_of(command):
    """The CMake target a compile or link belongs to, from its -o path."""
    words = command.split()
    for i, word in enumerate(words):
        if i and words[i - 1] == "-o":
            parts = word.split("/")
            for j, part in enumerate(parts):
                if part == "CMakeFiles" and j + 1 < len(parts):
                    return parts[j + 1][:-4] if parts[j + 1].endswith(".dir") else parts[j + 1]
            return parts[-1]
    return "?"


def signature(command):
    """A Python call without its directory names, to group the calls that are alike."""
    words = command.split()
    return " ".join(w.rsplit("/", 1)[-1] if "/" in w else w for w in words[:7])[:120]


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
        processes.append((start, start + elapsed, elapsed, kind, label, parts[2]))
    if not processes:
        print("no timed processes in this log")
        return

    origin = min(p[0] for p in processes)
    processes = [(s - origin, e - origin, d, k, l, c) for s, e, d, k, l, c in processes]
    span = max(p[1] for p in processes)
    busy = union_length([(s, e) for s, e, *_ in processes])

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
    for start, _, elapsed, kind, label, _command in sorted((p for p in processes if p[3] == "G"), key=lambda p: p[0]):
        print(f"  {start:7.2f} s  {elapsed:5.2f} s  {label}")

    # the longest processes in the order they started: which ones set the
    # wall time, and when a core had nothing left to do
    longest = sorted(sorted(processes, key=lambda p: -p[2])[:24], key=lambda p: p[0])
    print()
    print("the 24 longest processes (start, end, wall):")
    for start, end, elapsed, kind, label, _command in longest:
        print(f"  {start:6.1f} s -> {end:6.1f} s  {elapsed:5.2f} s  [{kind}] {label}")

    # how the build ends: what runs after the long compiles are over (the
    # links, the install steps, the last package), which is all on the path
    # of the wall time
    last = sorted(sorted(processes, key=lambda p: -p[1])[:30], key=lambda p: p[0])
    print()
    print("the 30 processes that ended last (start, end, wall):")
    for start, end, elapsed, kind, label, _command in last:
        print(f"  {start:6.1f} s -> {end:6.1f} s  {elapsed:5.2f} s  [{kind}] {label}")

    # where the compile time goes: per CMake target, the sum of the wall time
    # of its files says how much a precompiled header or fewer, bigger
    # translation units can save there
    per_target = collections.OrderedDict()
    for start, _, elapsed, kind, _, command in processes:
        if kind in ("C", "D", "S", "O") and " -c " in " " + command + " ":
            files = per_target.setdefault(target_of(command), [])
            files.append((elapsed, classify(command)[1]))
    print()
    print(f"compiles per target: {sum(len(f) for f in per_target.values())} files, "
          f"{sum(e for f in per_target.values() for e, _ in f):.1f} s of compiler time")
    print("| target | files | sum | average | longest |")
    print("|---|---|---|---|---|")
    for target, files in sorted(per_target.items(), key=lambda item: -sum(e for e, _ in item[1])):
        total = sum(e for e, _ in files)
        longest = max(files)
        print(f"| {target} | {len(files)} | {total:.1f} s | {total / len(files):.2f} s | "
              f"{longest[0]:.2f} s {longest[1]} |")

    # what ran when the files of the DDS interface layer started: they set the
    # wall time, everything else should run around them, not before
    layer = sorted((p for p in processes
                    if p[3] in ("C", "D", "S", "O") and " -c " in " " + p[5] + " "
                    and target_of(p[5]) == "s10_dds_interfaces"), key=lambda p: p[0])
    if layer:
        first = layer[0][0]
        window = sorted((p for p in processes if first - 0.5 <= p[0] <= first + 8.0), key=lambda p: p[0])
        print()
        print(f"the processes that started from half a second before the first compile of s10_dds_interfaces "
              f"to eight seconds after it ({first:.1f} s to {first + 8:.1f} s), in the order they started:")
        for start, end, elapsed, kind, label, _command in window[:70]:
            print(f"  {start:6.2f} s -> {end:6.2f} s  {elapsed:5.2f} s  [{kind}] {label}")

    # the Python processes that are not generators (CMake queries, ament
    # scripts): they run one after another while configuring
    calls = collections.OrderedDict()
    for start, _, elapsed, kind, _, command in processes:
        if kind == "P":
            calls.setdefault(signature(command), []).append(elapsed)
    print()
    print(f"other Python calls: {sum(len(c) for c in calls.values())} processes, "
          f"{sum(e for c in calls.values() for e in c):.2f} s of wall time")
    print("| count | sum | call |")
    print("|---|---|---|")
    for call, times in sorted(calls.items(), key=lambda item: -sum(item[1]))[:25]:
        print(f"| {len(times)} | {sum(times):.2f} s | {call} |")


if __name__ == "__main__":
    main()
