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
- Implements expression parsing in precedence layers (recursive descent: ternary, elvis, `||`, `&&`, equality, `of`, comparison, bitwise, shifts, casts, add, mul, unary, call/primary).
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

### Coroutines Stackless (`coroutines_transform.zig`, `coroutine_*.zig`)
Eiwa's concurrency model is **cooperative stackless coroutines** (Kotlin-style `task {}`/`await()`), with no C coroutine runtime (neco removed, 2026-08). The compiler rewrites suspending task bodies into **state machines** (heap `Continuation` objects) driven by an Eiwa-pure `Scheduler`:
- **Entry/orchestration** (`coroutines_transform.zig`): `transformProgram`/`transformModule` sweep every module in the registry, reuse memoized suspend checks, and lower `task { }`/`.await()`/`sleep`/`yield` into `Scheduler` calls plus generated `__TaskBlockN` continuation types (`resume()` switch state machines).
- **Support modules:** `coroutine_syntax.zig` (`hasTaskOrAwait`, `containsAwait`, `containsTrueSuspend`, task/await/cooperative predicates and AST builders), `coroutine_engine.zig` (state-machine rewriting of statements/branches/try, `machineBuildStmts`, `buildResume`, `containsSuspendMarker`), `coroutine_captures.zig` (captured/free variable analysis) and `coroutine_ctx.zig` (per-transform context, generated-type and suspend-site caches).
- **Runtime** (`src/std/coroutines.ei`): `Scheduler` (intrusive FIFO + timer heap + virtual clock), `StackTask<T>`, `Continuation` contract. Suspension points (`sleep`/`sleepMs`/`yield`) reach OS primitives via FFI (`nanosleep`/`sched_yield`/`poll`).
- GC-safe by construction: suspended state lives in heap objects, so the conservative OS-stack scan covers everything — no stack switching, no shadow stack.

---

## 3. Backend (Native LLVM)

Eiwa compiles directly to **LLVM IR** via the LLVM C API, delivering instant feedback loops during development and extreme performance in production.

### 3.1. LLVM IR Emitter (`src/backend/llvm_emitter/`)
The primary backend (and the only one since ADR 48), wired to the LLVM C API from Zig (LLVM 21). Submodules: `c_bindings.zig` (`@cImport` of `llvm-c/` Core, Target, TargetMachine, ExecutionEngine, Analysis, BitWriter, PassBuilder), `types.zig` (Eiwa → LLVM type mapping), `core.zig` (module/prologue/declarations/ownership/target/emission/linking), `expression.zig` and `statement.zig` (IR lowering), `windows_sjlj.zig` (setjmp/longjmp ABI helpers).
- **Scripts (`eiwac run file.ei`) / `eiwac test`**: the resolved AST is lowered to LLVM IR in memory and executed through LLVM's legacy ExecutionEngine (MCJIT: `LLVMCreateExecutionEngineForModule`; ADR 46 calls it OrcJIT, but the code path is MCJIT) — no intermediate files on disk.
- **Projects (`eiwa run` → `eiwac run --aot`)**: build-if-stale into the binary cache, then `exec` the cached native binary.
- **`build`**: the IR is emitted to an object file and linked into a native binary (`cc`, or `zig cc` when cross-compiling, ADR 57). Dev builds run only `mem2reg`; `--release` runs the full `default<O3>` pipeline (ADR 46).
- Native FFI to system libraries (Boehm GC, libcurl, libpq, POSIX) via LLVM extern declarations.

**Runtime representation of the composition model:** concrete `type` instances carry no hidden vptr. A value typed as a `contract` is a **fat pointer** `{ data, vtable }` (ADR 47): every `(type, contract)` pair gets its own constant vtable global, so multi-contract dispatch is O(1) and LLVM can devirtualize when the vtable is statically known. Calls on concrete receivers are direct static calls — dynamic dispatch is only paid where contracts are actually used. Closed unions (`union`, ADR 72) use a per-member **descriptor global** as identity (`{ data, &Type_descriptor }`, ADR 73) for `is`/`when` dispatch and serde tags; `catch` matches against the `Throwable` contract through the same fat-pointer machinery.

### 3.2. Incremental Pipeline & Cache (ADR 58, ADR 78)
The resolved AST is not always lowered as a single module. `main.zig` picks one of three paths:

