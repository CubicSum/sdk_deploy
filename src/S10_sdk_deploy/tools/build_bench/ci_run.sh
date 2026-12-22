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
#   VARIANT_ARGS  with QUICK: extra CMake arguments of experiments (for
#              example "-DS10_PCH=OFF"; several experiments are separated
#              by ";"); the candidate is measured once more with each of
#              them, under the tags "variant1", "variant2", ...

set -euo pipefail

QUICK=${QUICK:-0}
VARIANT_ARGS=${VARIANT_ARGS:-}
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

# The diagnostics of a traced round whose workspace is still there: the 40
# slowest calls, the timeline, and where the compiler spends its time in the
# slowest compiles.
trace_reports() {
    local tag=$1 f
    for f in "$OUT/logs/${tag}_r1_full_cc.log" "$OUT/logs/${tag}_r1_inc_cc.log"; do
        [ -f "$f" ] || continue
        sort -t "$(printf '\t')" -k2,2nr "$f" | sed -n '1,40p' > "${f%.log}_top.txt"
        python3 "$BENCH_DIR/timeline.py" < "$f" > "${f%.log}_timeline.txt"
    done
    if [ -f "$OUT/logs/${tag}_r1_full_cc.log" ]; then
        "$BENCH_DIR/gcc_report.sh" "$OUT/ws_${tag}_r1/build/drdds" "$OUT/logs/${tag}_r1_full_cc.log" \
            s10_dds_interfaces.dir/Unity drdds__rosidl_typesupport_introspection_cpp.dir \
            > "$OUT/logs/${tag}_r1_gcc_time.txt" 2>&1 \
            || echo "==> the compiler time report of $tag failed (rc=$?); continuing" >&2
        if [ -d "$OUT/ws_${tag}_r1/build/s10_control_core" ]; then
            "$BENCH_DIR/gcc_report.sh" "$OUT/ws_${tag}_r1/build/s10_control_core" "$OUT/logs/${tag}_r1_full_cc.log" \
                cmake_pch.hxx.gch s10_control_core.dir/Unity \
                >> "$OUT/logs/${tag}_r1_gcc_time.txt" 2>&1 \
                || echo "==> the compiler time report of the control core failed (rc=$?); continuing" >&2
        fi
    fi
    # where the time of configuring each package went (bench.sh kept the
    # profiles of the traced round outside the logs; the text is what is kept)
    for profile in "$OUT"/profiles/${tag}_r1_full_*.json; do
        [ -f "$profile" ] || continue
        pkg=$(basename "$profile" .json)
        pkg=${pkg#${tag}_r1_full_}
        python3 "$BENCH_DIR/cmake_profile.py" < "$profile" > "$OUT/logs/${tag}_r1_cmake_profile_${pkg}.txt" 2>&1 \
            || echo "==> reading the CMake profile of $pkg failed; continuing" >&2
        rm -f "$profile"
    done
    # Did the files of the DDS interface layer take the precompiled header of
    # rclcpp that s10_control_core builds for them? One of them is compiled
    # again, by the rule of the build and with the flags of the build, but
    # without -w: the compiler then says when it did not take the header and
    # why; and the dependency file of the object names the header when it did.
    local layer="$OUT/ws_${tag}_r1/build/drdds/CMakeFiles/s10_dds_interfaces.dir"
    if [ -f "$layer/flags.make" ]; then
        {
            echo "definitions of the layer as CMake writes them:"
            sed -n 's/^CXX_DEFINES = //p' "$layer/flags.make"
            unit=$(ls "$layer"/Unity/unity_endpoint*.cxx 2>/dev/null | head -1)
            if [ -n "$unit" ]; then
                touch "$unit"
                (cd "$OUT/ws_${tag}_r1/build/drdds" && make CXX_COMPILER_LAUNCHER="$BENCH_DIR/nowarn.sh" \
                    "CMakeFiles/s10_dds_interfaces.dir/Unity/$(basename "$unit").o" 2>&1 |
                    grep -i -m8 "pch\|precompiled\|error")
                echo "names the dependency file of the object (the header is taken when the .gch is in it and the headers of rclcpp are not):"
                echo "   .gch: $(grep -c "s10_rclcpp_pch.hpp.gch" "${unit}.o.d" 2>/dev/null)   headers of rclcpp: $(grep -c "/rclcpp/" "${unit}.o.d" 2>/dev/null)"
            fi
            echo "precompiled header offered: $(ls -la "$OUT"/ws_${tag}_r1/build/s10_control_core/dds_pch/ 2>/dev/null | awk 'NR > 1 {print $5, $9}' | tr '\n' ';')"
            echo "who defines ROS_PACKAGE_NAME:"
            grep -rn "ROS_PACKAGE_NAME" "$ROS_ROOT/share" --include="*.cmake" 2>/dev/null | head -5 | cut -c1-260
        } > "$OUT/logs/${tag}_r1_pch_check.txt" 2>&1 \
            || echo "==> the check of the precompiled header of $tag failed (rc=$?); continuing" >&2
    fi
    # the round trip through the endpoints of the DDS interface layer of this
    # workspace: a message of every topic the SDK subscribes to, and one the
    # SDK publishes, on the middleware of the container. It must work for the
    # candidate; for an experiment it is recorded. The baseline has no
    # endpoint factories to run it through (exit 2 of the script): recorded.
    if [ -f "$OUT/ws_${tag}_r1/install/setup.bash" ]; then
        rc=0
        "$BENCH_DIR/endpoint_roundtrip.sh" "$OUT/ws_${tag}_r1" > "$OUT/logs/${tag}_r1_roundtrip.txt" 2>&1 || rc=$?
        if [ "$rc" != 0 ]; then
            if [ "$rc" = 2 ] && [ "${tag#trace_baseline}" != "$tag" ]; then
                echo "==> the baseline has no endpoint factories: no round trip to run for $tag" >&2
            else
                echo "==> the round trip through the endpoints of $tag failed (see ${tag}_r1_roundtrip.txt)" >&2
                case "$tag" in trace_variant*) ;; *) ROUNDTRIP_FAILED=1 ;; esac
            fi
        fi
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
    for tree in $(trees); do
        trace_reports "trace_${tree%%:*}"
    done
    # what the batched generation of the candidate printed: the wall time of
    # every generator, from colcon's logs of the traced rounds
    grep -rH "\[rosidl_batch\]" "$OUT"/logs --include='*.log' > "$OUT/logs/rosidl_batch.txt" 2>/dev/null \
        || echo "(no [rosidl_batch] line in the build logs)" > "$OUT/logs/rosidl_batch.txt"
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
    # Experiments with switches of the build, when the commit message asks for
    # them (VARIANT_ARGS="-DS10_PCH=OFF"; several separated by ";"): each is
    # measured like the candidate, kept apart from it by its tag.
    if [ -n "${VARIANT_ARGS:-}" ]; then
        IFS=';' read -r -a experiments <<< "$VARIANT_ARGS"
        n=0
        for experiment in "${experiments[@]}"; do
            [ -n "$experiment" ] || continue
            n=$((n + 1))
            variant_args=()
            for arg in $experiment; do
                variant_args+=(--cmake-arg "$arg")
            done
            echo "==> experiment $n: $experiment"
            bash "$BENCH_DIR/bench.sh" --src "$CAND_SRC" --mode candidate --tag "trace_variant$n" --rounds 1 --trace \
                --keep --out "$OUT" "${variant_args[@]}" || echo "==> traced experiment $n failed (rc=$?); continuing"
            trace_reports "trace_variant$n"
            rm -rf "$OUT/ws_trace_variant${n}_r1"
            bash "$BENCH_DIR/bench.sh" --src "$CAND_SRC" --mode candidate --tag "variant${n}_r1" --rounds 1 \
                "${job_args[@]}" --out "$OUT" "${variant_args[@]}"
        done
    fi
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
if [ "${ROUNDTRIP_FAILED:-0}" = 1 ]; then
    echo "==> FAILED: the round trip through the endpoints of the DDS interface layer did not pass (logs/*_roundtrip.txt)" >&2
    exit 1
fi
