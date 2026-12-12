# Eiwa Compiler Architecture

Eiwa is a statically typed, pragmatic programming language that uses Kotlin-inspired syntax. It is written in Zig and compiles directly to **LLVM IR**, combining high-level developer ergonomics with low-level portability and speed.

## High-Level Pipeline

The Eiwa compiler backend (`eiwac`) follows a classic multi-pass architecture:
1. **Frontend**: Source Code (`.ei`) -> Tokens -> Abstract Syntax Tree (AST).
2. **Core (Semantic Engine)**: AST -> Scope Resolution -> Type Checking -> Resolved AST.
3. **Backend**: Resolved AST -> LLVM IR -> Native Binary (optimized by LLVM).

---

## 1. Frontend (`src/frontend/`)

### Lexer (`lexer.zig`)
Converts raw source code strings into a stream of tokens. It handles keyword recognition, operators, literals (Strings, Ints, Bools, Null), and tracks exact line/column positions for rich error reporting.

### Parser (`parser/core.zig`)
A Recursive Descent Parser that consumes tokens and builds an Abstract Syntax Tree (AST), split across `core.zig` (driver + program/module), `declaration.zig` (types, contracts, skills, objects, `init`, `test` blocks), `statement.zig` and `expression.zig` (precedence climbing).
- Implements statement parsing (variables, conditionals, loops).
- Implements expression parsing based on precedence (assignments, equality, math, method calls, property access).
- Generates data structures defined in `ast.zig`.

---

## 2. Core (`src/core/`)

### AST (`ast.zig`)
Defines the `ASTNode` structures and `TokenType` enums. Every node contains positional metadata (`line`, `column`) and an optional `resolved_type` which is populated during the Semantic pass.

Eiwa's type system is **composition-based** (ADR 25) — there is no implementation inheritance. The declaration nodes are:
- **`type_decl`** — owns state and identity; implements contracts (`:`) and composes skills (`+`).
- **`contract_decl`** — pure behavioral API (method signatures only, no state, no bodies).
- **`skill_decl`** — reusable, stateless implementation; may *require* contracts without implementing them.
- **`object_decl`** — singleton / static namespace (optionally bound to a `type` as a companion).

### Semantic Engine & TypeChecker (`type_checker/`)
The most critical part of the compiler. It ensures mathematical and logical correctness before any code generation occurs. Runs in ordered passes (ADR 23): Parsing → Type Declaration → Signature Declaration → Import Resolution → Body Validation.
- **Scope Management**: Tracks variable declarations block-by-block.
- **Type Inference**: Infers types for literals and expressions.
- **Composition Rules**: A `type` may compose a skill only if it implements every contract the skill requires; duplicate skill members must be resolved explicitly with `implement`; contract members must be provided with the `implement` keyword.
- **Skill Cloning**: Skill methods are cloned into each consuming type and type-checked in that context (same strategy as generic monomorphization).
- **Module Visibility**: Non-destructured imports only re-export symbols declared in the module itself (`local_symbols`) — transitively imported symbols never leak (ADR 26).
- **Enforcement**: Blocks compilation with rich terminal errors if incompatible types are assigned, or if `null` is accessed unsafely.
- **AST Desugaring**: Transforms high-level constructs into low-level method calls (e.g., converting `a + b` to `a.plus(b)` dynamically).
- **Compatibility Layer (`compat.zig`)**: Adapts Zig 0.16.0 unmanaged `std.ArrayList(T)` to provide managed-like ergonomics with direct `.items` slice access and formatted text writers (`.print(...)`, `.writeAll(...)`), isolating toolchain breaking changes from compiler passes.

