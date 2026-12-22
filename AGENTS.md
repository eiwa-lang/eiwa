# AI Agent Guide - Eiwa Compiler Project

Welcome, AI Agent! This guide outlines the project context, technical stack, architecture, and coding guidelines for the Eiwa Compiler. Read this file before making any changes.

## 🌌 Project Overview
Eiwa is a pragmatic, statically typed, natively compiled systems language with a Kotlin-inspired syntax. 
* **The Compiler** is built from scratch in **Zig (0.16.0)**.
* **Concurrency:** cooperative **stackless coroutines** (Kotlin-style `task {}`/`await()`). The compiler transforms suspending task bodies into **state machines** (heap `Continuation` objects) and an Eiwa-pure `Scheduler` (FIFO queue + timer heap) drives them across multi-core `Dispatchers` — no stack switching, no C coroutine runtime.
* **Memory Management:** Driven by a conservative Garbage Collector (**Boehm GC**).

---

## 📐 Core Language Principles

1. **Unified Class-Only Type System (No Raw Primitive Types in User-Space):**
   - Eiwa has **NO raw primitive types** visible to the user (like Kotlin).
   - Everything visible to the user is a **`type`** (`Int`, `Double`, `Bool`, `String`, `Pointer`, etc.) defined and declared in `src/std/core.ei` (annotated with `@Primitive(...)` for internal LLVM backend layout representation).
   - User code interacts strictly with `type`, `contract`, `skill`, and `object`.

2. **Explicit Stdlib Declarations (No Magic Methods or Floating APIs):**
   - Every method, operator, type, or property accessible to the end user **MUST be explicitly declared** in `src/std/` (e.g. `src/std/core.ei`).
   - Compiler backend passes (LLVM Emitter) **MUST NOT introduce magic methods** or hidden user-accessible APIs out of thin air without a matching declaration in the standard library.
   - If a standard feature or builtin method is backed by internal compiler intrinsics or backend instructions, it must still have its formal signature declared in `src/std/core.ei` (annotated with `@Primitive` or `@Alias` where appropriate) for documentation, IDE resolution, and architectural consistency.

---

## 🛠️ CLI & Build Commands Quick Reference
Always use these commands to build, run, and test the project:

