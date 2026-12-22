#!/usr/bin/env bash
# Runs inside an Ubuntu 24.04 arm64 + ROS 2 Jazzy container (for example
# ros:jazzy-ros-base) and compares the baseline SDK with a candidate:
#   1. installs anything missing for building drdds + s10_sdk_deploy
#   2. one traced round per tree: per-translation-unit compiler timings
#   3. alternating baseline / candidate rounds measured with bench.sh
#   4. summary.md and top_compile_steps.txt in $OUT
#
# Environment:
#   BASE_SRC   directory containing drdds/ and S10_sdk_deploy/ of the baseline (required)
#   CAND_SRC   directory containing drdds/ and S10_sdk_deploy/ of the candidate (required)
#   OUT        output directory (default: ./bench-out)
#   ROUNDS     measured rounds per tree (default: 3)
#   JOBS       optional parallel jobs pinned for both trees (default: all CPUs)
#   SKIP_TRACE set to 1 to skip the traced rounds
#   QUICK      set to 1 to build the candidate only (one traced and one measured
#              round, no baseline): a fast look at a change while iterating

set -euo pipefail

QUICK=${QUICK:-0}
: "${CAND_SRC:?set CAND_SRC to a directory containing drdds/ and S10_sdk_deploy/ of the candidate}"
if [ "$QUICK" != 1 ]; then
    : "${BASE_SRC:?set BASE_SRC to a directory containing drdds/ and S10_sdk_deploy/ of the baseline}"
fi
OUT=${OUT:-$PWD/bench-out}
ROUNDS=${ROUNDS:-3}
[ "$QUICK" = 1 ] && ROUNDS=1
JOBS=${JOBS:-}
export ROS_DISTRO=${ROS_DISTRO:-jazzy}
export DEBIAN_FRONTEND=noninteractive
BENCH_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROS_ROOT="/opt/ros/$ROS_DISTRO"

# "<mode>:<source directory>" of every tree to build
trees() {
    if [ "$QUICK" = 1 ]; then
        echo "candidate:$CAND_SRC"
    else
        echo "baseline:$BASE_SRC" "candidate:$CAND_SRC"
    fi
}

# ---- 1. dependencies ---------------------------------------------------------

missing=""
command -v colcon >/dev/null 2>&1 || missing="$missing python3-colcon-common-extensions"
command -v g++ >/dev/null 2>&1 || missing="$missing g++"
[ -f "$ROS_ROOT/share/ament_cmake/cmake/ament_cmakeConfig.cmake" ] || missing="$missing ros-$ROS_DISTRO-ament-cmake"
[ -d "$ROS_ROOT/share/rosidl_default_generators" ] || missing="$missing ros-$ROS_DISTRO-rosidl-default-generators"
for pkg in geometry_msgs sensor_msgs std_msgs rclcpp; do
    [ -d "$ROS_ROOT/share/$pkg" ] || missing="$missing ros-$ROS_DISTRO-${pkg//_/-}"
done
if [ -n "$missing" ]; then
    echo "==> installing:$missing"
    apt-get update
    # shellcheck disable=SC2086
    apt-get install -y --no-install-recommends $missing
else
    echo "==> all build dependencies are in the image"
fi
echo "==> ROS_DISTRO=$ROS_DISTRO  shell flags in this script: $-  rounds=$ROUNDS  quick=$QUICK"

# ---- 2. traced rounds --------------------------------------------------------

mkdir -p "$OUT"
job_args=()
[ -n "$JOBS" ] && job_args=(--jobs "$JOBS")

if [ "${SKIP_TRACE:-0}" != 1 ]; then
    # The traced rounds only collect diagnostics: a problem with the timing
    # wrappers must not stop the measured rounds. Their workspaces are kept
    # for the comparison of the generated code below.
    for tree in $(trees); do
        mode=${tree%%:*}
        bash "$BENCH_DIR/bench.sh" --src "${tree#*:}" --mode "$mode" --tag "trace_$mode" --rounds 1 --trace \
            --keep --out "$OUT" || echo "==> traced round for $mode failed (rc=$?); continuing"
    done
    for f in "$OUT"/logs/trace_*_cc.log; do
        [ -f "$f" ] || continue
        sort -t "$(printf '\t')" -k2,2nr "$f" | sed -n '1,40p' > "${f%.log}_top.txt"
        python3 "$BENCH_DIR/timeline.py" < "$f" > "${f%.log}_timeline.txt"
    done
    # what the batched generation of the candidate printed: the wall time of
    # every generator, from colcon's logs of the traced rounds
    grep -rH "\[rosidl_batch\]" "$OUT"/logs --include='*.log' > "$OUT/logs/rosidl_batch.txt" 2>/dev/null \
        || echo "(no [rosidl_batch] line in the build logs)" > "$OUT/logs/rosidl_batch.txt"
    # where GCC spends its time in the slowest compiles of the candidate
    "$BENCH_DIR/gcc_report.sh" "$OUT/ws_trace_candidate_r1/build/drdds" \
        "$OUT/logs/trace_candidate_r1_full_cc.log" \
        cmake_pch.hxx.gch s10_dds_interfaces.dir s10_control_core.dir drdds__rosidl_typesupport_introspection_cpp.dir \
        > "$OUT/logs/trace_candidate_r1_gcc_time.txt" 2>&1 \
        || echo "==> the compiler time report failed (rc=$?); continuing" >&2
    if [ "$QUICK" != 1 ]; then
        "$BENCH_DIR/compare_generated.sh" \
            "$OUT/ws_trace_baseline_r1" "$OUT/ws_trace_candidate_r1" > "$OUT/logs/compare_generated.txt" \
            || echo "==> comparing the generated code failed (rc=$?); continuing" >&2
    fi
    # the code the candidate generated, to look at it without building it
    tar -C "$OUT/ws_trace_candidate_r1/build/drdds" -czf "$OUT/logs/drdds_generated_candidate.tgz" \
        rosidl_* 2>/dev/null || echo "==> could not save the generated code; continuing" >&2
    rm -rf "$OUT"/ws_trace_*
fi

# ---- 3. measured rounds (alternating order) ---------------------------------

if [ "$QUICK" = 1 ]; then
    bash "$BENCH_DIR/bench.sh" --src "$CAND_SRC" --mode candidate --tag candidate_r1 --rounds 1 \
        "${job_args[@]}" --out "$OUT"
else
    for round in $(seq 1 "$ROUNDS"); do
        if [ $((round % 2)) = 1 ]; then
            order="baseline candidate"
        else
            order="candidate baseline"
        fi
        for mode in $order; do
            [ "$mode" = baseline ] && src="$BASE_SRC" || src="$CAND_SRC"
            bash "$BENCH_DIR/bench.sh" --src "$src" --mode "$mode" --tag "${mode}_r${round}" --rounds 1 \
                "${job_args[@]}" --out "$OUT"
        done
    done
fi

# ---- 4. summary --------------------------------------------------------------

python3 "$BENCH_DIR/summarize.py" < "$OUT/results.tsv" | tee "$OUT/summary.md"