1. **Binary cache hit** (`~/.eiwa/cache/bin/<sha256>`): the key hashes the whole import closure's sources, the `eiwac` executable itself (which embeds the stdlib), target, codegen flags and the monomorphization pool signature. A hit copies the cached binary and skips the backend entirely (~0.01–0.03s).
2. **Multi-unit split emission (default for cached host builds)**: modules are classified (ADR 78): std and `--module-path` modules are dependency modules; project modules are entry modules.
   - The **root entry module** is the entry unit (owns `main`/`init` shim, argv support, exception globals, GC ctor) and is re-emitted every build. Other project modules each become their own unit (`~/.eiwa/cache/units/<hash>.o`), keyed by the compiler executable, target, declaration-surface digest, reachable digest and module source.
   - Dependency modules are sorted largest-first and round-robin grouped into up to 8 units, cached as `~/.eiwa/cache/objects/<program-key>.dN.o`. With a single project module the layout stays two units: `objects/<program-key>.o` (deps) + entry object.
   - Units are emitted in parallel (up to `min(units, min(cpu_count, 4))` workers) and pruned per unit by `reachable_filter`. Symbol ownership between units: shared mutable runtime state, GC ctor and `main` belong to the entry unit; helpers/lambdas are `internal`; types, functions and vtables are defined by the owning unit and `extern` elsewhere; every unit pre-declares the complete vtable set (for `is` checks); generic template constructor names follow the ownership sets (`owned_names`/`foreign_names`) so sibling units do not stub the same symbol.
3. **Single module** (`--no-cache`, cross targets, or non-GC): the legacy whole-program path.

`eiwac check` runs only the frontend and type checker (no LLVM), for editors/CI.

**Remaining ADR 78 work:** one cached object per dependency source module instead of at most 8 groups (with per-module declaration-surface keys), and the emitter thread-safety cleanup (threadlocal globals, per-unit arenas, `std.once` LLVM init) needed for unrestricted N-way parallelism.

### Build System (`main.zig`)
Orchestrates the flow: `check` (frontend + typecheck only), `run` (JIT for scripts, AOT cache for projects), `test` (native test runner; parallel child processes), `build` (object + link). It also owns the cache keys, the split-unit orchestration and `--target` cross-compilation.

### 3.3 Self-Hosted Emitter (Stage 1, experimental: `selfhost/`)
The self-hosted compiler is a standalone Eiwa package (`selfhost/eiwa.yaml`, `selfhost/src/`, `selfhost/test/`), layered as `src/support/` (shared primitives), `src/frontend/` (`token.ei` token definitions, `lexer.ei`, `ast.ei`, `parser.ei` + `parser/{core,expression,statement,declaration}.ei`), `src/sema/` (`checker.ei` typechecker starter), `src/ir/` (`module.ei` lowered IR values, `lower.ei` AST -> IR) and `src/backend/` (LLVM wrappers/link/codegen); tests mirror layers under `selfhost/test/{frontend,sema,ir,backend}/`. Imports inside `src/` use package-root paths (`.support.ascii`, `.frontend.lexer`, `.backend.llvm`); root-relative imports resolve against the nearest ancestor `eiwa.yaml` package root (and its `src/`) before the entry-root fallback (ADR 85). First slice of the Eiwa-written backend:
- `selfhost/src/backend/llvm_native.ei`: the `NativeLLVM` `lib` block (LLVM C API 21) only.
- `selfhost/src/backend/llvm.ei`: the `Llvm` object wrapper over `NativeLLVM` — context/module/builder lifetime, `int1`/`int32`/`int64` types, `LLVMFunctionType`/params, globals and string constants, `alloca`/`load`/`store`/`add`, control flow (`icmp` with typed `IntPredicate: Int` enum, `br`, `condbr`, `phi`+`LLVMAddIncoming`, `switch`+`LLVMAddCase`), aggregates (`pointerType`, anonymous `structType`, named/recursive `structCreateNamed`+`setStructBody`, `constNull`/`constStruct` for fat-pointer/vtable constants, `arrayType` via `LLVMArrayType2`, `getNamedFunction`/`globalValueType`/`buildCall` via `LLVMBuildCall2`, `buildStructGEP`, `buildExtract`, `buildInsert`), attributes (`attributeReturnIndex`/`attributeFunctionIndex`, `enumAttributeKind`, `enumAttribute` throwing on unknown kind, `stringAttribute`, `addAttributeAtIndex`, `addParamAttribute`, `addFunctionAttribute`), atomics (typed `AtomicOrdering: Int` and `AtomicRMWOp: Int` enums, `buildAtomicRMW`, `buildAtomicCmpXchg`), target machine/emission (`initializeTargets` via per-target AArch64/X86 init symbols since the C `AllTargets` helpers are header-only inline functions, `defaultTargetTriple`, `hostCPUName`/`hostCPUFeatures`, `targetFromTriple`, `createTargetMachine` with typed `CodeGenOptLevel`/`RelocMode`/`CodeModel` enums, `createTargetDataLayout`/`copyStringRepOfTargetData`, `setTarget`/`setDataLayout`, `emitToFile` with `CodeGenFileType` and error string, disposal helpers), pass pipeline + dumps (`runPasses` with pass-builder options and copied/disposed `LLVMGetErrorMessage` error, `printToString`/`printToFile`), JIT (`linkInMCJIT`, `createExecutionEngine` — takes ownership of the module; callers dispose only the engine then the context — `functionAddress`/`globalValueAddress`, `addGlobalMapping`, `disposeExecutionEngine`), `ret`, `verify` (returns `String?` with the copied `LLVMVerifyModule` error, action `2`), `printToString` (copies and disposes the LLVM string), `printToFile` (returns `String?` error), module/context disposal.