```bash
# 1. Build the Eiwa compiler (defaults to ReleaseSafe since perf/emitter-hotpaths;
#    pass -Doptimize=Debug for compiler development)
zig build

# 2. Run the compiler's unit tests (written in Zig)
zig build test

# 3. Run an Eiwa program using the freshly built compiler
./bin/eiwac run samples/path_to_file.ei

# 4. Compile an Eiwa program to a static native binary
./bin/eiwac build samples/path_to_file.ei

# 5. Run the native Eiwa test suite (`samples/tests/*_test.ei`, executes `test "name" {}` blocks)
./bin/eiwac test
```

> **`eiwac` × `eiwa`:** `eiwac` (Zig, `src/main.zig`) is the **compiler backend** — it compiles individual `.ei` files/scripts and runs the native test suite. `eiwa` (Eiwa, `cli/src/main.ei`) is the **developer CLI** for projects — it manages `eiwa.yaml`, git dependencies, and delegates `run`/`build`/`test` to `eiwac`. When working on the compiler itself, use `eiwac`; when working on the developer CLI, use `eiwa` (built via `./bin/eiwac build -o bin/eiwa cli/src/main.ei`).

---

## 🏛️ Codebase Map & Entry Points
* [src/main.zig](src/main.zig): CLI entry point. Parses commands (`run`, `build`, `test`) and drives the pipeline.
* [src/frontend/lexer.zig](src/frontend/lexer.zig): Tokenizer. Converts source into token streams.
* [src/frontend/parser/](src/frontend/parser/): Recursive Descent Parser (`core.zig`, `declaration.zig`, `expression.zig`, `statement.zig`). Generates the AST.
* [src/core/ast.zig](src/core/ast.zig): Defines AST data structures (`ASTNode`, `TokenType`). Tracks positions (`line`, `column`).
* [src/core/type_system.zig](src/core/type_system.zig): Type declarations, symbols, scope resolution, and operator desugaring (`+` to `.plus()`).
* [src/core/type_checker/](src/core/type_checker/): Inference and validation (`infer_*.zig`), cloning, and monomorphization.
* [src/core/coroutines_transform.zig](src/core/coroutines_transform.zig): Stackless coroutine entry/orchestration — rewrites `task {}`/`.await()`/sleep/yield into generated `Continuation` state machines + `Scheduler` calls.
* [src/core/coroutine_engine.zig](src/core/coroutine_engine.zig): State-machine lowering and suspend detection (`containsTrueSuspend`/`containsSuspendMarker`).
* [coroutine_captures.zig](src/core/coroutine_captures.zig), [coroutine_ctx.zig](src/core/coroutine_ctx.zig), [coroutine_syntax.zig](src/core/coroutine_syntax.zig): Capture analysis, transform context, and suspend/name helpers for the coroutine pass.
* [src/core/diagnostics.zig](src/core/diagnostics.zig): Centralized diagnostics and ICE rendering (ADR 49).
* [src/backend/llvm_emitter/](src/backend/llvm_emitter/): The LLVM IR backend (core.zig, expression.zig, statement.zig, types.zig, c_bindings.zig) — the **only** backend, LLVM 21 through the C API.
* [src/runtime/third_party/](src/runtime/third_party/): Vendored C libraries and Eiwa C wrappers. Each library's `lib` block points `@Header` directly at its own wrapper.
* [src/std/](src/std/): The Eiwa Standard Library package (written in Eiwa). Includes `std/core.ei`, `std/diagnostics.ei` (diagnostics/ICE), `std/coroutines.ei` (Scheduler + StackTask), `std/time.ei`.
* [samples/](samples/): Example scripts and syntax tests.
* [samples/tests/](samples/tests/): Automated toolchain test cases (`*_test.ei`, run by `./bin/eiwac test`).
* [cli/src/](cli/src/) and [lsp/src/](lsp/src/): The developer CLI and the language server — both written in Eiwa.
* [selfhost/](selfhost/): Stage 1 self-hosted compiler package (Eiwa) — layered as `src/support/` (`ascii.ei`, `type_names.ei`, `wyhash.ei`), `src/frontend/` (`token.ei`, `lexer.ei`, `ast.ei`, `parser.ei` + `parser/{core,expression,statement,declaration}.ei`), `src/sema/` (`types.ei`, `context.ei`, `flow.ei`, `when_rules.ei`, `infer.ei`, `calls.ei`, `checker.ei` entry), `src/ir/` (`module.ei`, `lower.ei` + `lower/{context,expression,body}.ei`), `src/backend/` (`llvm_native.ei`, `llvm.ei` + `llvm/{support,attrs,output,target}.ei`, `llvm_codegen.ei` + `llvm_codegen/{binary,calls,context,declarations,emitter}.ei`, `link.ei`) and `src/driver/` (`driver.ei` + thin `src/main.ei`); tests mirror layers in `test/frontend/`, `test/sema/`, `test/ir/`, `test/backend/` and `test/driver/`.

### Self-Hosted Package Layout & Rules (`selfhost/`)

`selfhost/` is a self-contained Eiwa package (`eiwa.yaml`, `src/`, `test/`) that will grow into the full compiler. Organize by **compiler phase and dependency direction**, borrowing from Go's compiler (`cmd/compile/internal/{syntax,types,ir,ssa,...}`, `go/token`, `base`) and Rust's compiler query-independent crates (`rustc_span`, `rustc_lexer`, `rustc_ast`, `rustc_parse`, `rustc_typeck`, `rustc_codegen_llvm`, `rustc_driver`): one module owns one concept, exposes a narrow API, and only imports layers below it.

Target tree — create a folder/file only when its first real module lands (no empty placeholders):

- `src/support/`: dependency-free primitives shared across phases (`ascii.ei`, `type_names.ei`, `wyhash.ei`; later `span.ei`, `source.ei`). Never a utilities dump; it imports nothing from other compiler layers.
- `src/frontend/`: syntax phase — `token.ei` (`TokenKind`/`Token`), `lexer.ei` (`Lexer`/`lex`), `ast.ei` (AST value types + constructors only), `parser.ei` (tokens -> AST). No I/O, CLI flags, diagnostic formatting, or LLVM/backend types.
- `src/sema/`: symbols, scopes, types, contracts and typechecking; consumes frontend AST/values and `support`; never imports backend/LLVM. Current starter split acyclically: `types.ei` (`ValueType`/`Variable`/`Scope`/`FunctionSig`/`ContractSig`/`TypeSig`), `context.ei` (`Checker` state/symbol ops incl. enum/contract/type tables, union conformance and contract conformance), `flow.ei` (guaranteed-return), `when_rules.ei` (when arm validation/type merge), `infer.ei` (expression/statement inference incl. `when`/enum variants, `is`/`as` union patterns), `calls.ei` (call/constructor/method/virtual dispatch inference with `infer` callback), `checker.ei` (entry `check` + function/program checks; rejects arrays/maps/for/try/index/imports).
- `src/ir/`: lowered IR + AST -> IR lowering; must not expose LLVM types; backend consumes IR, not frontend AST. Current starter: `module.ei` (typed Int/enum/named/contract/union IR values + structs/contracts/vtables/descriptors + statements + call/enum/field/when/virtual-call/coercion/is/as nodes) and `lower.ei` + `lower/{context,expression,body}.ei` (AST -> IR for Int/enum/type/contract expressions, locals, `if`/`while`/`when`/`return`, enum variants, `type` constructors/methods/fields, contract implementations/coercion/virtual calls, union descriptors/coercion/`is`/`as` and same-module calls).
- `src/backend/`: codegen and linking — `llvm_native.ei` is the **only** raw FFI (`@Header`/`lib` + `@Alias` bindings); `llvm.ei` wraps it with safe APIs (explicit create/dispose lifetime, no leaking handles); `link.ei` is the allowed process-spawning module. LLVM wrappers are split under `src/backend/llvm/` (`support.ei`, `attrs.ei`, `output.ei`, `target.ei`; `llvm.ei` is the facade) rather than growing a monolith.
- `src/driver/` + thin `src/main.ei`: CLI flags, file loading, phase ordering, cache/target options; only the driver wires phases together. `main.ei` stays argument parsing + delegating to the driver. Current starter: `driver.ei` (`compileSource` with sema check, `compileFile`/`emitToFile` with same-path guard, `resolveCliArgs`).

Dependency and boundary rules:

- Dependencies point only toward lower layers: `support` <- `frontend` <- `sema` <- `ir` <- `backend`; `driver`/`main` may import any phase. Never import upward or backward, and do not introduce cycles between layers. `backend` must not reach into `frontend`/`sema` (only the `ir` contract once it exists).
- `frontend/token.ei` is the shared syntax vocabulary. `ast.ei` imports `token` and never `lexer`; `parser.ei` imports token/ast/lexer only; `lexer.ei` imports support/std only. Keep parser/scanner state out of AST nodes; if `TokenKind` starts leaking lexer details into AST as expressions grow, add AST-specific operator enums.
- Separate data model from behavior: `token.ei`/`ast.ei` define values and constructors; `lexer.ei`/`parser.ei` implement algorithms. Pass source text, options, and context explicitly instead of hidden mutable globals. Pure phase modules must not spawn processes, read files, or write stdout/stderr: frontend/sema/ir operate on values; `link.ei`/driver own OS/process boundaries; `llvm_native.ei` owns raw C/LLVM boundaries.
- One module per concept, `snake_case` matching its primary export (`ascii.ei` -> `Ascii`, `token.ei` -> `Token`/`TokenKind`, `llvm.ei` -> `Llvm`). Never add catch-all `utils.ei`/`helpers.ei`/`misc.ei`; a shared value type gets its own named module in `support/` (e.g. `span.ei`). Use package-root imports inside `selfhost/src` (`".support.ascii"`, `".frontend.token"`, `".backend.llvm"`).
- Cohesion before fragmentation: keep small related types together in one module. Split a module when it exceeds roughly 400-500 lines or mixes distinct node/grammar categories; planned splits follow acyclic order, e.g. `frontend/parser/{core,declaration,statement,expression}.ei` and `frontend/ast/{expr,decl,stmt}.ei`. Never pre-create empty files.
- Tests mirror layers: `selfhost/test/<layer>/<module>_test.ei` (currently `frontend/`, `sema/`, `ir/`, `backend/`, `driver/`), importing `.src.<layer>.<module>`. Unit-test each module there; C fixtures stay beside the declaring test (`@Source("./call_ptr.c")` -> `test/backend/call_ptr.c`). Run package tests inside `cd selfhost && ../bin/eiwac test`; repo-root `./bin/eiwac test` also runs them via package-aware root-relative resolution (nearest ancestor `eiwa.yaml`, with `src/` fallback; ADR 85).
- Add `std.*` imports only where the module needs them; keep dependencies one-way and minimal. Follow the Eiwa MCP rules when writing selfhost code: `get_syntax_rules` for strict syntax and `get_doc_topic("idioms")` for non-normative style suggestions (string templates, implicit `this.`, no magic numbers).

---

## 📚 Documentation Index
> Consult these files **on-demand**, not necessarily at the start of every session. Language syntax rules live in the Eiwa MCP (`get_syntax_rules`, `get_doc_topic`, `get_tour_section`) and style suggestions in `get_doc_topic("idioms")`; read them before writing Eiwa code.

* [docs/architecture.md](docs/architecture.md): Compiler module layout and architectural decisions. Read when understanding the compilation pipeline or reorganizing modules.
* [docs/decisions.md](docs/decisions.md): ADRs (Architecture Decision Records). **Read before introducing new patterns or changing existing decisions** to avoid rework.
* [docs/language_tour.md](docs/language_tour.md): Full Eiwa syntax reference. Use when writing samples, tests, or `.ei` code examples.
* [docs/roadmap.md](docs/roadmap.md): Phase history, completed tasks, and pending features. Read to identify the current project state.
* [docs/self-hosting-readiness.md](docs/self-hosting-readiness.md): Stage 0 readiness gaps, verdict, and Slice 0 result before Stage 1. Read before any self-hosting work.
* [docs/setup.md](docs/setup.md): Dependency installation and environment setup. Only needed during initial setup.

---

## 🧱 Composition Type System Cheat-Sheet (ADR 25 / Phase 41)
Eiwa has **NO implementation inheritance** (`class`, `open`, `abstract`, and `override` are completely deleted). Reusability and polymorphism are composition-based:

| Eiwa | Closest Concept | Key Difference |
|--------|-----------------|----------------|
| **`type`** | `class` (Kotlin/Java/C#) | Holds state & identity. Cannot be extended (`no open`/no subclassing). Implements contracts (`:`), composes skills (`+`). |
| **`contract`** | `interface` (Java/C#), `trait` signature part (Rust) | Pure API signatures (no state, no impl, no constructors). Used for polymorphism and smart casting (`when (x) is Contract`). |
| **`skill`** | `trait` (Rust/Scala), `mixin` | Reusable behavior with method bodies (no state, no constructors). Borrows contracts (`:`) which are supplied by the consuming `type`. |
| **`object`** | `object` (Kotlin), static class (Java/C#) | True singleton with identity for static state & methods (`Object.member`). Bound to types via `} object {`. |

- **`implement`**: Mandatory keyword in `type` to implement contract methods or resolve skill method ambiguities.
- **Syntax Example:**
  ```kotlin
  contract Drawable { fun draw() }
  skill Shadow : Drawable { fun drawShadow() { draw() } }
  type Button : Drawable + Shadow {
      implement fun draw() { print("Button") }
  }
  ```

---

## ⚠️ Critical Rules & Gotchas for LLMs
1. **Zig Version:** Ensure compatibility with Zig `0.16.0`. Do not use deprecated API structures from older versions.
2. **Type Checking First:** Never generate code bypassing validations. All semantic checks, Null Safety, and Type Enforcements must happen in `src/core/type_system.zig` / `src/core/type_checker/` before the LLVM emitter.
3. **Boehm GC Integration:** Emitted allocations must go through the active heap allocator (`getHeapAllocFn`/`getHeapReallocFn`, GC_malloc-first when `prefer_gc_alloc`) — zeroed + GC-managed. Do not use raw malloc/free.
4. **Name Mangling:** Types, objects, skills, contracts, functions, and standard library methods use Name Mangling (e.g., `system_Int` instead of raw `Int`) in the LLVM backend to avoid naming collisions.
5. **No Placeholders:** When writing Eiwa examples or test cases, write complete, working assertions.
6. **Task Status Tracking:** Refer to [docs/roadmap.md](docs/roadmap.md) for the historic roadmap, completed phases, and pending features.
7. **Composition Type System:** NEVER use `class`, `open`, `abstract`, or `override`. Always use `type`, `contract`, `skill`, `object`, and `implement`.
8. **No Comments by Default:** Do not write comments in code. Keep a comment only when its absence would cause real confusion (e.g. an ABI quirk, a magic constant with non-obvious meaning) or the code is genuinely complex — one short line explaining why, not what.
9. **Idiomatic Eiwa First:** Prefer elvis `?:`, smart casts and `when` over manual null/empty checks; use typed enum values (`enum E: Int { V = ... }` + `.value`) instead of `when`/`ordinal` mapping helpers for external codes; never use `!!` when the compiler already narrowed; spawn processes with argument lists (`Process.spawn(exe, args)`), not shell strings; reuse existing helpers before duplicating; in compiler hot paths measure before trading clarity for micro-optimization.
10. **Long Calls Use Named Arguments on Separate Lines:** Calls to constructors, methods, or functions with many arguments (4+ that exceed a readable line, roughly >120 columns, or hard-to-read positional lists) must use named arguments (`name = value`), one per line, with the closing `)` on its own line. Short calls (1–3 arguments) may stay inline. Example:
```kotlin
val checker = Checker(
    scopes = MutableList<Scope>(),
    functions = MutableMap<String, FunctionSig>(),
    enums = MutableMap<String, List<String>>()
)
```

---

## 🚀 Compiler Engineering Strategy & Agent Skills

This project uses a coordinated engineering skill set to guide performance work and long-term self-hosting. These are engineering references, not permission to override Eiwa's existing language semantics, ADRs, or implementation constraints.

### Current Strategic Priorities

1. **Compile-time performance (current priority):** optimize compiler build time, user-program compilation latency, incremental compilation, throughput, and peak memory.
2. **Generated-program performance:** preserve and improve native runtime performance independently of compiler speed.
3. **Language design:** keep abstractions expressive while controlling compile-time complexity, allocations, binary size, and runtime representation.
4. **Self-hosting (long-term):** progressively implement the compiler in Eiwa, with a staged and reproducible bootstrap.

### Cross-language Engineering Principles

- **Go:** fast compile/edit/test loop, simple compiler phases, efficient dependency tracking, incremental work, and predictable tooling.
- **Rust:** explicit representation and ownership reasoning where appropriate, zero-cost abstractions, data locality, and careful specialization/code-size trade-offs.
- **Kotlin:** expressive type and API design, value-oriented abstractions, and ergonomic features with explicit boxing/allocation analysis.
- **LLVM:** correct and optimization-friendly IR, target-aware lowering, optimization remarks, and measured pass pipelines.

Do not copy another language's implementation blindly. Eiwa's semantics, current architecture, Zig 0.16.0 compatibility, and measured workloads take precedence.

### Skill Discovery and Usage

Skills are stored under `.agents/skills/`. Read the relevant `SKILL.md` before substantial work in that area. Use `eiwa-orchestrator` for cross-cutting changes, then load only the relevant specialist skills.

- `eiwa-orchestrator`: coordinate architecture and cross-cutting engineering decisions.
- `eiwa-compile-time`: compiler build/compile latency, incremental compilation, profiling, and memory.
- `eiwa-llvm-backend`: LLVM IR, pass pipelines, target lowering, and generated machine code.
- `eiwa-llvm-c-api`: LLVM 21 C API mechanics — API surface, opaque pointers, lifetimes, emission, determinism, Zig→Eiwa FFI porting. Load with `eiwa-self-hosting` or `eiwa-llvm-backend`.
- `eiwa-runtime-performance`: runtime representation, memory layout, allocations, and execution.
- `eiwa-language-design`: semantics, types, abstractions, and feature trade-offs.
- `eiwa-benchmarking`: reproducible benchmarks, profiling, and regression detection.
- `eiwa-self-hosting`: bootstrap design and migration to an Eiwa-implemented compiler.

### Mandatory Performance Workflow

For every substantial performance change:

1. Identify the affected phase and whether the target is compiler performance or generated-program performance.
2. Read the relevant architecture and ADR documentation before changing established design.
3. Establish a reproducible baseline and state a falsifiable hypothesis.
4. Profile before optimizing; do not guess at bottlenecks.
5. Make the smallest effective change.
6. Run correctness tests and relevant performance benchmarks.
7. Report before/after wall time, median and spread, peak memory where relevant, and trade-offs.
8. Inspect LLVM IR/optimization remarks/assembly when backend behavior is affected.

Keep these metrics distinct:
- Zig compiler build time;
- Eiwa source clean compile time;
- incremental compile time;
- compiler peak RSS and allocation volume;
- LLVM optimization/codegen time;
- generated executable latency/throughput;
- binary size.

### Self-Hosting Guardrail

Do not begin a wholesale rewrite prematurely. First stabilize language semantics, module/package behavior, diagnostics, standard-library foundations, compiler tests, deterministic output, and LLVM integration boundaries. Plan Stage 0/1/2 bootstrap and reproducibility checks before moving release builds to the self-hosted compiler.

### Conflict Resolution

When guidance conflicts, follow this order:

1. Eiwa language semantics and explicit standard-library declarations.
2. Existing accepted ADRs and documented architecture.
3. Correctness, safety, and Zig 0.16.0 compatibility.
4. This compiler engineering strategy and the specialist skills.
5. General conventions from Kotlin, Rust, Go, or LLVM examples.

If an ADR or current implementation appears to block a major performance improvement, explain the conflict and propose an ADR rather than silently bypassing the decision.
