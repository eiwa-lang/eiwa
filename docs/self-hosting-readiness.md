# Self-Hosting Readiness

Status: **Stage 0 (Zig compiler) — not ready to start Stage 1; ready to start de-risking.**
Snapshot: 2026-12-17. Owner: compiler team. Companion skills: `eiwa-self-hosting`, `eiwa-llvm-c-api`.

This doc records what is verified today, what blocks self-hosting, and the next concrete step. It is a living doc: update it when a gap closes or the stage label changes (same PR as the stage bump).

## Verdict

The language surface is ready enough to *write* a compiler in Eiwa (enums, closed unions with exhaustive `when`, contracts/skills, generics, closures, FFI with struct views, exceptions, `use`, collections, fs/io/process). **Slice 0 (2026-12-17) proved the LLVM C API is callable from Eiwa on macOS**: strings, out-parameters, arrays of `LLVMTypeRef`, verification errors and linking all work. Bitwise operators shipped (ADR 81, closing G1). Still missing before Stage 1: Linux verification, determinism (G4) and the scale/throughput number (G3). No Eiwa program larger than ~7.8k lines (the stdlib) has ever been compiled.

So: do **not** start porting passes. Close G3/G4 first, then start the slice ladder.

| Gate | State | Confidence |
|---|---|---|
| Lexical/syntactic/semantic stability | OK | high |
| Module/package/import behaviour | OK (`cli/src/main.ei` in Eiwa, `eiwa.yaml`) | high |
| Type system + generics | OK (monomorphization in `type_checker/`) | high |
| Diagnostics + source locations | Exists in Zig (ADR 49); **API for Eiwa code unverified** | low |
| Stdlib primitives for a compiler | OK: bitwise operators `& \| ^ ~ << >>` on `Int` (ADR 81) | high |
| Deterministic output | Cache exists (ADR 58/78); **byte-equality unverified** | none |
| Test coverage | 1037 native tests, all green | high |
| Documented LLVM boundary | ADR 46/48 + `eiwa-llvm-c-api` skill; Slice 0 green on macOS | high |
| Reproducible Stage 0 build | `build.zig` + pinned LLVM 21 | high |
| Stage-bump procedure | Documented in `eiwa-self-hosting` | high |
| Scale (a compiler-sized Eiwa program) | **Unproven** | none |
| Compile-time throughput at that scale | **Unmeasured** | none |

## Evidence (reproduce before trusting this doc)

```bash
./bin/eiwac test                                   # 1045 pass; 3 env-fail (LSP bin/eiwa, httpbin), ~90s (2026-12-17)
find src -name '*.zig' -exec cat {} + | wc -l      # 41509 Zig lines; emitter subtree ~14.7k
find src/std -name '*.ei' -exec cat {} + | wc -l   # 7800 Eiwa lines (stdlib)
find lsp   -name '*.ei' -exec cat {} + | wc -l     # 3781 (language server, Eiwa)
find cli   -name '*.ei' -exec cat {} + | wc -l     # 1697 (developer CLI, Eiwa)
./bin/eiwac test samples/tests/bitwise_ops_test.ei # bitwise G1 coverage (ADR 81)
ls samples/tests/*_test.ei | wc -l                 # 239 files -> 1037 test blocks
```

## Gaps (ranked)

### G1 — Bitwise operators. **Resolved (ADR 81, 2026-12-17).**
`&`, `|`, `^`, `~`, `<<`, `>>` work on `Int` only (`Double` is a `TypeError`); `>>` is arithmetic (sign-preserving); `List<List<Int>>` still parses (`>>` is recognized from two `>` tokens in expressions). Tests: `samples/tests/bitwise_ops_test.ei` and `bitwise_double_xfail_test.ei`. Pending: logical right shift (`>>>`) and custom-type overloading, neither needed for the compiler port.