IR lowering starter (`selfhost/src/ir/module.ei`, `selfhost/src/ir/lower.ei`) and LLVM codegen (`selfhost/src/backend/llvm_codegen.ei`) now lower `Int` arithmetic/bitwise expression functions and match `samples/golden_ir/arith.ll` (`GoldenAdd`/`GoldenBits`/`GoldenNot`); lowering of statements, calls, control flow and non-Int types plus the driver port are still pending. `selfhost/test/backend/llvm_test.ei` exercises slice 2 (globals, strings, memory ops, verifier error path, printing) and `selfhost/test/backend/llvm_cfg_test.ei` exercises slice 3 (conditional branch + phi, switch cases, and all 10 `IntPredicate` opcodes) and `selfhost/test/backend/llvm_struct_test.ei` exercises slice 4 (recursive named struct + GEP, struct insert/extract + const null, constant-struct global as vtable shape), `selfhost/test/backend/llvm_calls_test.ei` covers explicit function-type calls and array-in-struct shape, `selfhost/test/backend/llvm_exceptions_test.ei` covers the `EiwaExceptionFrame` layout and `_setjmp`/`_longjmp` declarations with `returns_twice`/`noreturn` attributes, and `selfhost/test/backend/llvm_attrs_atomics_test.ei` exercises slice 5 attributes and atomics and `selfhost/test/backend/llvm_target_test.ei` exercises slice 6 target machine + object/assembly emission (including write-error path) and `selfhost/test/backend/llvm_passes_test.ei` exercises slice 7 (`mem2reg` promotion + invalid pipeline error + IR dumps) and `selfhost/test/backend/llvm_jit_test.ei` exercises slice 8 (MCJIT creation, function/global address lookup, real call of JIT'd `add(20, 22) == 42` via a C trampoline in `selfhost/test/backend/call_ptr.c`) and `selfhost/src/backend/link.ei` + `selfhost/test/backend/link_test.ei` exercise the slice-6 link driver (`Link.linkObjects` spawns `EIWA_CC`/`cc` and waits the exit code; links an emitted `main` object and runs it expecting exit 42). Real builds link with `-L$(llvm-config --libdir) -lLLVM-21`; tests/JIT resolve libLLVM from the `eiwac` host.

### 3.4 Self-Hosted Frontend (Stage 1, experimental: `selfhost/src/frontend/lexer.ei`)
First frontend slice: `TokenKind`/`Token(kind, lexeme, line, col)` in `selfhost/src/frontend/token.ei`; `Lexer` state struct and `lex(source): List<Token>` in `selfhost/src/frontend/lexer.ei`. TokenKind mirrors the Zig lexer tokens: all keywords (incl. `!is`, bool literal), identifiers, int/double/string literals, brackets, annotations, `...`, optional/chaining (`?`, `?.`, `?:`), `!!`, bitwise/shift/logical operators, `->`; scanner covers `//` comments, string escapes and `${...}` interpolation (nested braces/inner strings as one StringLiteral token), byte reads via named `Ascii` constants (`selfhost/src/support/ascii.ei`), and throws `Exception` with position on unterminated strings/unknown characters. `selfhost/test/frontend/lexer_test.ei` covers positions, every keyword/symbol mapping, interpolation, comments, doubles and errors. `selfhost/src/frontend/ast.ei` defines `Expr`/`ExprKind` (`IntLiteral`, `DoubleLiteral`, `StringLiteral`, `BoolLiteral`, `Identifier`, `ArrayLiteral` with `elements`, `MapLiteral` with `elements`, `Member`, `Index`, `Unary`, `Binary`, `Call` with `receiver`/`index`/`args`), `Stmt`/`StmtKind` (`Expression`, `ValDecl`, `VarDecl`, `Assign`, `Return`, `If`, `While`, `For` with `indexName`/`itemName`/iterable/body, `Leave`, `Block`), `ImportDecl`, `TestDecl`, `InitDecl`, `Param`, `FunBody`/`FunBodyKind`, `FunDecl`, `Program`, with `line`/`col` positions on AST nodes; `selfhost/src/frontend/parser.ei` (thin `parse` entry delegating to `frontend/parser/{core,expression,statement,declaration}.ei` — `Parser` cursor/helpers, expressions, statements, top-level declarations) parses top-level `import { ... } from "..."`, `init { ... }` and `test "..." { ... }` blocks, and `fun name(params): Type` declarations with expression bodies (`= expr`) or block bodies (`{ ... }`), statements (`val`/`var` declarations with optional type, assignment, line-bound `return`/`leave` with optional value, `if`/`else if`/`else`, `while`, `for` with optional `item ->` / `index, item: Type ->` header, including value-position `for` in `val`/`var`, assignment and `return` as `ExprKind.For`, expression statements), and expressions (int/double/string/bool literals, identifiers, array literals `[a, b]`/`[]`, map literals `[k of v]` (`of` infix between comparison and equality), chained postfix member/method-call/index access, calls with argument lists, unary `-`/`!`/`~`, multiplicative/additive/shift/bitwise/comparison/equality/`&&`/`||` precedence, parentheses), returning a `Program`; syntax errors throw positioned `Exception`. `selfhost/test/frontend/parser_test.ei` (16 tests) covers declarations, precedence/parentheses, unary/comparison/logical precedence, calls and literals, block/loop/control flow, typed val/else-if, bare `return`/valued `leave` line boundaries, bitwise/shift precedence, AST positions, top-level imports/init/test, postfix member/method/index chaining, array literals/for loops/map literals, and error paths.

### 3.5 Self-Hosted Sema (Stage 1, experimental: `selfhost/src/sema/checker.ei`)
Typechecker starter: `ValueType` (`IntType`/`BoolType`/`DoubleType`/`StringType`/`VoidType`, `: String` typed enum), `Variable`, `Scope`, `FunctionSig`, `Checker`; declares all function signatures in a `MutableMap` before checking bodies (forward calls), checks literal/identifier/call expressions (arity and argument types), unary/binary operators (numeric `Int`/`Double` promotion to `Double`, `String` + scalar -> `String`, comparison, equality, logical, bitwise/shift), `val`/`var` declarations (optional type, `val` immutability), block scopes, `if`/`while` Bool conditions, `return` type matching, conservative guaranteed-return analysis (`Return`/block/`if` with `else`; loops do not count), `leave` only inside loops, and top-level `init`/`test` bodies; imports are explicitly rejected while module loading is pending; errors throw positioned `Exception`. `selfhost/test/sema/checker_test.ei` (7 tests) covers valid functions/forward calls/init/test, control flow and `leave`, numeric promotion/String concatenation, return/operand mismatches, undeclared names/calls/arity, duplicate functions, import rejection, `val` immutability/block scope/loop-only `leave`, and return-flow errors. Remaining: full grammar (types/contracts/unions, when/try/interpolation), map literal/array/for type support in the checker and IR lowering, full typechecker (contracts/generics/null safety/module imports/full control-flow), full AST -> IR lowering beyond the Int arithmetic starter, and the `selfhost/src/main.ei` driver.
