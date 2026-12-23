#!/usr/bin/env bash
# Measure the S10 SDK build time the way 开源悬赏2 defines it:
#   A  full build of a source tree from a clean build directory
#   B  rebuild after changing only kp / kd, keeping the build directory
#
# One source tree is measured per invocation:
#   --mode baseline   kp / kd are edited in run_policy/s10_policy_runner.hpp (original SDK)
#   --mode candidate  kp / kd are edited in run_policy/s10_policy_gains.cpp (optimized SDK)
#
# Usage:
#   bench.sh --src <dir containing drdds/ and S10_sdk_deploy/> --mode baseline|candidate \
#            --out <dir> [--tag NAME] [--rounds N] [--jobs N] [--platform arm|x86] [--trace] [--keep]
#            [--cmake-arg <argument>]...
#
# --cmake-arg is for experiments with a switch of the build (for example
# -DS10_UNITY_BUILD=OFF): the build command is then no longer the official
# one, so such a run does not count as the bounty's measurement.
#
# The build command is the one from the SDK README plus an explicit package-level
# parallelism, and it is identical for both modes:
#   colcon build --packages-up-to s10_sdk_deploy --cmake-args -DBUILD_PLATFORM=<platform> \
#                --parallel-workers <jobs>
# make itself gets "-j<nproc> -l<nproc>" from colcon unless --jobs pins it.
#
# Every round copies the sources into a fresh workspace, measures A, then changes
# kp 80 -> 82 and kd 2 -> 2.2, measures B, and records which files were rebuilt.
# Results are appended to <out>/results.tsv; logs go to <out>/logs/.

set -euo pipefail

usage() { sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; }
die() { echo "bench.sh: $*" >&2; exit 1; }

BENCH_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SRC="" MODE="" OUT="" TAG="" ROUNDS=3 JOBS="" PLATFORM=arm TRACE=0 KEEP=0
EXTRA_CMAKE=()
ROS_DISTRO="${ROS_DISTRO:-jazzy}"

while [ $# -gt 0 ]; do
    case "$1" in
        --src) SRC=$2; shift 2 ;;
        --mode) MODE=$2; shift 2 ;;
        --out) OUT=$2; shift 2 ;;
        --tag) TAG=$2; shift 2 ;;
        --rounds) ROUNDS=$2; shift 2 ;;
        --jobs) JOBS=$2; shift 2 ;;
        --platform) PLATFORM=$2; shift 2 ;;
        --trace) TRACE=1; shift ;;
        --keep) KEEP=1; shift ;;
        --cmake-arg) EXTRA_CMAKE+=("$2"); shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown argument: $1" ;;
    esac
done
[ -n "$SRC" ] && [ -n "$MODE" ] && [ -n "$OUT" ] || { usage >&2; exit 2; }
case "$MODE" in
    baseline|candidate) ;;
    *) die "--mode must be baseline or candidate" ;;
esac
case "$PLATFORM" in
    arm|x86) ;;
    *) die "--platform must be arm or x86" ;;
esac
TAG=${TAG:-$MODE}
echo "==> [$TAG] $MODE tree $SRC: $ROUNDS round(s), jobs=$JOBS, platform=$PLATFORM, trace=$TRACE"
SRC=$(cd "$SRC" && pwd) || die "cannot enter --src"
[ -d "$SRC/drdds" ] && [ -d "$SRC/S10_sdk_deploy" ] || die "$SRC must contain drdds/ and S10_sdk_deploy/"
OUT=$(mkdir -p "$OUT" && cd "$OUT" && pwd)
mkdir -p "$OUT/logs"
[ -f "/opt/ros/$ROS_DISTRO/setup.bash" ] || die "/opt/ros/$ROS_DISTRO/setup.bash not found (set ROS_DISTRO)"

NPROC=$(nproc)
JOBS_PINNED=0
if [ -n "$JOBS" ]; then
    JOBS_PINNED=1
else
    JOBS=$NPROC
fi

# ---- helpers ----------------------------------------------------------------

# Wall-clock seconds with nanoseconds (GNU date).
now() { date +%s.%N; }

elapsed() { awk -v a="$1" -v b="$2" 'BEGIN{printf "%.3f", b - a}'; }

# System information that helps compare measurements: CPU, frequency, temperature.
# Printed to stderr because callers capture stdout of the build helpers.
state() {
    local tag=$1 cpu freq=""
    cpu=$(awk -F': ' '/model name|Model/ {print $2; exit}' /proc/cpuinfo 2>/dev/null)
    [ -n "$cpu" ] || cpu=$(awk -F': ' '/Hardware|CPU part/ {print $2; exit}' /proc/cpuinfo 2>/dev/null)
    freq=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq 2>/dev/null || true)
    local temps tmax=""
    temps=$(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null | sort -n | tail -1 || true)
    [ -n "$temps" ] && tmax=$((temps / 1000))
    echo "[$tag] cpu='$cpu' nproc=$NPROC cur_freq_khz='${freq:-n/a}' max_temp_c='${tmax:-n/a}' load='$(cut -d' ' -f1-3 /proc/loadavg)'" >&2
}

