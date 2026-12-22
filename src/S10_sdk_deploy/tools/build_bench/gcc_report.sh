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
    # The compile as it was run, but writing nothing: without the dependency
    # file and with the object going to /dev/null (the last -o wins)
    read -r -a argv <<< "$line"
    args=()
    skip=0
    for arg in "${argv[@]}"; do
        case "$arg" in
            -MD|-MMD|-MP) continue ;;
            -o|-MF|-MT|-MQ) skip=1; continue ;;
        esac
        if [ "$skip" = 1 ]; then
            skip=0
            continue
        fi
        args+=("$arg")
    done
    report=$("${args[@]}" -ftime-report -o /dev/null 2>&1)
    rc=$?
    passes=$(printf '%s\n' "$report" | awk '
        # GCC 9 and later print a table:
        #    phase parser    0.40 ( 60%)   0.02 ( 50%)   0.42 ( 52%)   12345 kB ( 40%)
        # the third number is the wall time; the columns are usr, sys, wall, ggc
        {
            line = $0
            sub(/^[ ]+/, "", line)
            if (line !~ /^[A-Za-z]/ || line ~ /^Time variable/) next
            n = split(line, f, " ")
            count = 0; wall = ""; label = ""
            for (i = 1; i <= n; i++) {
                if (f[i] ~ /^[0-9]+\.[0-9]+$/ && i < n &&
                    (f[i + 1] ~ /%/ || (f[i + 1] == "(" && i + 2 <= n && f[i + 2] ~ /%/))) {
                    count++
                    if (count == 3) wall = f[i]
                    i += (f[i + 1] == "(") ? 2 : 1
                } else if (count == 0) {
                    label = label (label == "" ? "" : " ") f[i]
                }
            }
            if (wall != "") printf "%8.2f  %s\n", wall, label
            next
        }
        # older compilers: "  parser   :   0.40 ( 60%) usr   0.02 sys   0.42 ( 52%) wall  ..."
        / wall / {
            value = ""
            for (i = 1; i <= NF; i++) if ($i == "wall") {
                for (j = i - 1; j > 0; j--) if ($j ~ /^[0-9]+\.[0-9]+$/) { value = $j; break }
            }
            label = $0
            sub(/^[ ]*/, "", label)
            sub(/:.*/, "", label)
            if (value != "" && label !~ /^time in/) printf "%8.2f  %s\n", value, label
        }
        /rror/ { print "   compiler: " $0 }' | sort -rn | head -28)
    if [ -z "$passes" ]; then
        # nothing was recognised: show what the compiler said
        echo "   (no pass was recognised: the compiler exited with $rc after ${#report} characters)"
        printf '%s\n' "$report" | head -12 | cut -c1-160 | sed 's/^/   | /'
    fi
    printf '%s\n' "$passes"
    echo
done
