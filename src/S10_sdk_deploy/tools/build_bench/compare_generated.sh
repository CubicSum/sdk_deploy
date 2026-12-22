#!/usr/bin/env bash
# Compare what the build of drdds produced in two workspaces, the baseline
# and the candidate: the code that rosidl generated, file by file, and the
# libraries that were linked from it.
#
#   generated files   the content of every file under build/drdds/rosidl_*,
#                     with the workspace path replaced, is hashed and the two
#                     listings are diffed. A file that is a binary (the Python
#                     extension modules that rosidl_generator_py copies into
#                     its directory) is compared by what it contains: its
#                     code and data sections, its dynamic symbols, and the
#                     dynamic section (the libraries it needs, its soname and
#                     its run path), with the workspace path replaced. What is
#                     left out on purpose: the build id, which is a hash of the
#                     file and changes with any of the above.
#   libraries         build/drdds/*.so and *.a: the symbols each defines
#                     (nm), as a set. A library that exists in one tree only is
#                     listed, not compared.
#
# Both builds must have run with the same PYTHONHASHSEED (bench.sh --trace
# sets it to 0), because the include order of the generated C code follows the
# interpreter's hash seed.
#
# Usage: compare_generated.sh <baseline workspace> <candidate workspace>
# Prints one line per generator directory, the libraries, and a total; exits 1
# when generated files differ or two libraries of the same name define
# different symbols.

set -uo pipefail
A=${1:?baseline workspace}
B=${2:?candidate workspace}

is_elf() {
    [ "$(head -c 4 "$1" 2>/dev/null | od -An -c | tr -d ' ')" = '177ELF' ]
}

# fingerprint <file> <workspace>: one hash for a binary
fingerprint() {
    local f=$1 ws=$2 tmp
    tmp=$(mktemp -d)
    {
        readelf -d --wide "$f" | sed -E 's/^ *0x[0-9a-f]+ +//' | sed "s|$ws|<workspace>|g" | LC_ALL=C sort
        nm -D --defined-only "$f" | awk '{print $NF}' | LC_ALL=C sort
        for section in .text .rodata .data.rel.ro .init_array .fini_array; do
            objcopy --dump-section "$section=$tmp/section" "$f" /dev/null 2>/dev/null || continue
            printf '%s ' "$section"
            sed "s|$ws|<workspace>|g" "$tmp/section" | sha256sum | cut -d' ' -f1
        done
    } | sha256sum | cut -d' ' -f1
    rm -rf "$tmp"
}

# listing <workspace root>: "<relative path> <sha256>" of every generated file
listing() {
    local ws=$1 dir="$1/build/drdds" sub f
    [ -d "$dir" ] || return 0
    for sub in "$dir"/rosidl_*/; do
        [ -d "$sub" ] || continue
        find "$sub" -type f | LC_ALL=C sort | while IFS= read -r f; do
            if is_elf "$f"; then
                printf '%s  %s\n' "${f#"$dir"/}" "binary $(fingerprint "$f" "$ws")"
            else
                printf '%s  %s\n' "${f#"$dir"/}" "$(sed "s|$ws|<workspace>|g" "$f" | sha256sum | cut -d' ' -f1)"
            fi
        done
    done
}

# defined_symbols <library>: the names of the symbols a library defines
defined_symbols() {
    case "$1" in
        *.a) nm -g --defined-only "$1" 2>/dev/null ;;
        *) nm -D --defined-only "$1" 2>/dev/null ;;
    esac | awk 'NF == 3 && $2 ~ /^[TDBRWC]$/ {print $3}'
}

# symbols <build directory of drdds>: "<library>: <symbol>" of every library
symbols() {
    local dir=$1 lib
    for lib in "$dir"/*.so "$dir"/*.a; do
        [ -f "$lib" ] || continue
        defined_symbols "$lib" | LC_ALL=C sort -u | sed "s|^|$(basename "$lib"): |"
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

# the libraries linked from the generated code: the symbols they define
symbols "$A/build/drdds" > /tmp/compare_generated.symbols.a.$$
symbols "$B/build/drdds" > /tmp/compare_generated.symbols.b.$$
library_differs=0
echo
echo "symbols of the libraries of drdds (a library that exists in one tree only is listed):"
for lib in $(ls "$A/build/drdds"/*.so "$A/build/drdds"/*.a "$B/build/drdds"/*.so "$B/build/drdds"/*.a 2>/dev/null | xargs -n1 basename | LC_ALL=C sort -u); do
    a=$(grep -c "^$lib: " /tmp/compare_generated.symbols.a.$$ || true)
    b=$(grep -c "^$lib: " /tmp/compare_generated.symbols.b.$$ || true)
    if [ "$a" = 0 ]; then
        printf '  %-50s %4s symbols  candidate only\n' "$lib" "$b"
    elif [ "$b" = 0 ]; then
        printf '  %-50s %4s symbols  baseline only\n' "$lib" "$a"
    else
        d=$(diff <(grep "^$lib: " /tmp/compare_generated.symbols.a.$$) <(grep "^$lib: " /tmp/compare_generated.symbols.b.$$) | grep -c '^[<>]' || true)
        if [ "$d" = 0 ]; then state="same"; else state="DIFFERENT ($d lines)"; library_differs=1; fi
        printf '  %-50s %4s symbols  %s\n' "$lib" "$a" "$state"
    fi
done
rm -f /tmp/compare_generated.a.$$ /tmp/compare_generated.b.$$ /tmp/compare_generated.diff.$$ \
      /tmp/compare_generated.symbols.a.$$ /tmp/compare_generated.symbols.b.$$
[ "$total" != 0 ] || { echo "no generated files found in $A/build/drdds" >&2; exit 2; }
[ "$differing" = 0 ] || exit 1
[ "$library_differs" = 0 ]
