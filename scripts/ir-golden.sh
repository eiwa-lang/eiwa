#!/bin/sh
set -eu
LC_ALL=C
export LC_ALL

root=$(cd "$(dirname "$0")/.." && pwd)
eiwac="$root/bin/eiwac"
update=0
if [ "${1:-}" = "--update" ]; then
    update=1
fi
[ -x "$eiwac" ] || { echo "missing $eiwac (run: zig build)" >&2; exit 1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

extract_case() {
    awk '
        /^%/ {
            if ($0 ~ /^%[A-Za-z0-9_$.]*Golden[A-Za-z0-9_$.]* =/) print
            next
        }
        /^@/ {
            if ($0 ~ /^@[A-Za-z0-9_$.]*Golden[A-Za-z0-9_$.]* =/ && $0 !~ /_vtable =/) print
            next
        }
        /^define / {
            if ($0 ~ /@[A-Za-z0-9_$.]*Golden[A-Za-z0-9_$.]*\(/) {
                match($0, /@[A-Za-z0-9_$.]*Golden[A-Za-z0-9_$.]*\(/)
                sym = substr($0, RSTART + 1, RLENGTH - 2)
                if (sym ~ /_(also|apply|takeIf|takeUnless|echo|toString|hashCode|equals|annotation|annotation_String|fieldAnnotation|methodAnnotation|serdeFields|serialize|deserialize|byOrdinal|byName|list|values)$/) {
                    next
                }
                in_def = 1
                line = $0
                sub(/ #[0-9]+ \{$/, " {", line)
                print line
            }
            next
        }
        in_def {
            print
            if ($0 == "}") in_def = 0
            next
        }
    ' "$1"
}

extract_graph_case() {
    awk -v prefixes="$2" -v symbols="$3" '
        BEGIN {
            n = split(prefixes, pa, " ")
            for (i = 1; i <= n; i++) pfx[pa[i]] = 1
            m = split(symbols, sa, " ")
            for (i = 1; i <= m; i++) target[sa[i]] = 1
        }
        /^%/ {
            name = substr($1, 2)
            for (p in pfx) {
                if (index(name, p "_") == 1) {
                    print
                    break
                }
            }
            next
        }
        /^@/ {
            if ($0 ~ /^@eiwa_symbol_table / || $0 ~ /_vtable =/) next
            name = substr($1, 2)
            for (p in pfx) {
                if (index(name, p "_") == 1) {
                    print
                    break
                }
            }
            next
        }
        /^define / {
            match($0, /@[A-Za-z0-9_$.]+\(/)
            sym = substr($0, RSTART + 1, RLENGTH - 2)
            if (sym in target) {
                in_def = 1
                line = $0
                sub(/ #[0-9]+ \{$/, " {", line)
                print line
            }
            next
        }
        in_def {
            print
            if ($0 == "}") in_def = 0
            next
        }
    ' "$1"
}

check_golden() {
    name=$1
    got=$2
    golden="$root/samples/golden_ir/$name.ll"
    if [ "$update" -eq 1 ]; then
        cp "$got" "$golden"
        printf '  updated %s (%s lines)\n' "$name" "$(wc -l < "$golden" | tr -d ' ')"
    elif [ ! -f "$golden" ]; then
        printf '  FAIL  %s (missing golden)\n' "$name"
        failed=1
    elif cmp -s "$got" "$golden"; then
        printf '  ok    %s\n' "$name"
    else
        printf '  FAIL  %s (IR changed)\n' "$name"
        diff -u "$golden" "$got" | head -25 | sed 's/^/    /'
        failed=1
    fi
}

check_graph_case() {
    name=$1
    src=$2
    prefixes=$3
    symbols=$4
    count=$((count + 1))
    cache="$work/cache.$name"
    prefix="$work/dump.$name"
    mkdir -p "$cache"
    if ! ( cd "$root" && EIWA_CACHE_DIR="$cache" EIWA_DUMP_IR="$prefix" "$eiwac" build --no-cache \
            -o "$work/bin.$name" "$src" > "$work/log.$name" 2>&1 ); then
        printf '  FAIL  %s (build)\n' "$name"
        tail -6 "$work/log.$name" | sed 's/^/    /'
        failed=1
        return
    fi
    dump=$(ls "$prefix"*.ll 2>/dev/null | head -1 || true)
    if [ -z "${dump:-}" ]; then
        printf '  FAIL  %s (no IR dump)\n' "$name"
        failed=1
        return
    fi
    got="$work/got.$name.ll"
    extract_graph_case "$dump" "$prefixes" "$symbols" > "$got"
    if [ ! -s "$got" ] || ! grep -q '^define ' "$got"; then
        printf '  FAIL  %s (no graph IR extracted)\n' "$name"
        failed=1
        return
    fi
    check_golden "$name" "$got"
}

failed=0
count=0
for src in "$root"/samples/golden_ir/*.ei; do
    [ -f "$src" ] || continue
    name=$(basename "$src" .ei)
    count=$((count + 1))
    cache="$work/cache.$name"
    prefix="$work/dump.$name"
    mkdir -p "$cache"
    if ! ( cd "$root" && EIWA_CACHE_DIR="$cache" EIWA_DUMP_IR="$prefix" "$eiwac" build --no-cache \
            -o "$work/bin.$name" "samples/golden_ir/$name.ei" > "$work/log.$name" 2>&1 ); then
        printf '  FAIL  %s (build)\n' "$name"
        tail -6 "$work/log.$name" | sed 's/^/    /'
        failed=1
        continue
    fi
    dump=$(ls "$prefix"*.ll 2>/dev/null | head -1 || true)
    if [ -z "${dump:-}" ]; then
        printf '  FAIL  %s (no IR dump)\n' "$name"
        failed=1
        continue
    fi
    got="$work/got.$name.ll"
    extract_case "$dump" > "$got"
    if [ ! -s "$got" ] || ! grep -q '^define ' "$got"; then
        printf '  FAIL  %s (no Golden IR extracted)\n' "$name"
        failed=1
        continue
    fi
    check_golden "$name" "$got"
done

check_graph_case "graph_cli" "cli/src/main.ei" "helpers" "helpers_parseArgs helpers_stripInlineComment_String __eiwa_prog_main"
check_graph_case "graph_lsp" "lsp/src/main.ei" "analysis deps diagnostics index server store toolchain transport" "analysis_takeName_String analysis_wordAt_String_Int analysis_scanImports_String __eiwa_prog_main"

if [ "$failed" -ne 0 ]; then
    echo "IR GOLDEN FAILED"
    exit 1
fi
if [ "$update" -eq 1 ]; then
    echo "IR GOLDEN UPDATED ($count cases)"
else
    echo "IR GOLDEN OK ($count cases)"
fi