### Coroutines Stackless (`coroutines.zig`, `coroutines_transform.zig`)
Eiwa's concurrency model is **cooperative stackless coroutines** (Kotlin-style `task {}`/`await()`), with no C coroutine runtime (neco removed, 2026-08). The compiler rewrites suspending task bodies into **state machines** (heap `Continuation` objects) driven by an Eiwa-pure `Scheduler`:
- **Detection** (`coroutines.zig`): post-typecheck pass seeds `@Suspend` stdlib methods and computes the transitive closure of suspend functions (`fun_decl.is_suspend`).
- **Transform** (`coroutines_transform.zig`): rewrites `task { }`/`.await()`/`sleep`/`yield` into generated `__TaskBlockN` continuation types (`resume()` as a `switch(label)` state machine), promoting captured/live locals to continuation body fields. Awaits inside state-machine bodies register the caller as a **waiter** (`StackTask.awaitCoop`, FIFO chain) and suspend; the awaited task's done state reschedules the waiters.
- **Runtime** (`src/std/coroutines.ei`): `Scheduler` (intrusive FIFO + timer heap + virtual clock), `StackTask<T>`, `Continuation` contract. Suspension points (`sleep`/`sleepMs`/`yield`) reach OS primitives via FFI (`nanosleep`/`sched_yield`/`poll`).
- GC-safe by construction: suspended state lives in heap objects, so the conservative OS-stack scan covers everything — no stack switching, no shadow stack.

---

## 3. Backend (Native LLVM)

Eiwa compiles directly to **LLVM IR** via the LLVM C API, delivering instant feedback loops during development and extreme performance in production.

### 3.1. LLVM IR Emitter (`src/backend/llvm_emitter/`)
The primary backend (and the only one since ADR 48), wired to the LLVM C API from Zig (LLVM 21).
- **Scripts (`eiwac run file.ei`) / `eiwac test`**: the resolved AST is lowered to LLVM IR in memory and executed through a JIT engine (OrcJIT) — no intermediate files on disk.
- **Projects (`eiwa run` → `eiwac run --aot`)**: build-if-stale into the binary cache, then `exec` the cached native binary.
- **`build`**: the IR is emitted to an object file and linked into a native binary (`cc`, or `zig cc` when cross-compiling, ADR 57). Dev builds run only `mem2reg`; `--release` runs the full `default<O3>` pipeline (ADR 46).
- Native FFI to system libraries (Boehm GC, libcurl, libpq, POSIX) via LLVM extern declarations.

**Runtime representation of the composition model:** concrete `type` instances carry no hidden vptr. A value typed as a `contract` is a **fat pointer** `{ data, vtable }` (ADR 47): every `(type, contract)` pair gets its own constant vtable global, so multi-contract dispatch is O(1) and LLVM can devirtualize when the vtable is statically known. Calls on concrete receivers are direct static calls — dynamic dispatch is only paid where contracts are actually used. Closed unions (`union`, ADR 72) use a per-member **descriptor global** as identity (`{ data, &Type_descriptor }`, ADR 73) for `is`/`when` dispatch and serde tags; `catch` matches against the `Throwable` contract through the same fat-pointer machinery.

### 3.2. Incremental Pipeline & Cache (ADR 58, ADR 78)
The resolved AST is not always lowered as a single module. `main.zig` picks one of three paths:

1. **Binary cache hit** (`~/.eiwa/cache/bin/<sha256>`): the key hashes the whole import closure's sources, the `eiwac` executable itself (which embeds the stdlib), target, codegen flags and the monomorphization pool signature. A hit copies the cached binary and skips the backend entirely (~0.01–0.03s).
2. **Split emission (default for host builds)**: two units — **deps** (std + `--module-path` dependencies, cached as `~/.eiwa/cache/objects/<hash>.o`) and **entry** (project code, re-emitted every build) — linked together by one `cc` call. Symbol ownership between units follows a fixed protocol: shared mutable runtime state, GC ctor and `main` belong to the entry unit; helpers/lambdas are `internal`; types, functions and vtables are defined by the owning unit and `extern` elsewhere; every unit pre-declares the complete vtable set (for `is` checks).
3. **Single module** (`--no-cache`, or non-GC/cross targets): the legacy whole-program path.

`eiwac check` runs only the frontend and type checker (no LLVM), for editors/CI.

**Planned (ADR 78):** generalize the two units to **one unit per source module**, emitted in parallel and cached per module (invalidated by a digest of the declaration surface with bodies blanked), which makes the edit loop flat instead of linear in project size. The emitter's thread-safety prerequisites (`threadlocal` globals, per-unit arena, `std.once` LLVM init) land first and also unlock deps‖entry parallelism.

### Build System (`main.zig`)
Orchestrates the flow: `check` (frontend + typecheck only), `run` (JIT for scripts, AOT cache for projects), `test` (native test runner; parallel child processes), `build` (object + link). It also owns the cache keys, the split-unit orchestration and `--target` cross-compilation.
