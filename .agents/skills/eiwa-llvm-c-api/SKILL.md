---
name: eiwa-llvm-c-api
description: LLVM C API boundary of Eiwa (LLVM 21, C-API only, opaque pointers): verified API surface, lifetime/ownership, target emission, determinism, and the Zig→Eiwa FFI port path. Load together with eiwa-self-hosting or eiwa-llvm-backend.
---

# Eiwa × LLVM C API (the self-hosting boundary)

Companion to `eiwa-llvm-backend` (what IR to emit, pipeline strategy) and `eiwa-self-hosting` (stage plan). This skill is the **mechanics**: which C functions exist in the pipeline today, their traps, and how an Eiwa-written emitter calls the same functions through `lib`/`@Header`/`@Alias`.

Normative context: ADR 46 (in-memory C-API emitter, JIT) and ADR 48 (LLVM is the only backend; no `llc`, no `clang` in the pipeline). Clang/`opt` are **diagnostic reference tools only**.

## Ground rules

1. **C API only.** `src/backend/llvm_emitter/c_bindings.zig` imports `llvm-c/{Core,Target,TargetMachine,ExecutionEngine,Analysis,BitWriter,Transforms/PassBuilder}.h`. There is no stable C API to register a custom pass, so "write a C++ plugin pass" is out of scope — tune the pipeline string instead (ADR 46).
2. **LLVM 21.** `build.zig` probes `LLVM_PATH`/`LLVM_HOME`, then `/opt/homebrew/opt/llvm@21`, `/usr/lib/llvm-21`. The C API is not version-stable; check the pinned headers, not tutorials.
3. **Opaque pointers only.** Typed pointers (`i32*`) were removed in LLVM 17. Any snippet with typed pointers is wrong here.
4. **Never print/inspect IR by shelling out** in the compile path. Dump with `EIWA_DUMP_IR`/`EIWA_DUMP_IR_PRE` (writes `<path>.<unit>.ll`), `LLVMDumpModule`, `LLVMPrintModuleToFile`.

## Verified API surface (≈230 `LLVM*` identifiers in use)

Grouped by job — this is the port inventory, not a wish list. Grep `src/backend/llvm_emitter/` before adding anything.

