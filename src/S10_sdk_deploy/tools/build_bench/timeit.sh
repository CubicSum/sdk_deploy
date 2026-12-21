#!/usr/bin/env bash
# Compiler launcher installed by "bench.sh --trace" through CMake's
# CMAKE_<LANG>_COMPILER_LAUNCHER: runs the real compiler unchanged and appends
# "<elapsed seconds><TAB><command>" to $BENCH_CC_LOG so that the slowest
# translation units can be identified. It does not alter any compiler flag.

s=$(date +%s.%N)
"$@"
rc=$?
e=$(date +%s.%N)
if [ -n "${BENCH_CC_LOG:-}" ]; then
    awk -v a="$s" -v b="$e" -v cmd="$*" 'BEGIN{printf "%.3f\t%s\n", b - a, cmd}' >> "$BENCH_CC_LOG"
fi
exit $rc
