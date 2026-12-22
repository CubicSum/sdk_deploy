#!/usr/bin/env python3
"""Where the time of configuring a package goes.

Reads a profile of CMake (written by wrap/cmake, which "bench.sh --trace" puts
first in PATH) from standard input and prints the functions, macros and
commands that took the most time, nested as they ran: every line is a call
with the time it took including everything it called.

Usage: cmake_profile.py < build/<package>/cmake-profile.json [--min ms]
"""

import json
import os
import sys

DEFAULT_MIN_MS = 5.0
MAX_CHILDREN = 14
MAX_LINES = 400


def where(event):
    """file:line of a call, when the profile records it"""
    location = event.get("args", {}).get("location", "")
    if not location:
        return ""
    folder, name = os.path.split(location)
    return "%s/%s" % (os.path.basename(folder), name)


def calls_of(trace):
    """Every call with its start and duration, in the order they started.
    The profile holds complete events ("X", with a duration) or a begin and an
    end event ("B" and "E") per call; an end event has no name, so it closes
    the call that began last on the same thread."""
    calls = [{"name": e.get("name", "?"), "ts": e["ts"], "dur": e["dur"], "where": where(e)}
             for e in trace if e.get("ph") == "X" and "dur" in e]
    begun = {}
    for event in trace:
        key = (event.get("pid", 0), event.get("tid", 0))
        if event.get("ph") == "B":
            begun.setdefault(key, []).append(event)
        elif event.get("ph") == "E" and begun.get(key):
            start = begun[key].pop()
            calls.append({"name": start.get("name", "?"), "ts": start["ts"],
                          "dur": event["ts"] - start["ts"], "where": where(start)})
    calls.sort(key=lambda c: (c["ts"], -c["dur"]))
    return calls


def nest(calls):
    """The calls as a tree: a call that starts before another one ends is its child."""
    roots, running = [], []
    for call in calls:
        node = {"name": call["name"], "where": call["where"], "start": call["ts"],
                "end": call["ts"] + call["dur"], "dur": call["dur"], "children": []}
        while running and running[-1]["end"] <= node["start"]:
            running.pop()
        if running:
            running[-1]["children"].append(node)
        else:
            roots.append(node)
        running.append(node)
    return roots


def time_per_name(node, table, running):
    """Time per name; a name is counted once while a call of it is already running."""
    counted = node["name"] not in running
    if counted:
        running.add(node["name"])
        entry = table.setdefault(node["name"], [0, 0])
        entry[0] += node["dur"]
        entry[1] += 1
    for child in node["children"]:
        time_per_name(child, table, running)
    if counted:
        running.discard(node["name"])


def show(node, depth, min_us, lines):
    shown = 0
    for child in sorted(node["children"], key=lambda c: c["dur"], reverse=True):
        if child["dur"] < min_us or shown >= MAX_CHILDREN or len(lines) >= MAX_LINES:
            continue
        shown += 1
        lines.append("%7.2f s  %6.0f ms  %s%s%s" % (
            child["start"] / 1e6, child["dur"] / 1e3, "  " * depth, child["name"],
            "   @ " + child["where"] if child["where"] else ""))
        show(child, depth + 1, min_us, lines)


def shift(node, origin):
    node["start"] -= origin
    for child in node["children"]:
        shift(child, origin)


def iterate(nodes):
    for node in nodes:
        yield node
        yield from iterate(node["children"])


def main():
    min_ms = DEFAULT_MIN_MS
    if "--min" in sys.argv:
        min_ms = float(sys.argv[sys.argv.index("--min") + 1])
    trace = json.load(sys.stdin)
    if isinstance(trace, dict):
        trace = trace.get("traceEvents", [])
    roots = nest(calls_of(trace))
    if not roots:
        print("no calls in the profile")
        return
    origin = min(r["start"] for r in roots)
    span = max(r["end"] for r in roots) - origin
    print("%d calls in %.0f ms" % (sum(1 for _ in iterate(roots)), span / 1e3))
    table = {}
    for root in roots:
        time_per_name(root, table, set())
    print("\ntime per name (a call nested in another call of the same name is not counted again)")
    for name, (micros, count) in sorted(table.items(), key=lambda item: -item[1][0])[:30]:
        print("%8.0f ms  %5d x  %s" % (micros / 1e3, count, name[:150]))
    print("\nin the order they ran: start, duration, call (calls shorter than %.0f ms left out)" % min_ms)
    for root in roots:
        shift(root, origin)
    lines = []
    for root in sorted(roots, key=lambda r: r["start"]):
        lines.append("%7.2f s  %6.0f ms  %s" % (root["start"] / 1e6, root["dur"] / 1e3, root["name"]))
        show(root, 1, min_ms * 1e3, lines)
    print("\n".join(lines))


if __name__ == "__main__":
    main()
