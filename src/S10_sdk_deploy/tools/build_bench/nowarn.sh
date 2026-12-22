#!/usr/bin/env bash
# Compiler launcher for a diagnostic run (ci_run.sh): runs the compiler as it
# was going to be run, but without -w, so that it reports whether it took the
# precompiled header it was offered.
args=()
for arg in "$@"; do
    [ "$arg" = "-w" ] || args+=("$arg")
done
exec "${args[@]}"
