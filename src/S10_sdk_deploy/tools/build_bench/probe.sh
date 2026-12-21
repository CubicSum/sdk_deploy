#!/usr/bin/env bash
# Build and run gains_probe against one S10_sdk_deploy source tree and check
# that the policy applies the expected kp / kd.
#
# Usage:
#   probe.sh --s10 <S10_sdk_deploy dir> [--platform arm|x86] \
#            --expect-kp <hip/hipy/knee kp> --expect-kd <hip/hipy/knee kd> [--out <dir>]
#
# The wheel joints keep kp = 0 and kd = 0.8 in both the original and the
# optimized SDK, so only the first three gains of a leg are given.
# Prints "PROBE_OK kp=... kd=..." on success and exits non-zero otherwise.

set -euo pipefail

BENCH_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
S10="" PLATFORM=arm EXPECT_KP="" EXPECT_KD="" OUT=""

while [ $# -gt 0 ]; do
    case "$1" in
        --s10) S10=$2; shift 2 ;;
        --platform) PLATFORM=$2; shift 2 ;;
        --expect-kp) EXPECT_KP=$2; shift 2 ;;
        --expect-kd) EXPECT_KD=$2; shift 2 ;;
        --out) OUT=$2; shift 2 ;;
        *) echo "probe.sh: unknown argument: $1" >&2; exit 2 ;;
    esac
done
[ -n "$S10" ] && [ -n "$EXPECT_KP" ] && [ -n "$EXPECT_KD" ] || {
    sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
S10=$(cd "$S10" && pwd)
OUT=${OUT:=$S10}
ORT="$S10/third_party/onnxruntime/$PLATFORM"
[ -f "$ORT/include/onnxruntime_cxx_api.h" ] || { echo "probe.sh: $ORT/include/onnxruntime_cxx_api.h not found" >&2; exit 1; }

# The original SDK keeps kp / kd inside the policy runner header; the optimized
# SDK links s10_policy_gains.cpp as well, and the policy runner itself has its
# definitions in src/ once the header-only application was split up.
sources=("$BENCH_DIR/gains_probe.cpp")
[ -f "$S10/run_policy/s10_policy_gains.cpp" ] && sources+=("$S10/run_policy/s10_policy_gains.cpp")
[ -f "$S10/src/s10_policy_runner.cpp" ] && sources+=("$S10/src/s10_policy_runner.cpp")

exe="$OUT/gains_probe"
c++ -std=c++17 -O2 -DNDEBUG \
    -I"$S10/include/types" -I"$S10/include/utils" -I"$S10/run_policy" \
    -I"$S10/third_party/eigen" -I"$ORT/include" \
    "${sources[@]}" -L"$ORT/lib" -Wl,-rpath,"$ORT/lib" -lonnxruntime -lpthread -o "$exe"

output=$("$exe" "$S10/policy/policy.onnx")
kp=$(printf '%s\n' "$output" | awk '$1 == "KP" { $1 = ""; print; exit }' | sed 's/^ *//')
kd=$(printf '%s\n' "$output" | awk '$1 == "KD" { $1 = ""; print; exit }' | sed 's/^ *//')

# Leg layout: hipx hipy knee wheel, repeated for fl fr hl hr.
awk -v kp="$kp" -v kd="$kd" -v want_kp="$EXPECT_KP" -v want_kd="$EXPECT_KD" 'BEGIN {
    n = split(kp, a, " "); m = split(kd, b, " ");
    ok = (n == 16 && m == 16);
    for (i = 1; i <= n && ok; i++) {
        wheel = ((i - 1) % 4 == 3);
        ekp = wheel ? 0 : want_kp; ekd = wheel ? 0.8 : want_kd;
        if (a[i] - ekp < -1e-4 || a[i] - ekp > 1e-4) ok = 0;
        if (b[i] - ekd < -1e-4 || b[i] - ekd > 1e-4) ok = 0;
    }
    if (ok) { printf "PROBE_OK kp=%s kd=%s\n", kp, kd; exit 0 }
    printf "PROBE_MISMATCH kp=%s (want hip/hipy/knee %s, wheel 0) kd=%s (want hip/hipy/knee %s, wheel 0.8)\n", kp, want_kp, kd, want_kd;
    exit 1
}' || { echo "probe output: $output" >&2; exit 1; }
