#!/bin/sh
# Compile-speed benchmark for eiwac / eiwa (see docs/perf-plan-incremental-cache.md).
#
# Every scenario uses a throwaway EIWA_CACHE_DIR, so "cold" is really cold and
# the shared ~/.eiwa/cache never leaks in. Sources are copied to a temp dir:
# the benchmark never edits a tracked file. Reports median[min-max] seconds:
#
#   cold  fresh cache, full build
#   edit  one source file changed, then build
#   warm  identical rebuild (must be a cache hit)
#   check type-check only
#
#   zig build
#   scripts/bench-compile.sh [trials] [project-dir ...]
#
# A project dir needs eiwa.yaml at its root (src/main.ei as entry).
set -eu
LC_ALL=C
export LC_ALL

root=$(cd "$(dirname "$0")/.." && pwd)
eiwac="$root/bin/eiwac"
eiwa="$root/bin/eiwa"
trials=2
if [ "$#" -gt 0 ] && [ "$1" -ge 1 ] 2>/dev/null; then trials=$1; shift; fi
[ -x "$eiwac" ] || { echo "missing $eiwac (run: zig build)" >&2; exit 1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

timed() {
    { /usr/bin/time -p "$@" >/dev/null; } 2>"$work/time.err" || return 1
    awk '/^real/{print $2}' "$work/time.err"
}

# Peak RSS in MB (macOS `time -l`); empty when the platform can't report it.
peak_rss() {
    if /usr/bin/time -l true >/dev/null 2>&1; then
        /usr/bin/time -l "$@" 2>&1 >/dev/null |
            awk '/maximum resident set size/{printf "%.0f", $1/1048576}'
    fi
}

# median[min-max] of one value per line in $1
stats() {
    sort -n "$1" | awk '{a[NR]=$1} END{
        if (NR == 0) { print "n/a"; exit }
        printf "%.2f[%.2f-%.2f]", a[int((NR+1)/2)], a[1], a[NR]
    }'
}

# scenario <label> <entry|-> <edit-file> <check-bin> <build-cmd...>
# entry `-` means the checker takes no file (project mode). Args, not env,
# because POSIX sh has no arrays.
scenario() {
    label=$1; entry=$2; edit_file=$3; check_bin=$4; shift 4
    for f in cold edit warm; do : > "$work/t.$label.$f"; done
    r=0
    while [ "$r" -lt "$trials" ]; do
        rm -rf "$work/cache.$label"
        t=$(EIWA_CACHE_DIR="$work/cache.$label" timed "$@")
        [ -n "$t" ] || { echo "$label: build failed" >&2; return 1; }
        echo "$t" >> "$work/t.$label.cold"
        echo "// bench $r" >> "$edit_file"
        t=$(EIWA_CACHE_DIR="$work/cache.$label" timed "$@")
        [ -n "$t" ] || { echo "$label: edit build failed" >&2; return 1; }
        echo "$t" >> "$work/t.$label.edit"
        t=$(EIWA_CACHE_DIR="$work/cache.$label" timed "$@") || { echo "$label: warm build failed" >&2; return 1; }
        echo "$t" >> "$work/t.$label.warm"
        r=$((r + 1))
    done
    if [ "$entry" = "-" ]; then
        check=$(timed "$check_bin" check)
    else
        check=$(timed "$check_bin" check "$entry")
    fi
    rm -rf "$work/cache.$label"
    rss=$(EIWA_CACHE_DIR="$work/cache.$label" peak_rss "$@")
    printf '%-22s cold %-16s edit %-16s warm %-16s check %-6s rss %sMB\n' \
        "$label" "$(stats "$work/t.$label.cold")" "$(stats "$work/t.$label.edit")" \
        "$(stats "$work/t.$label.warm")" "$check" "${rss:-?}"
}

gen_big() { # <n> <out>: N types with a method each, all reached from `init`
    awk -v n="$1" 'BEGIN {
        for (i = 0; i < n; i++)
            printf "type T%d {\n    val a: Int = %d\n    fun m%d(p: Int): Int { return p + this.a }\n}\n", i, i, i
        printf "init {\n    var s = 0\n"
        for (i = 0; i < n; i++)
            printf "    s = s + T%d().m%d(%d)\n", i, i, i
        printf "    print(s)\n}\n"
    }' > "$2"
}

printf 'init {\n    print("hi")\n}\n' > "$work/hello.ei"
gen_big 1000 "$work/big.ei"
cp -R "$root/cli" "$work/cli"

echo "compiler: $eiwac   trials: $trials   (seconds, median[min-max])"
scenario hello "$work/hello.ei" "$work/hello.ei" "$eiwac" \
    "$eiwac" build -o "$work/hello.bin" "$work/hello.ei"
scenario cli "$work/cli/src/main.ei" "$work/cli/src/main.ei" "$eiwac" \
    "$eiwac" build -o "$work/cli.bin" "$work/cli/src/main.ei"
scenario big-1000-types "$work/big.ei" "$work/big.ei" "$eiwac" \
    "$eiwac" build -o "$work/big.bin" "$work/big.ei"

# Real projects passed on the command line, built through the eiwa CLI.
[ -x "$eiwa" ] || exit 0
for proj in "$@"; do
    [ -f "$proj/eiwa.yaml" ] || { echo "skip $proj: no eiwa.yaml" >&2; continue; }
    name=$(basename "$proj")
    dest="$work/proj.$name"
    mkdir -p "$dest"
    cp -R "$proj/src" "$proj/eiwa.yaml" "$dest/"
    [ -d "$proj/locales" ] && cp -R "$proj/locales" "$dest/"
    [ -f "$proj/eiwa.freeze" ] && cp "$proj/eiwa.freeze" "$dest/"
    ( cd "$dest" && scenario "$name" "-" "$dest/src/main.ei" "$eiwa" "$eiwa" build )
done
