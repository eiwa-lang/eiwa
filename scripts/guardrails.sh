#!/bin/sh
# Correctness guardrails for compiler/emission changes.
# See compiler-speed.md (A4.0) and docs/perf-plan-incremental-cache.md.
#
#   1. zig build                    (skip with --skip-build)
#   2. zig build test               (Zig unit tests)
#   3. eiwac test                   (full native suite; skip with --skip-native)
#   4. JIT vs AOT parity            (stdout+stderr+exit code, fixed sample list)
#   5. determinism                  (two cold builds -> identical deps object)
#   6. multi-module generic type    (build + run; entry unit must not stub sibling unit symbols)
#   7. IR golden corpus             (10 tiny cases + 2 real CLI/LSP graph cases)
#   8. CLI link flags               (-L/-l/-Wl,... reach link, no compile warnings)
#
# Usage: scripts/guardrails.sh [--skip-build] [--skip-native]
# Full run takes ~2 minutes (the native suite dominates).
set -eu
LC_ALL=C
export LC_ALL

root=$(cd "$(dirname "$0")/.." && pwd)
eiwac="$root/bin/eiwac"
eiwa="$root/bin/eiwa"
skip_build=0
skip_native=0
for arg in "$@"; do
    case "$arg" in
        --skip-build) skip_build=1 ;;
        --skip-native) skip_native=1 ;;
        *) echo "unknown arg: $arg" >&2; exit 2 ;;
    esac
