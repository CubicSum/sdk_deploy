#!/usr/bin/env bash
# The round trip through the endpoints of the S10 DDS interface layer of a
# workspace that was built and installed (roundtrip/roundtrip.cpp): a message
# of every topic the SDK subscribes to goes from a typed publisher of the test
# to the callback of the SDK's subscription, and a JointsDataCmd from the
# publisher of the SDK to a typed subscription of the test. Exits 0 when the
# six messages arrived with the values that were sent.
#
# Usage: endpoint_roundtrip.sh <workspace>     (with build/ and install/)
set -uo pipefail
WS=${1:?the workspace that was built}
BENCH=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
[ -f "$WS/install/setup.bash" ] || { echo "no install space in $WS" >&2; exit 2; }
SDK=""
for candidate in "$WS"/src/S10_sdk_deploy "$WS"/src/s10_sdk_deploy; do
    [ -f "$candidate/interface/robot/hardware/dds_endpoints.hpp" ] && SDK=$candidate
done
[ -n "$SDK" ] || { echo "no S10_sdk_deploy with endpoint factories (interface/robot/hardware/dds_endpoints.hpp) in $WS/src: the round trip does not apply to this tree" >&2; exit 2; }

set +u
# shellcheck disable=SC1091
source "$WS/install/setup.bash"
set -u
BUILD="$WS/endpoint_roundtrip"
rm -rf "$BUILD"
cmake -S "$BENCH/roundtrip" -B "$BUILD" -DS10_SDK_DIR="$SDK" > "$BUILD.configure.log" 2>&1 || {
    tail -n 20 "$BUILD.configure.log"; exit 1; }
cmake --build "$BUILD" -j4 > "$BUILD.build.log" 2>&1 || { tail -n 20 "$BUILD.build.log"; exit 1; }
timeout 120 "$BUILD/roundtrip"
