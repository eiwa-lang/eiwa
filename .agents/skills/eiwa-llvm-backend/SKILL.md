---
name: eiwa-llvm-backend
description: Improve Eiwa's LLVM IR generation, pass pipeline, target-aware lowering, machine code, and backend diagnostics.
---

# Eiwa LLVM Backend Engineering

Eiwa targets LLVM. Generate IR that accurately expresses Eiwa semantics and gives LLVM enough information to optimize safely. C API mechanics (opaque pointers, lifetimes, target emission, determinism, FFI porting) live in `eiwa-llvm-c-api` — load it for any change that touches `c_bindings.zig` or a `LLVM*` call.

## Eiwa repo anchors

Stage 0 tree (Zig). Symbols outlive paths: if a file moved, follow the symbol (`eiwa-self-hosting` §Anchor policy).

- Emitter: `src/backend/llvm_emitter/core.zig` (module/prologue/passes/stubs/ownership), `expression.zig` (calls, dispatch, coercions), `statement.zig` (locals/allocas, control flow), `types.zig` (LLVM type mapping). Foreign `lib` bindings (the stdlib ones live in `src/std/`) carry `@Header`/`@Alias`.
- Runtime contract with AGENTS.md: never free/alloc raw — use `getHeapAllocFn`/`getHeapReallocFn` (GC-first when `prefer_gc_alloc`, zeroed).
- Representation is normative in ADR 47 (contract values are `{data, vtable}` fat pointers, one vtable per `(type, contract)`), ADR 73 (union identity by `{Type}_descriptor`), ADR 48 (stackless coroutines — no C runtime), ADR 58 §4 (split-unit ownership and the whole-program vtable pre-declaration protocol), ADR 78 (planned per-module units).
- Split emission gates: `unit_modules` / `unit_is_entry` / `unitOwns`; prologue items (GC ctor, argv, exception globals, `main`) belong to the entry unit; generated helpers/lambdas are `internal`.
- Verify step is not optional in the pipeline today (`LLVMVerifyModule` → ICE on failure, ADR 49). Dev pipeline is `mem2reg`; release `default<O3>`; `EIWA_OPT_PIPELINE` overrides, `EIWA_DUMP_IR`/`EIWA_DUMP_IR_PRE` dump `.ll`.


## IR engineering

- Set target triple and data layout correctly.
- Use the narrowest valid linkage/visibility.
- Preserve accurate function, parameter, and return attributes only when semantically guaranteed.
- Prefer canonical SSA-friendly representations.
- Place promotable allocas in the entry block.
- Avoid pathological control-flow graphs and excessive predecessor fan-in.
- Use lifetime/invariant metadata and intrinsics only when their contracts are true.
- Model aliasing, mutability, capture, and escape behavior conservatively.
- Never add `noalias`, `nonnull`, `noundef`, `readonly`, `writeonly`, `dereferenceable`, `inbounds`, or fast-math flags unless Eiwa semantics prove them.

## Pipeline strategy

Do not assume `-O2` or `-O3` is optimal for Eiwa. Start with LLVM's standard pipeline as a baseline, then compare custom pipelines using real Eiwa programs. Measure compile time and output quality separately.

Use optimization remarks and pass timing to identify:
- missed inlining;
- failed scalar replacement;
- missed loop transforms;
- alias-analysis limitations;
- redundant checks;
- vectorization failures;
- expensive passes with low value.

Run optimized IR through diagnostic experiments (including a second standard optimization pass) to identify pipeline gaps, not as an automatic production recipe.

## Frontend-to-LLVM comparison

For a semantic operation, create a minimal equivalent C/C++ reference when useful, compile it with a Clang build compatible with the LLVM version, and compare:
- LLVM IR shape;
- attributes and metadata;
- optimization remarks;
- assembly;
- runtime behavior.

Clang is a reference point, not a requirement that Eiwa mimic C semantics.

## Compile-time awareness

Every pass has a cost. Evaluate:
- wall-clock pass time;
- memory consumption;
- incremental reuse opportunities;
- whether optimization is needed in dev builds;
- whether a cheaper lowering or canonicalization enables later passes to do less work.

## Correctness and target rules

- Respect LLVM version/API compatibility.
- Test each supported target and ABI.
- Validate integer overflow, pointer provenance, alignment, atomics, exceptions/panics, and calling conventions.
- Use verifier checks in development and tests.
- Never trade undefined behavior for benchmark gains.

## Required report

For backend changes report: input program, LLVM version, target, IR before/after, relevant optimization remarks, assembly changes, compile-time delta, runtime delta, binary-size delta, and correctness tests.