### G2 — LLVM C API from Eiwa is unproven. **Resolved on macOS by Slice 0 (2026-12-17); Linux pending.**
The C API surface was exercised only from Zig (`src/backend/llvm_emitter/c_bindings.zig`, LLVM 21). Slice 0 proved from Eiwa: `String` parameters pass C strings; out-parameters work with `Memory.alloc<IntVar>` + `as Pointer`; arrays of `LLVMTypeRef` work via `gcMalloc(8)` + `storeInt64(ty as Int)`; `@Int32` works per position (function = return, parameter = that param; ADR 80); `LLVMVerifyModule` error strings are readable and freed with `LLVMDisposeMessage`; linking works with `-L<llvm>/lib -lLLVM-21` (warns "unused during compilation" but reaches the linker). Still unproven: Linux link flags, `LLVMBool` return values in the negative range, callbacks.
Known traps (found by Slice 0): `LLVMVerifierFailureAction` must be `2` (`LLVMReturnStatusAction`) — `0` is `LLVMAbortProcessAction` and aborts the whole process even inside the JIT host. `@Int32` used to apply to **all** `Int` parameters of a function, making `LLVMConstInt(Ty, unsigned long long, LLVMBool)` unrepresentable — fixed by ADR 80 (per-position `@Int32`).

### G3 — Scale unproven. **High risk.**
The compiler is 41.5k Zig lines; the largest Eiwa programs are stdlib (7.8k), LSP (3.8k), CLI (1.7k). Nothing demonstrates that a 20–40k-line Eiwa module graph compiles, type-checks and emits within usable time/memory.
Action: after Slice 0, generate a synthetic 40k-line Eiwa program (concatenated modules, not one file) and record clean compile time + peak RSS. This is the number that decides whether Stage 1 is feasible, not a language feature.

### G4 — Determinism unverified. **Gate.**
Cache keys (ADR 58/78) assume determinism, and Stage 1/Stage 2 comparison is meaningless without it. Not verified: two builds of the same source producing byte-identical `.o`; emission order independent of hash-map iteration; no addresses/UUIDs in symbols.
Action: build the same sample twice, `cmp` the objects; then do it with `EIWA_DUMP_IR` and a normalized `.ll` diff. Any nondeterminism gets one written explanation here, not a silent skip.

### G5 — Diagnostics API for Eiwa code. **Unknown.**
Diagnostics/ICE exist (`src/core/diagnostics.zig`, ADR 49), but a self-hosted frontend needs spans, snippets and multi-error reporting *callable from Eiwa*. Unknown whether anything beyond `Exception` is exposed.
Action: read `src/std` for a diagnostics surface; if absent, design the minimum (span type + reporter contract) before Stage 1 lexer.

### G6 — No IR/golden conformance harness. **Unknown, likely gap.**
The 1037 tests are behavioural (run and assert). Stage 1 needs structural comparison against Stage 0: `.ll` golden files per feature, normalized. `EIWA_DUMP_IR` exists; a corpus + diff tool does not (unverified).
Action: after Slice 0, capture `.ll` for ~10 representative samples as the initial corpus.

### G7 — Documentation drift. **Low, partially fixed.**
`AGENTS.md` pointed at deleted paths (`src/core/types.zig`, `src/frontend/parser.zig`, `tests/`, `src/core/coroutines.zig`); fixed 2026-12-12. `docs/architecture.md`'s module map was not re-verified against the tree.
Action: verify the architecture map in the next docs touch; anchor on symbols, not paths.

## What already works (do not rebuild)

- Struct views over raw memory (`Pointer as Type`, 8-byte `_desc` header), C function pointers (`funPointer`), out-parameter slots (`Memory.alloc<T>`), varargs, `@Int32` sign handling, `@Alias`/`@Header`/`@Link`/`@Source`.
- Closed `union` + exhaustive `when`, `enum`, smart casting, operator overloading via `contract`.
- Resource discipline with `use { ... }` (needed for every LLVM handle).
- `List`/`Map`/`Set`, string building, JSON/YAML, fs/io/process, exceptions, coroutines and a working scheduler.
- `samples/tests` harness that already gates the compiler: keep it green during any port.

## Next step — Slice 0: LLVM FFI smoke test (DONE 2026-12-17, macOS)