| Job | Functions in use |
|---|---|
| Context / module / builder | `LLVMContextCreate`, `LLVMModuleCreateWithNameInContext`, `LLVMCreateBuilderInContext`, `LLVMPositionBuilderAtEnd`, `LLVMGetInsertBlock`, `LLVMDispose*` |
| Types | `LLVMPointerTypeInContext(ctx, 0)`, `LLVMIntNTypeInContext`, `LLVMDoubleTypeInContext`, `LLVMVoidTypeInContext`, `LLVMFunctionType`, `LLVMStructTypeInContext`, `LLVMStructCreateNamed`/`LLVMStructSetBody`, `LLVMArrayType2`, `LLVMGetTypeKind`, `LLVMSizeOf`, `LLVMABISizeOfType` |
| Values / memory | `LLVMBuildAlloca`, `LLVMBuildLoad2`, `LLVMBuildStore`, `LLVMBuildGEP2`, `LLVMBuildStructGEP2`, `LLVMGetAllocatedType`, `LLVMBuildBitCast`/`PointerCast`, `LLVMBuildPtrToInt`/`IntToPtr`, `LLVMBuildExtract*`/`InsertValue`, `LLVMConstInt`/`ConstNull`/`ConstStructInContext`/`ConstStringInContext`/`ConstArray` |
| Control flow | `LLVMAppendBasicBlockInContext`, `LLVMBuildBr`/`CondBr`/`Switch`+`LLVMAddCase`, `LLVMBuildPhi`+`LLVMAddIncoming`, `LLVMBuildSelect`, `LLVMBuildRet`/`RetVoid`/`Unreachable`, `LLVMGetBasicBlockTerminator` |
| Functions / globals | `LLVMAddFunction`, `LLVMGetParam`, `LLVMSetLinkage` (+`Internal`/`LinkOnceODR`/`Common`/`Appending`), `LLVMAddGlobal`, `LLVMGetNamedFunction`/`Global`, `LLVMGlobalGetValueType`, `LLVMSetInitializer`, `LLVMSetGlobalConstant`, `LLVMSetAlignment`, `LLVMSetValueName2` |
| Attributes | `LLVMCreateEnumAttribute` (via `LLVMGetEnumAttributeKindForName`), `LLVMCreateStringAttribute` (`frame-pointer=all`), `LLVMAddAttributeAtIndex` with `LLVMAttributeFunctionIndex` |
| Atomics | `LLVMBuildAtomicRMW`, `LLVMBuildAtomicCmpXchg`, `LLVMAtomicOrderingSequentiallyConsistent`, `LLVMAtomicRMWBinOp{Add,Xchg}` |
| Verify | `LLVMVerifyModule`/`LLVMVerifyFunction` with `LLVMReturnStatusAction`, then `LLVMDisposeMessage` |
| Passes | `LLVMCreatePassBuilderOptions`, `LLVMRunPasses(mod, pipeline, tm, opts)`, `LLVMDisposePassBuilderOptions` |
| Target / emit | `LLVMGetDefaultTargetTriple`, `LLVMGetTargetFromTriple`, `LLVMInitialize*`, `LLVMGetHostCPUName`/`Features`, `LLVMCreateTargetMachine`, `LLVMCreateTargetDataLayout`, `LLVMCopyStringRepOfTargetData`, `LLVMSetTarget`/`SetDataLayout`, `LLVMTargetMachineEmitToFile(..., LLVMObjectFile, ...)` |
| JIT | `LLVMCreateExecutionEngineForModule`, `LLVMAddGlobalMapping`, `LLVMGetFunctionAddress`/`GetGlobalValueAddress`, `LLVMGetPointerToGlobal`, `LLVMDisposeExecutionEngine` |

**Not present today** (do not pretend otherwise): debug info (`DIBuilder`-equivalent C API), TBAA/alias metadata, diagnostic handlers, custom passes, `LLVMLinkModules2` (units are linked by the system linker, `linkObjects`). Adding these is a decision, not a detail.

## Opaque-pointer cookbook

Every memory operation needs an explicit type. Wrong type = verifier error or silent misread.

```zig
const p = llvm.LLVMPointerTypeInContext(ctx, 0);        // the only pointer constructor used
const v = llvm.LLVMBuildLoad2(b, pointee_ty, ptr, "x");  // pointee_ty, not ptr type
const e = llvm.LLVMBuildGEP2(b, pointee_ty, ptr, &idx, 1, "e");
const s = llvm.LLVMBuildStructGEP2(b, struct_ty, ptr, field_idx, "f");
const r = llvm.LLVMBuildCall2(b, fn_ty, fn, &args, n, ""); // fn_ty, not callee type inference
```

- Changing the explicit pointee type is **free at the IR level** (all pointers are `ptr`); it changes semantics of the load. Get it from `LLVMGetAllocatedType`/`LLVMGlobalGetValueType`, not from guesses.
- `LLVMPointerType(elem, 0)` (legacy) is not used; keep it that way.
- `LLVMStructCreateNamed` + `LLVMStructSetBody` is required for recursive types (`EiwaExceptionFrame`); never `StructTypeInContext` for self-referential shapes.
- Integer constants must match the declared width: a `i32` argument built with `LLVMConstInt(i64ty, ...)` verifies but miscompiles downstream after truncation. `Bool` is `i1`; C `int` is `i32` with sign extension on the way back (`@Int32` in Eiwa FFI, per position — function = return, parameter = that parameter; ADR 80).

## Lifetime and ownership (the part Boehm GC does not cover)

LLVM allocates handles and strings with `malloc`/`new`; the Boehm heap does not own them and `GC_free` is not a substitute.

