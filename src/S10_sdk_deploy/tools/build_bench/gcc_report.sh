#!/usr/bin/env bash
# Where does the compiler spend its time in the slowest compiles of a traced
# build? Takes their command lines from the trace log, runs them again with
# GCC's -ftime-report (the object goes to /dev/null: nothing of the build
# directory changes), and lists the passes with the largest wall time.
#
# Usage: gcc_report.sh <build directory of the package> <cc log> <pattern>...
#   The first command in the log that contains <pattern> (the slowest, the log
#   is sorted by elapsed time) is taken for every pattern.
#
# A logged line is the command with its arguments separated by spaces; it is
# split at whitespace and run as it is (no shell reads it), which is exact for
# these commands: none of their arguments contains a space.
set -uo pipefail
BUILD=$1
log=$2
shift 2
cd "$BUILD" || exit 1

for pattern in "$@"; do
    line=$(sort -t "$(printf '\t')" -k2,2nr "$log" | cut -f3 | grep -F -- "$pattern" | head -1)
    if [ -z "$line" ]; then
        echo "== $pattern: no such compile in the trace"
        continue
    fi
    echo "== $pattern"
    echo "   $(printf '%s' "$line" | sed -E 's/ -(I|isystem|D|include) [^ ]+//g; s/ -Winvalid-pch -fpch-preinclude//' | cut -c1-500)"
    read -r -a argv <<< "$line"
    report=$("${argv[@]}" -ftime-report -o /dev/null 2>&1)
    printf '%s\n' "$report" | awk '
        / wall / {
            # the seconds of wall time: the last number before the word "wall"
            # ("0.42 ( 52%) wall" has a space inside the parentheses at times)
            value = ""
            for (i = 1; i <= NF; i++) if ($i == "wall") {
                for (j = i - 1; j > 0; j--) if ($j ~ /^[0-9]+\.[0-9]+$/) { value = $j; break }
            }
            label = $0
            sub(/^[ ]*/, "", label)
            sub(/:.*/, "", label)
            if (value == "") next
            if (label ~ /^Total/) { printf "   %8s s in total\n", value; next }
            if (label !~ /^time in/) printf "%8.2f  %s\n", value, label
        }' | sort -rn | head -26
    echo
done