Result: `samples/selfhost_llvm_smoke.ei` passes `run` (JIT) and `build` (link with `-L/opt/homebrew/opt/llvm@21/lib -lLLVM-21`). It emits `define i32 @f() { ret i32 0 }`, `declare i32 @g(i32)` (array of `LLVMTypeRef`), verifies clean, and exercises the verifier failure path (error written to the out-param, read back, disposed).
Remaining for this slice: repeat on Linux (apt `llvm-21-dev` link flags), and turn the side observations into fixes: `eiwac build -L/-l` prints clang "unused during compilation" warnings, and `@Link` cannot discover libLLVM from pkg-config.

```kotlin
@Header("<llvm-c/Core.h>")
lib NativeLLVM {
    ... // see samples/selfhost_llvm_smoke.ei
}
```

Acceptance met on macOS: `run` writes `.ll` with `define i32 @f()` and `declare i32 @g(i32)`; `build` links and runs; error out-param is read and disposed with `LLVMDisposeMessage`.
Traps found: `LLVMVerifierFailureAction` must be `2` (`LLVMReturnStatusAction`) — `0` = `LLVMAbortProcessAction` aborts the process; `eiwac run` (JIT) resolves LLVM symbols because the `eiwac` host already links libLLVM, but a `build` binary needs explicit `-L/-l`. The `@Int32`-on-all-`Int`-params trap was fixed by ADR 80 (per-position annotation).
If a future unknown fails: array of `LLVMTypeRef` or out-params unsupported → add a tiny C wrapper (the `src/runtime/third_party/` pattern); string conversion missing → add it to `std/core.ei`; bitwise needed → close G1 first.

## Slice ladder (after Slice 0; one PR each)

1. Context/module/builder/int/ptr/function types; emit one function (§done by Slice 0).
2. Globals, string constants, allocas/loads/stores with opaque-pointer discipline.
3. Control flow: blocks, `br`/`condbr`/`switch`, `phi`.
4. Structs/unions/vtables (ADR 47/73) — the hard one; needs named recursive structs.
5. Attributes, atomics, exception frames.
6. Target machine, object emission, link driver.
7. Pass pipeline (`LLVMRunPasses`) + IR dumps.
8. JIT.

Each slice gates on: verifier-clean module, normalized `.ll` equal to Stage 0 on the fixture set, `./bin/eiwac test` still green, and no regression in clean-compile time.

## Definition of "ready to start Stage 1"

All of:
- G1 resolved (bitwise operators shipped, ADR 81).
- Slice 0 green on macOS and Linux.
- G4 measured: two identical builds produce identical objects, or the difference is explained and documented.
- G3 measured: 40k-line synthetic graph compiled; wall time and peak RSS recorded here.
- G5 decided: span/reporter API named and available to Eiwa.
- G6 started: initial `.ll` golden corpus committed.
- `docs/architecture.md` module map verified; stage-bump checklist updated in the same PR.

## Non-goals

- Porting passes before Slice 0 passes.
- Replacing the Zig CLI, LSP or stdlib as part of the port.
- Custom LLVM passes (no stable C API) or shelling out to `llc`/`clang` (ADR 46/48).
- Byte-identical binaries across LLVM patch versions; only within a pinned toolchain.
- Promising release builds from the self-hosted compiler before Stage 1/Stage 2 agree on the corpus.

## Slice 0 log

| Date | Platform | Link flags | Arrays of refs | Out-params | Strings | Result |
|---|---|---|---|---|---|---|
| 2026-12-17 | macOS arm64, LLVM 21.1.8 (Homebrew) | `eiwac build -L/opt/homebrew/opt/llvm@21/lib -lLLVM-21` (clang warns "unused during compilation"; flags reach the linker) | OK: `Standard.gcMalloc(8)` + `storeInt64(i32 as Int)` → `declare i32 @g(i32)` | OK: `Memory.alloc<IntVar>`, `verifyModule` writes error, read via `as Pointer`, `LLVMDisposeMessage` | OK: `String` parameters pass `char*` | PASS; `run` (JIT) and `build` (native) green |