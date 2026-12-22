#!/usr/bin/env bash
# Compare the code that rosidl generated in two build workspaces of drdds, file
# by file: the content of every generated file, with the workspace path
# replaced, is hashed and the two listings are diffed. Both builds must have
# run with the same PYTHONHASHSEED (bench.sh --trace sets it to 0), because
# the include order of the generated C code follows the interpreter's hash seed.
#
# Usage: compare_generated.sh <baseline workspace> <candidate workspace>
# Prints one line per generator directory and a total; exits 1 when files differ.

set -uo pipefail
A=${1:?baseline workspace}
B=${2:?candidate workspace}

# listing <workspace root>: "<relative path> <sha256>" of every generated file
listing() {
    local ws=$1 dir="$1/build/drdds" sub f
    [ -d "$dir" ] || return 0
    for sub in "$dir"/rosidl_*/; do
        [ -d "$sub" ] || continue
        find "$sub" -type f | LC_ALL=C sort | while IFS= read -r f; do
            printf '%s  %s\n' "${f#"$dir"/}" "$(sed "s|$ws|<workspace>|g" "$f" | sha256sum | cut -d' ' -f1)"
        done
    done
}

listing "$A" > /tmp/compare_generated.a.$$
listing "$B" > /tmp/compare_generated.b.$$
total=$(wc -l < /tmp/compare_generated.a.$$ | tr -d ' ')
if diff /tmp/compare_generated.a.$$ /tmp/compare_generated.b.$$ > /tmp/compare_generated.diff.$$; then
    differing=0
else
    differing=$(grep -c '^[<>]' /tmp/compare_generated.diff.$$ || true)
fi

echo "generated code of drdds: $total files in the baseline, $differing lines of difference to the candidate"
for sub in "$A"/build/drdds/rosidl_*/; do
    [ -d "$sub" ] || continue
    name=$(basename "$sub")
    n=$(grep -c "^$name/" /tmp/compare_generated.a.$$ || true)
    d=$(grep -c "^[<>] $name/" /tmp/compare_generated.diff.$$ || true)
    if [ "$d" = 0 ]; then state="same"; else state="DIFFERENT"; fi
    printf '  %-40s %4s files  %s\n' "$name" "$n" "$state"
done
if [ "$differing" != 0 ]; then
    echo "differences (baseline <, candidate >), first 40 lines:"
    sed -n '1,40p' /tmp/compare_generated.diff.$$
fi
rm -f /tmp/compare_generated.a.$$ /tmp/compare_generated.b.$$ /tmp/compare_generated.diff.$$
[ "$total" != 0 ] || { echo "no generated files found in $A/build/drdds" >&2; exit 2; }
[ "$differing" = 0 ]