# "Finished <<< <pkg> [<seconds>s]" of the latest colcon run.
pkg_seconds() {
    local pkg=$1 log=$2
    grep -oE "Finished <<< $pkg \[[0-9.]+s\]" "$log" | tail -1 | grep -oE "\[[0-9.]+s\]" | tr -d '[]s' || true
}

# Compiler and linker steps make reported in the latest build of a package.
build_steps() {
    local pkg=$1
    grep -hE "^\[ *[0-9]+%\] (Building|Linking)" "log/latest_build/$pkg/stdout_stderr.log" 2>/dev/null \
        | sed -E 's/^\[ *[0-9]+%\] //' | sort -u || true
}

# One colcon build; prints the wall time in seconds.
#   build_once <label> clean   start from empty build/ install/ log/ (the full build)
#   build_once <label> keep    keep them (the rebuild after the kp / kd change)
build_once() {
    local label=$1 mode=${2:-clean}
    if [ "$mode" = clean ]; then
        rm -rf build install log
    fi
    local cmake_args=(-DBUILD_PLATFORM="$PLATFORM" ${EXTRA_CMAKE[@]+"${EXTRA_CMAKE[@]}"})
    if [ "$TRACE" = 1 ]; then
        # Diagnostic round only: time every compiler and Python process of the
        # build (rosidl generators, ament scripts). No flag of the build changes.
        cmake_args+=(-DCMAKE_C_COMPILER_LAUNCHER="$BENCH_DIR/timeit.sh"
                     -DCMAKE_CXX_COMPILER_LAUNCHER="$BENCH_DIR/timeit.sh"
                     -DPython3_EXECUTABLE="$BENCH_DIR/wrap/python3")
    fi
    local t0 t1 rc=0 log="$OUT/logs/${TAG}_${label}.log"
    state "$TAG $label before"
    local path="$PATH"
    if [ "$TRACE" = 1 ]; then
        # The include order of the generated C code follows the interpreter's
        # hash seed; fixing it makes the generated files of two builds comparable.
        export PYTHONHASHSEED=0
        # Where the time of configuring goes: see wrap/cmake.
        PATH="$BENCH_DIR/wrap:$PATH"
    fi
    t0=$(now)
    # CPU time (user + system of colcon and every child: compilers, Python, ld)
    # next to the wall time: it says how much work a build is, whatever the
    # number of cores and the order of the steps
    local TIMEFORMAT='%3R %3U %3S' cpu_file="$OUT/logs/${TAG}_${label}_cpu.txt"
    BENCH_CC_LOG="$OUT/logs/${TAG}_${label}_cc.log"
    export BENCH_CC_LOG
    # How much memory the build needs at its peak (the onboard computer of the
    # S10 has 8 GB): while the build runs, the lowest value MemAvailable gets
    # to, against the value just before; the most that was in use at any time.
    local mem_file="$OUT/logs/${TAG}_${label}_mem.txt" sampler="" mem_before="" mem_low=""
    if [ -r /proc/meminfo ]; then
        mem_before=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)
        (
            low=$mem_before
            while :; do
                avail=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null) || exit 0
                if [ -n "$avail" ] && [ "$avail" -lt "$low" ]; then
                    low=$avail
                    echo "$low" > "$mem_file"
                fi
                sleep 0.2
            done
        ) &
        sampler=$!
    fi
    { time colcon build --packages-up-to s10_sdk_deploy --cmake-args "${cmake_args[@]}" \
            --parallel-workers "$JOBS" > "$log" 2>&1; } 2> "$cpu_file" || rc=$?
    if [ -n "$sampler" ]; then
        kill "$sampler" 2>/dev/null || true
        wait "$sampler" 2>/dev/null || true
        mem_low=$(cat "$mem_file" 2>/dev/null || echo "$mem_before")
        awk -v b="$mem_before" -v l="$mem_low" 'BEGIN { printf "%.0f\n", (b - l) / 1024 }' > "${mem_file%.txt}"
    fi
    t1=$(now)
    state "$TAG $label after"
    PATH="$path"
    unset PYTHONHASHSEED
    read -r cpu_real cpu_user cpu_sys < "$cpu_file" || true
    awk -v u="${cpu_user:-0}" -v s="${cpu_sys:-0}" -v r="${cpu_real:-0}" \
        'BEGIN { printf "%.1f %.1f\n", u + s, r }' > "${cpu_file%.txt}"
    if [ "$rc" != 0 ]; then
        echo "BUILD FAILED ($TAG $label, rc=$rc). Last lines of the log:" >&2
        tail -n 40 "$log" >&2
        # colcon's own log of each package has the commands make ran; the last
        # ones show what failed (long compiler command lines are shortened)
        for f in log/latest_build/*/stdout_stderr.log; do
            [ -f "$f" ] || continue
            echo "----- last lines of $f:" >&2
            tail -n 14 "$f" | awk '{ if (length($0) > 700) print substr($0, 1, 220) " ... " substr($0, length($0) - 470); else print }' >&2
        done
        exit 1
    fi
    rm -rf "$OUT/logs/${TAG}_${label}_colcon"
    cp -a log "$OUT/logs/${TAG}_${label}_colcon"
    elapsed "$t0" "$t1"
}

# The "only kp / kd changed" edit, applied to the workspace copy.
# baseline:  kp_ = Vec4f(80, 80, 80, 0.)  /  kd_ = Vec4f(2, 2, 2, 0.8)   in s10_policy_runner.hpp
# candidate: kp = {80.f, 80.f, 80.f, 0.f} /  kd = {2.f, 2.f, 2.f, 0.8f}  in s10_policy_gains.cpp
edit_gains() {
    local s10=$1 f
    if [ "$MODE" = baseline ]; then
        f="$s10/run_policy/s10_policy_runner.hpp"
        sed -i -e 's/kp_ = Vec4f(80, 80, 80, 0\.)/kp_ = Vec4f(82, 82, 82, 0.)/' \
               -e 's/kd_ = Vec4f(2, 2, 2, 0\.8)/kd_ = Vec4f(2.2, 2.2, 2.2, 0.8)/' "$f"
        grep -q 'kp_ = Vec4f(82, 82, 82, 0\.)' "$f" || die "baseline kp edit did not apply to $f"
        grep -q 'kd_ = Vec4f(2\.2, 2\.2, 2\.2, 0\.8)' "$f" || die "baseline kd edit did not apply to $f"
    else
        f="$s10/run_policy/s10_policy_gains.cpp"
        [ -f "$f" ] || die "$f not found; is --mode candidate right for this tree?"
        sed -i -e 's/kp = {80\.f, 80\.f, 80\.f, 0\.f}/kp = {82.f, 82.f, 82.f, 0.f}/' \
               -e 's/kd = {2\.f, 2\.f, 2\.f, 0\.8f}/kd = {2.2f, 2.2f, 2.2f, 0.8f}/' "$f"
        grep -q 'kp = {82\.f, 82\.f, 82\.f, 0\.f}' "$f" || die "candidate kp edit did not apply to $f"
        grep -q 'kd = {2\.2f, 2\.2f, 2\.2f, 0\.8f}' "$f" || die "candidate kd edit did not apply to $f"
    fi
}

# ---- preflight --------------------------------------------------------------

# The ROS setup scripts are not written for `set -u` or `set -e` (they read
# variables that earlier scripts happened to set, and some return non-zero),
# so both options are relaxed while they are sourced.
set +eu
# shellcheck disable=SC1091
source "/opt/ros/$ROS_DISTRO/setup.bash"
set -eu
command -v colcon >/dev/null 2>&1 || die "colcon not found after sourcing the ROS setup"
if [ "$JOBS_PINNED" = 1 ]; then
    export MAKEFLAGS="-j$JOBS -l$JOBS"
fi
command -v ccache >/dev/null 2>&1 && echo "WARNING: ccache is in PATH; both trees use it but earlier rounds warm it up" >&2
if [ -n "${CC:-}${CXX:-}${CMAKE_CXX_COMPILER:-}" ]; then
    echo "WARNING: CC/CXX/CMAKE_*_COMPILER is set in the environment: CC='${CC:-}' CXX='${CXX:-}'" >&2
fi

RESULTS="$OUT/results.tsv"
if [ ! -f "$RESULTS" ]; then
    printf 'tag\tmode\tround\ttrace\tfull_total\tfull_drdds\tfull_core\tfull_s10\tinc_total\tinc_drdds\tinc_core\tinc_s10\tjobs\tnproc\tplatform\tros_distro\tgains_probe\trecompiled\tfull_cpu\tinc_cpu\tfull_peak_mb\n' > "$RESULTS"
fi

{
    echo "tag=$TAG mode=$MODE src=$SRC rounds=$ROUNDS jobs=$JOBS (pinned=$JOBS_PINNED) platform=$PLATFORM ros=$ROS_DISTRO trace=$TRACE cmake-args=${EXTRA_CMAKE[*]+${EXTRA_CMAKE[*]}}"
    echo "kernel=$(uname -srm) gcc=$(g++ -dumpversion) cmake=$(cmake --version | head -1 | awk '{print $3}') colcon=$(colcon version-check 2>/dev/null | head -1 || true)"
} | tee "$OUT/logs/${TAG}_environment.log"

# ---- rounds -----------------------------------------------------------------

for round in $(seq 1 "$ROUNDS"); do
    ws="$OUT/ws_${TAG}_r${round}"
    rm -rf "$ws"
    mkdir -p "$ws/src"
    # every package of the tree (drdds, s10_control_core when there is one, s10_sdk_deploy), without any build products
    for pkg in "$SRC"/*/; do
        name=$(basename "$pkg")
        cp -a "$pkg" "$ws/src/"
        rm -rf "$ws/src/$name/build" "$ws/src/$name/install" "$ws/src/$name/log"
    done

    echo "==> [$TAG] round $round/$ROUNDS: full build"
    full_total=$(cd "$ws" && build_once "r${round}_full" clean)
    if [ "$TRACE" = 1 ]; then
        # The profiles of the configure runs of the full build; the rebuild
        # would overwrite them. Not under logs/: they are too big to keep.
        for profile in "$ws"/build/*/cmake-profile.json; do
            [ -f "$profile" ] || continue
            mkdir -p "$OUT/profiles"
            cp "$profile" "$OUT/profiles/${TAG}_r${round}_full_$(basename "$(dirname "$profile")").json"
        done
    fi
    full_cpu=$(awk '{print $1}' "$OUT/logs/${TAG}_r${round}_full_cpu")
    full_peak=$(cat "$OUT/logs/${TAG}_r${round}_full_mem" 2>/dev/null || echo "n/a")
    full_log="$OUT/logs/${TAG}_r${round}_full.log"
    full_drdds=$(pkg_seconds drdds "$full_log")
    full_core=$(pkg_seconds s10_control_core "$full_log")
    full_s10=$(pkg_seconds s10_sdk_deploy "$full_log")
    probe_full=$("$BENCH_DIR/probe.sh" --s10 "$ws/src/S10_sdk_deploy" --platform "$PLATFORM" \
                    --expect-kp 80 --expect-kd 2 --out "$ws" || echo "PROBE_FAILED")

    echo "==> [$TAG] round $round/$ROUNDS: change kp / kd, rebuild (build directory kept)"
    edit_gains "$ws/src/S10_sdk_deploy"
    inc_total=$(cd "$ws" && build_once "r${round}_inc" keep)
    inc_cpu=$(awk '{print $1}' "$OUT/logs/${TAG}_r${round}_inc_cpu")
    inc_log="$OUT/logs/${TAG}_r${round}_inc.log"
    inc_drdds=$(pkg_seconds drdds "$inc_log")
    inc_core=$(pkg_seconds s10_control_core "$inc_log")
    inc_s10=$(pkg_seconds s10_sdk_deploy "$inc_log")
    recompiled=$(cd "$ws" && build_steps s10_sdk_deploy | tr '\n' ';' | sed 's/;$//')
    probe_inc=$("$BENCH_DIR/probe.sh" --s10 "$ws/src/S10_sdk_deploy" --platform "$PLATFORM" \
                    --expect-kp 82 --expect-kd 2.2 --out "$ws" || echo "PROBE_FAILED")

    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$TAG" "$MODE" "$round" "$TRACE" "$full_total" "${full_drdds:-n/a}" "${full_core:-n/a}" "${full_s10:-n/a}" \
        "$inc_total" "${inc_drdds:-n/a}" "${inc_core:-n/a}" "${inc_s10:-n/a}" "$JOBS" "$NPROC" "$PLATFORM" \
        "$ROS_DISTRO" "$probe_full | $probe_inc" "$recompiled" "$full_cpu" "$inc_cpu" "$full_peak" >> "$RESULTS"

    echo "    A (full)      = ${full_total}s  cpu ${full_cpu}s  peak memory ${full_peak} MB   [drdds ${full_drdds:-n/a}s, s10_control_core ${full_core:-n/a}s, s10_sdk_deploy ${full_s10:-n/a}s]"
    echo "    B (kp/kd inc) = ${inc_total}s  cpu ${inc_cpu}s   [drdds ${inc_drdds:-n/a}s, s10_control_core ${inc_core:-n/a}s, s10_sdk_deploy ${inc_s10:-n/a}s]"
    echo "    rebuilt: ${recompiled:-n/a}"
    echo "    gains probe: ${probe_full} | ${probe_inc}"

    if [ "$KEEP" = 1 ]; then
        echo "    workspace kept at $ws"
    else
        rm -rf "$ws"
    fi
done

echo "Results appended to $RESULTS"
