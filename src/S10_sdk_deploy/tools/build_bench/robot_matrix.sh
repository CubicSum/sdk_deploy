#!/usr/bin/env bash
# On the robot, in one go: the baseline and the candidate as it is, then the
# candidate with each switch of the build that the choice of its defaults
# depends on. The defaults were chosen for four big and four little cores from
# measurements on four equal cores; this says whether that choice holds.
#
# Usage: robot_matrix.sh <src of the baseline> <src of the candidate> <out>
#   for example, after "git worktree add ../sdk_deploy-base aebe93a7", from the
#   root of this branch:
#     bash src/S10_sdk_deploy/tools/build_bench/robot_matrix.sh ../sdk_deploy-base/src src ~/bench-out
#
# Needs ROS 2 sourced (jazzy on the S10). Takes about half an hour.

set -euo pipefail

[ $# -eq 3 ] || { sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
BASE=$1
CAND=$2
OUT=$3
B=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

run() {  # run <mode> <src> <tag> <rounds> [arguments of bench.sh]...
    local mode=$1 src=$2 tag=$3 rounds=$4
    shift 4
    echo "==> $tag"
    bash "$B/bench.sh" --src "$src" --mode "$mode" --tag "$tag" --rounds "$rounds" --out "$OUT" "$@"
}

# one traced round each: the timeline says where the time went
run baseline "$BASE" trace_baseline 1 --trace
run candidate "$CAND" trace_candidate 1 --trace
# the measurement
run baseline "$BASE" baseline 3
run candidate "$CAND" candidate 3
# the switches, two rounds each
run candidate "$CAND" batch3 2 --cmake-arg -DS10_ENDPOINT_BATCH_SIZE=3
run candidate "$CAND" shared_endpoints 2 --cmake-arg -DS10_GENERIC_ENDPOINTS=ON
run candidate "$CAND" shared_split 2 --cmake-arg -DS10_GENERIC_ENDPOINTS=ON --cmake-arg -DS10_DDS_LAYER_SPLIT=ON
# the onboard computer has four big and four little cores; with the official
# command make starts eight jobs at a time, so a long file can land on a
# little core. With AUTO the DDS interface layer, the longest files, is
# compiled on the big cores only; everything else runs where it lands.
run candidate "$CAND" pin_big_cores 2 --cmake-arg -DS10_BIG_CORES=AUTO
run candidate "$CAND" shared_pin 2 --cmake-arg -DS10_GENERIC_ENDPOINTS=ON --cmake-arg -DS10_BIG_CORES=AUTO
run candidate "$CAND" lookups_every_time 2 --cmake-arg -DROSIDL_LOOKUPS_ONCE=OFF
run candidate "$CAND" headers_at_build 2 --cmake-arg -DROSIDL_BATCH_AT_CONFIGURE=OFF
run candidate "$CAND" stock_generated 2 --cmake-arg -DDRDDS_UNITY_BUILD=OFF
run candidate "$CAND" stock_generators 2 --cmake-arg -DROSIDL_BATCH=OFF

python3 "$B/summarize.py" < "$OUT/results.tsv" | tee "$OUT/summary.md"
echo
echo "Send $OUT/results.tsv, $OUT/summary.md and $OUT/logs/ (the timelines and the compiler time reports are in there)."