done
[ -x "$eiwac" ] || { echo "missing $eiwac (run: zig build)" >&2; exit 1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failed=0
pass() { printf '  ok    %s\n' "$1"; }
fail() { printf '  FAIL  %s\n' "$1"; failed=1; }

if [ "$skip_build" -eq 0 ]; then
    printf '== zig build\n'
    ( cd "$root" && zig build )
fi

printf '== zig build test\n'
( cd "$root" && zig build test )

if [ "$skip_native" -eq 0 ]; then
    printf '== eiwac test (full native suite)\n'
    if ( cd "$root" && "$eiwac" test > "$work/native.log" 2>&1 ); then
        tail -1 "$work/native.log" | sed 's/^/  /'
    else
        failing=$(awk '/^--- .* ---$/{if(f!=""&&!xf&&bad)print f; f=$2; xf=0; bad=0; next} /^\[XFAIL\]/{xf=1} /^\*\[FAIL\]/{bad=1} END{if(f!=""&&!xf&&bad)print f}' "$work/native.log" | sort -u)
        http_sec=$(awk -v t="http_test.ei" '$0=="--- " t " ---"{show=1; next} /^--- .* ---$/{show=0} show{print}' "$work/native.log")
        if [ "$failing" = "http_test.ei" ] && command -v curl >/dev/null 2>&1 && \
           printf '%s\n' "$http_sec" | grep -q "Assertion failed" && \
           ! printf '%s\n' "$http_sec" | grep -qE "error:|terminated" && \
           ! curl -sS -m 5 -o /dev/null https://httpbin.org/get 2>/dev/null; then
            printf '  skip  http_test.ei (httpbin.org unreachable)\n'
        else
            fail "native suite"
            tail -20 "$work/native.log" | sed 's/^/    /'
        fi
    fi
fi

# Samples with deterministic output that actually run (library-only samples are
# excluded: no entry point).
printf '== JIT vs AOT parity\n'
for name in arrays_and_loops enum_sample exception_sample money_sample map_sample \
            generic_methods_sample lambda_sample body_fields_sample init_sample main noop \
            composition companion_sample; do
    src="$root/samples/$name.ei"
    cache="$work/cache.parity.$name"
    rm -rf "$cache"
    rc_jit=0; rc_aot=0
    ( cd "$root" && EIWA_CACHE_DIR="$cache" "$eiwac" run "$src" ) \
        > "$work/$name.jit" 2>&1 || rc_jit=$?
    ( cd "$root" && EIWA_CACHE_DIR="$cache" "$eiwac" run --aot "$src" ) \
        > "$work/$name.aot" 2>&1 || rc_aot=$?
    if [ "$rc_jit" -eq "$rc_aot" ] && cmp -s "$work/$name.jit" "$work/$name.aot"; then
        pass "$name"
    else
        fail "$name (exit $rc_jit/$rc_aot)"
        diff "$work/$name.jit" "$work/$name.aot" | head -8 | sed 's/^/    /'
    fi
done

printf '== determinism (deps object bytes)\n'
printf 'init {\n    print("hi")\n}\n' > "$work/hello.ei"
for n in a b; do
    rm -rf "$work/det.$n"
    ( cd "$root" && EIWA_CACHE_DIR="$work/det.$n" \
        "$eiwac" build -o "$work/det.$n.bin" "$work/hello.ei" > /dev/null 2>&1 )
done
objs_a=$(cd "$work/det.a/objects" 2>/dev/null && shasum * | sort)
objs_b=$(cd "$work/det.b/objects" 2>/dev/null && shasum * | sort)
if [ -n "$objs_a" ] && [ "$objs_a" = "$objs_b" ]; then
    pass "deps object identical across cold caches"
else
    fail "deps object differs across cold caches"
    printf '    A: %s\n    B: %s\n' "$objs_a" "$objs_b"
fi
if cmp -s "$work/det.a.bin" "$work/det.b.bin"; then
    pass "binary identical"
else
    printf '  info  binary bytes differ (linker UUID); objects are the gate\n'
fi

printf '== multi-module generic type\n'
cache="$work/cache.generic"
if ( cd "$root" && EIWA_CACHE_DIR="$cache" "$eiwac" build -o "$work/generic_mod.bin" \
        samples/tests/fixtures/generic_module/main.ei > "$work/generic.log" 2>&1 ) && \
   [ "$("$work/generic_mod.bin")" = "43" ]; then
    pass "generic type in imported module"
else
    fail "generic type in imported module"
    tail -8 "$work/generic.log" | sed 's/^/    /'
fi

printf '== IR golden\n'
if ( cd "$root" && sh scripts/ir-golden.sh > "$work/golden.log" 2>&1 ); then
    pass "IR golden corpus"
else
    fail "IR golden corpus"
    tail -12 "$work/golden.log" | sed 's/^/    /'
fi

printf '== CLI link flags\n'
cache="$work/cache.linkflags"
if ( cd "$root" && EIWA_CACHE_DIR="$cache" "$eiwac" build -L/tmp -L /tmp -l z -Wl,-rpath,/tmp \
        -o "$work/linkflags.bin" samples/when_sample.ei > "$work/linkflags.log" 2>&1 ) && \
   ! grep -q "unused during compilation" "$work/linkflags.log"; then
    pass "link-only flags reach the linker without compile warnings"
else
    fail "link-only flags filtered from compile phase"
    tail -8 "$work/linkflags.log" | sed 's/^/    /'
fi
printf 'int eiwa_order_probe(void);\n' > "$work/order_probe.h"
printf 'int eiwa_order_probe(void) { return 42; }\n' > "$work/order_probe.c"
cc -c -o "$work/order_probe.o" "$work/order_probe.c"
ar rcs "$work/libeiwa_order_probe.a" "$work/order_probe.o"
cat > "$work/order_probe.ei" <<EOF
@Header("$work/order_probe.h")
lib OrderProbe {
    @Alias("eiwa_order_probe")
    fun probe(): Int
}
init {
    assert(OrderProbe.probe() == 42)
}
EOF
cache="$work/cache.linkorder"
if ( cd "$root" && EIWA_CACHE_DIR="$cache" "$eiwac" build -L "$work" -l eiwa_order_probe \
        -o "$work/order_probe.bin" "$work/order_probe.ei" > "$work/linkorder.log" 2>&1 ) && \
   "$work/order_probe.bin" > /dev/null 2>&1; then
    pass "link libraries resolved after objects"
else
    fail "link library flags ordered after objects"
    tail -8 "$work/linkorder.log" | sed 's/^/    /'
fi

if [ -n "${EIWA_GUARD_PROJECT:-}" ]; then
    printf '== guard project (build): %s\n' "$EIWA_GUARD_PROJECT"
    if [ -x "$eiwa" ] && ( cd "$EIWA_GUARD_PROJECT" && EIWAC="$eiwac" "$eiwa" build -o "$work/guard_proj_bin" > "$work/proj.log" 2>&1 ); then
        tail -1 "$work/proj.log" | sed 's/^/  /'
    else
        fail "guard project build"
        tail -20 "$work/proj.log" | sed 's/^/    /' 2>/dev/null || true
    fi
fi

if [ "$failed" -ne 0 ]; then
    echo "GUARDRAILS FAILED"
    exit 1
fi
echo "ALL GUARDRAILS PASSED"