| Object | Owner | Release |
|---|---|---|
| `LLVMContextRef` | creator | `LLVMContextDispose` (last) |
| `LLVMModuleRef` | creator, **or** the execution engine after `LLVMCreateExecutionEngineForModule` (the emitter nulls `self.module` right after handing it over) | `LLVMDisposeModule` only if no EE took it; never both |
| `LLVMTargetMachineRef`, `LLVMTargetDataRef` | creator | `LLVMDisposeTargetMachine`, `LLVMDisposeTargetData` |
| Every `char*` from `LLVMGetDefaultTargetTriple`, `LLVMCopyStringRepOfTargetData`, `LLVMGetHostCPUName`/`Features`, `LLVMGetErrorMessage`, or a verify failure | LLVM | `LLVMDisposeMessage` — **on the failure path too** |
| `LLVMTypeRef`, `LLVMValueRef`, `LLVMBasicBlockRef` | context/module | never freed individually (except `LLVMDeleteFunction/Global/BasicBlock`) |
| Strings passed in (`LLVMCreateStringAttribute`, `LLVMSetValueName2`, pass pipeline) | caller | caller |

Eiwa-side allocation is the mirror image: code under compilation must use `getHeapAllocFn`/`getHeapReallocFn` (GC-first, zeroed) per AGENTS.md; the emitter's own temporaries may use the arena/allocator, but a `LLVM*Ref` must never be `GC_free`d and an Eiwa GC object must never be `LLVMDispose`d.

## Error and verify protocol

- C API returns `int`: `0` = ok. On failure the out `char*` is set — print **and dispose**.
- Verification is mandatory before `optimizeModule` and before JIT (`ADR 49`: verifier failure = ICE with a minimal reproducer hint, never a silently wrong binary).
- Trap: `LLVMRunPasses` failures are currently a printed **warning** (`optimizeModule`), so a bad pipeline can yield unoptimized or broken output. Treat new pipeline work as suspect until that path is made fatal; do not rely on the warning being visible.
- `strlen`-free discipline: all these strings are NUL-terminated; the emitter's Zig slices are not, hence `dupeZ` at every boundary.

## Pipeline and emission sequence (the order matters)

```
target triple → LLVMGetTargetFromTriple → LLVMCreateTargetMachine(cpu, features, opt level, reloc, code model)
→ LLVMCreateTargetDataLayout → LLVMSetTarget + LLVMSetDataLayout (must precede passes)
→ LLVMVerifyModule → dump PRE → optimizeModule → dump → LLVMTargetMachineEmitToFile(.o)
→ linkObjects (system cc, `-fwrapv`; `zig cc` fallback for cross targets)
```

- Dev passes: `mem2reg` at `LLVMCodeGenLevelNone`; release: `default<O3>` at `LLVMCodeGenLevelAggressive`; `EIWA_OPT_PIPELINE` overrides release only (e.g. `default<O2>` to bisect a miscompile). Keep the pass string literal and stable — it is part of reproducible output.
- Host CPU trimming is `EIWA_BASELINE_CPU=1` (no `LLVMGetHostCPUName`/`Features`); cross builds rely on the target triple plus `-target` from the link driver.
- JIT path (`executeJIT`): GC init, verify, load `@Source` C into the process (`LLVMLoadLibraryPermanently`), then `LLVMCreateExecutionEngineForModule` — **ownership of the module transfers**, which is why the emitter nulls `self.module` immediately after. `LLVMDisposeExecutionEngine` is currently commented out (process exit reclaims it); do not add a dispose of the module *and* the engine.
- Relocation: PIC everywhere except Windows (`LLVMRelocDefault`); code model default.

## Determinism (Stage 1 vs Stage 2)

Bootstrap equivalence dies on any of these. Audit before comparing artifacts:

- instruction/value names: pass `""` in release (the perf plan already tracks `LLVMBuild*(..., "name")`; `EIWA_DUMP_IR` may keep names — then the dump is debug-only, not a comparison artifact);
- emission order must follow source/module order, never hash-map iteration;
- symbol mangling stable and collision-free (`system_Int`-style prefixes), no addresses/UUIDs/timestamps in names or globals;
- same triple, data layout, CPU/features, reloc mode, code model, and pass string on both sides;
- LLVM patch versions can change codegen — pin the exact LLVM build and record it with the artifact.

