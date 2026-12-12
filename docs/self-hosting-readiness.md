# Self-Hosting Readiness

Status: **Stage 0 (Zig compiler) — not ready to start Stage 1; ready to start de-risking.**
Snapshot: 2026-12-12. Owner: compiler team. Companion skills: `eiwa-self-hosting`, `eiwa-llvm-c-api`.

This doc records what is verified today, what blocks self-hosting, and the next concrete step. It is a living doc: update it when a gap closes or the stage label changes (same PR as the stage bump).

## Verdict

The language surface is ready enough to *write* a compiler in Eiwa (enums, closed unions with exhaustive `when`, contracts/skills, generics, closures, FFI with struct views, exceptions, `use`, collections, fs/io/process). The **boundary is not proven**: nothing in the repo has ever called the LLVM C API from Eiwa, the standard library lacks bitwise operators, and no Eiwa program larger than ~7.8k lines (the stdlib) has ever been compiled. Determinism of emitted artifacts is unverified.

So: do **not** start porting passes. Do one small, disposable experiment (Slice 0) that forces every FFI question to be answered by the compiler instead of by reading docs.

| Gate | State | Confidence |
|---|---|---|
| Lexical/syntactic/semantic stability | OK | high |
| Module/package/import behaviour | OK (`cli/src/main.ei` in Eiwa, `eiwa.yaml`) | high |
| Type system + generics | OK (monomorphization in `type_checker/`) | high |
| Diagnostics + source locations | Exists in Zig (ADR 49); **API for Eiwa code unverified** | low |
| Stdlib primitives for a compiler | **Gap: no bitwise operators** | high |
| Deterministic output | Cache exists (ADR 58/78); **byte-equality unverified** | none |
| Test coverage | 1037 native tests, all green | high |
| Documented LLVM boundary | ADR 46/48 + `eiwa-llvm-c-api` skill | high |
| Reproducible Stage 0 build | `build.zig` + pinned LLVM 21 | high |
| Stage-bump procedure | Documented in `eiwa-self-hosting` | high |
| Scale (a compiler-sized Eiwa program) | **Unproven** | none |
| Compile-time throughput at that scale | **Unmeasured** | none |

## Evidence (reproduce before trusting this doc)

```bash
./bin/eiwac test                                   # 1037 tests pass, ~157s (2026-12-12)
find src -name '*.zig' -exec cat {} + | wc -l      # 41509 Zig lines; emitter subtree ~14.7k
find src/std -name '*.ei' -exec cat {} + | wc -l   # 7800 Eiwa lines (stdlib)
find lsp   -name '*.ei' -exec cat {} + | wc -l     # 3781 (language server, Eiwa)
find cli   -name '*.ei' -exec cat {} + | wc -l     # 1697 (developer CLI, Eiwa)
grep -rn "fun \(shl\|shr\|ushr\|xor\|and\|or\|inv\)" src/std   # no matches
ls samples/tests/*_test.ei | wc -l                 # 239 files -> 1037 test blocks
```

## Gaps (ranked)

### G1 — Bitwise operators are not declared. **Blocker.**
`src/std/` declares no `shl`/`shr`/`ushr`/`and`/`or`/`xor`/`inv`. A compiler needs them for hash mixing, alignment arithmetic, masks/flags, UTF-8 decoding, and descriptor/vtable encoding. Per AGENTS §2, an intrinsic without a declared signature is itself a violation.
Action: prove the language supports them at all with a 3-line `.ei` test; if yes, declare the signatures in `src/std/core.ei` with `@Primitive`; if no, this is a language feature, not a port task.

### G2 — LLVM C API from Eiwa is unproven. **Blocker for the port.**
The C API surface is exercised only from Zig (`src/backend/llvm_emitter/c_bindings.zig`, LLVM 21). Untested from Eiwa: `LLVMTypeRef *` arrays (`LLVMFunctionType`, `LLVMStructSetBody`, `LLVMAddIncoming`), out-parameters (`&target`, `&err`), enum/integer arguments (`LLVMBool`, `LLVMVerifierFailureAction`), NUL-terminated string literals as `Pointer`, and **how to link libLLVM** (`@Link("LLVM")` will not resolve via pkg-config).
Action: Slice 0 below. No reading, no ADR — compile something.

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

## Next step — Slice 0: LLVM FFI smoke test (half a day, throwaway)

Goal: make the five unknowns in G2 fail loudly now instead of inside a 5k-line emitter.

Deliverable: `samples/selfhost_llvm_smoke.ei` (disposable; not part of `samples/tests`):

```kotlin
@Header("<llvm-c/Core.h>")
lib NativeLLVM {
    @Alias("LLVMContextCreate") fun contextCreate(): Pointer
    @Alias("LLVMModuleCreateWithNameInContext") fun moduleCreate(name: Pointer, ctx: Pointer): Pointer
    @Alias("LLVMInt32TypeInContext") fun int32Type(ctx: Pointer): Pointer
    @Alias("LLVMFunctionType")
    @Int32
    fun functionType(ret: Pointer, params: Pointer, count: Int, vararg: Int): Pointer
    @Alias("LLVMAddFunction") fun addFunction(mod: Pointer, name: Pointer, fnty: Pointer): Pointer
    @Alias("LLVMAppendBasicBlockInContext") fun appendBlock(ctx: Pointer, fn: Pointer, name: Pointer): Pointer
    @Alias("LLVMCreateBuilderInContext") fun createBuilder(ctx: Pointer): Pointer
    @Alias("LLVMPositionBuilderAtEnd") fun positionAtEnd(b: Pointer, bb: Pointer): Void
    @Alias("LLVMConstInt")
    @Int32
    fun constInt(ty: Pointer, value: Int, signExtend: Int): Pointer
    @Alias("LLVMBuildRet") fun buildRet(b: Pointer, v: Pointer): Pointer
    @Alias("LLVMVerifyModule")
    @Int32
    fun verifyModule(mod: Pointer, action: Int, err: Pointer): Int
    @Alias("LLVMDisposeMessage") fun disposeMessage(msg: Pointer): Void
    @Alias("LLVMPrintModuleToFile")
    @Int32
    fun printToFile(mod: Pointer, path: Pointer, err: Pointer): Int
}
```

The program builds `define i32 @f() { ret i32 0 }`, verifies it, and writes `/tmp/eiwa_smoke.ll`.

Acceptance (all must pass, macOS + Linux):
1. `./bin/eiwac run samples/selfhost_llvm_smoke.ei` writes the `.ll`; it contains `define i32 @f()` and `ret i32 0`.
2. `./bin/eiwac build samples/selfhost_llvm_smoke.ei` links libLLVM and the binary runs.
3. The C-string path is proven (`moduleCreate("f", ctx)`).
4. The out-param + `@Int32` path is proven (`verifyModule` error string must be read and freed; note: `LLVMDisposeMessage` also needs a binding).
5. Result recorded in this doc: exact link flags used, one line per unknown.

Interpretation of failures:
- *No array of `LLVMTypeRef`* → add a tiny C wrapper (the vendored-wrapper pattern in `src/runtime/third_party/` already exists); list it as self-host infrastructure.
- *No out-params* → same wrapper answer; do not redesign the language for it.
- *Link fails* → fix the CLI/`@Link` path (`-L$(llvm-config --libdir) -lLLVM-21`); this must work before anything else.
- *Strings need a cast* → add the smallest conversion to `std/core.ei` and declare it.
- *Bitwise needed to make any of this work* → G1 confirmed as a hard blocker; stop and close G1 first.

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
- G1 resolved (bitwise declared, or the language feature added and tested).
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
| — | — | — | — | — | — | not run |
