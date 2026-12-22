#!/usr/bin/env bash
# Compiler launcher installed by "bench.sh --trace" through CMake's
# CMAKE_<LANG>_COMPILER_LAUNCHER: runs the real compiler unchanged and appends
# "<start> <elapsed> <command>" (seconds since the epoch, wall seconds) to
# $BENCH_CC_LOG, so that the slowest steps and the timeline of the build can be
# reconstructed. It does not alter any compiler flag.

s=$(date +%s.%N)
"$@"
rc=$?
e=$(date +%s.%N)
if [ -n "${BENCH_CC_LOG:-}" ]; then
    awk -v a="$s" -v b="$e" -v cmd="$*" 'BEGIN{printf "%.3f\t%.3f\t%s\n", a, b - a, cmd}' >> "$BENCH_CC_LOG"
fi
exit $rc