Compare: object bytes when possible; otherwise normalized `.ll` (names stripped) plus runtime test suite results. Any intentional nondeterminism gets one written explanation in `docs/architecture.md`, not a silent skip.

## Zig → Eiwa FFI port notes

The self-hosted emitter reaches the same functions via `lib` blocks (see `docs/language_tour.md` §16): `Pointer` for every `LLVM*Ref`, `Int` for `LLVMBool`/enums with `@Int32` per position where C says `int` (function = return, parameter = that parameter; ADR 80), `Void` for `void`, `Pointer + Int` for `(char*, len)` arguments.

Supported today and needed here:
- out-parameters (`LLVMVerifyModule(&err)`, `GetTargetFromTriple(&target, &err)`) via `Memory.alloc<T>` slots;
- `LLVMTypeRef *` arrays (`LLVMFunctionType`, `LLVMStructSetBody`, `LLVMAddIncoming`): allocate `n * 8` bytes with the heap allocator and `storeInt64`/`loadInt64`, or add a small C wrapper header — the vendored-wrapper pattern already exists in `src/runtime/third_party/`;
- C callbacks (`funPointer`) only if diagnostic handlers are added later.

Port order that keeps the tree working (vertical slices, see `eiwa-self-hosting`):
1. context + module + builder + int/ptr/function types; emit one `ret i32 0` function;
2. globals, string constants, calls, allocas/loads/stores (opaque-pointer discipline);
3. control flow (blocks, br/condbr/switch, phi);
4. structs/unions/vtables (ADR 47/73) — hardest, needs named recursive structs;
5. attributes, atomics, exceptions (setjmp/longjmp helpers);
6. target machine + emit object + link driver;
7. pass pipeline + dumps;
8. JIT.

Gate each slice on: identical `.ll` (normalized) vs Stage 0 for a fixture set, verifier clean, and the same native test suite result. Do not port the emitter and the pass pipeline in the same slice.

## Diagnostic recipes

```bash
EIWA_DUMP_IR=/tmp/ir.ei ./bin/eiwac build prog.ei   # optimized IR
EIWA_DUMP_IR_PRE=/tmp/pre.ei ./bin/eiwac build prog.ei
EIWA_LLVM_VERBOSE=1 ./bin/eiwac run prog.ei         # emitter diagnostics
opt -passes=verify /tmp/ir.ei.prog.ei.ll            # offline only
clang -S -emit-llvm -O3 ref.c -o ref.ll             # reference IR shape
```

Use Clang as a *reference*, never as a build dependency (ADR 48).

## Never do

- Add typed-pointer IR or copy tutorial snippets from pre-17 LLVM.
- Propose a C++ pass plugin / `-load-pass-plugin` for Eiwa's pipeline.
- Shell out to `llc`/`clang` inside the compile path.
- Free LLVM handles with anything other than the matching `LLVMDispose*`.
- Add `noalias`/`nonnull`/`noundef`/fast-math without a semantic proof (defer to `eiwa-llvm-backend`).
- Compare bootstrap artifacts without pinning LLVM, triple, CPU and pass string.

## Report for a boundary change

State: function(s) touched, IR before/after (`.ll`), verifier result, LLVM version, triple/CPU/reloc, compile-time delta, object/runtime delta, and which port slice it changes.

## References (only these are worth the tokens)

- LLVM C API: `https://llvm.org/doxygen/group__LLVMC.html`
- LangRef (opaque pointers, attributes): `https://llvm.org/docs/LangRef.html`
- Kaleidoscope (IR-building intuition, pre-opaque-pointer code — translate): `https://llvm.org/docs/tutorial/MyFirstLanguageFrontend/index.html`
- `banach-space/llvm-tutor` (pass behavior, not pass authoring for Eiwa)
