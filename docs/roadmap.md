# Eiwa Compiler Roadmap & Progress

This document tracks the historical progress, current status, and future roadmap of the Eiwa Compiler. 

> **For AI Agents:** Use this file to identify the current phase, check what has already been built, and check off completed tasks as you work.
> **Phase 86 — View `MutableList` → `List` na borda de chamadas** (live view com backing compartilhado, sem segfault) — **concluída**.
> **Phase 85 — Build falha em stub, IR inválido fail-loud (issue #5)** — **concluída** (2026-09-16).
> **Phase 73 — Incremental Object Cache & Fast `run`** (Two-Unit Split `deps.o` × `entry.o`, cache AOT `~/.eiwa/cache/bin`, 0.01s hit / 0.27s warm edit) — **concluída**.
> **Phase 84 — `Map` com valor nullable** (`contains` caminhando buckets por chave) — **concluída** (2026-09-16).
> **Phase 82 — `this` em defaults de métodos/extensões** (`this` = receiver via `substituteParam`) — **concluída** (2026-09-16).
> **Phase 87 — Shadowing top-level & top-level nos testes** (`val error` sombreia `fun error`; top-level executa por teste) — **concluída** (2026-09-16).
> **Phase 88 — Renomear `break` → `leave`** (hard break da keyword, sem alias; decisão em ADR 69) — **concluída** (2026-09-17).
> **Fase atual (2026-10):** follow-ups abertos (G2–G10, F3–F4, H1–H3, 75.8/75.9, 91.4). **Phase 89** (string multilinha) — **concluída**. **Phase 91** (smartcast de nullable em `if`/ternário/`when`) — **concluída**. **Phase 90** (`throw` em `return`/`leave`) — **concluída**. **F2** (trailing `if`/`when` em `task`) + **79.2** (bônus) — **concluídos**. **T1/T2** (spawn detached) + **T3** (stack 8 MiB configurável) — **concluídos** (v0.0.94/v0.0.95).
> **Phase 72 — Lacunas do ADR 31 no backend LLVM** (campos de receiver em lambdas sem `this.`; safe-calls encadeados `?.`) — **concluída**. **Phase 98** (allocas em loops + sigaltstack por thread) — **concluída** (2026-10-20).
> **Phase 69 — Dispatchers & Thread Pool** (paralelismo real multi-core estilo Kotlin `Dispatchers`, `task {}` eager em thread pool de N cores, `std.thread`/`std.atomic`, `sync`, `Mutex`) — **concluída** (ADR 51).
> **Phase 68 — Coroutines Stackless** (async/await Kotlin-style; remoção do backend C + neco) — **concluída** (ADR 48).
> **Phase 99 — LSP em Eiwa (MVP stdio)** — **concluída** (2026-11-05): servidor `lsp/` 100% Eiwa (framing Content-Length, didOpen/didChange/didSave/didClose, publishDiagnostics via `eiwac check`, hover/completion/definition/documentSymbol same-file); `Stdin.readLine/readExact` em `std.io` + trampolim C `eiwa_stdio`; `eiwac check`/`eiwa check` (typecheck sem codegen, ~0.05s); 9 testes nativos `lsp/test/analysis_test.ei` verdes (layout cli: `src/` + `test/`, imports `.lsp.src.*`). Follow-ups: overlay de buffer não-salvo, goto/symbols cross-file, transporte TCP, clientes VSCode/Zed.

---

## 🚀 Phase Status & Task Breakdown

### Phase 1 to Phase 5: Infrastructure and Parser (COMPLETED)
- [x] Initialize Zig build environment.
- [x] Create robust lexer and recursive descent parser.
- [x] Establish basic C transpiler and inference engine.

### Phase 6: Control Flow & Expressions (COMPLETED)
- [x] Implement Math, Logic, and Comparison Operators.
- [x] Implement `while` loops, `return`, and assignments.
- [x] Validate via recursive `fibonacci.ei` execution.

### Phase 7: Architecture Refactoring & Documentation (COMPLETED)
- [x] Split source into `core`, `frontend`, and `backend` modules.
- [x] Add Zigdoc to all structural components.

### Phase 8: Classes and OOP Pragmatism (COMPLETED — SUPERSEDED BY PHASE 41)
> **Nota:** O modelo `class` construído aqui (e estendido na Phase 30 com herança) será substituído pelo sistema de composição `type`/`contract`/`skill` da Phase 41 (ADR 25). `class`, `open` e herança serão removidos da linguagem.
- [x] **Task 8.1:** Update Lexer and AST to support `class`, properties, and primary constructors.
- [x] **Task 8.2:** Implement property access (`.`) and instantiation parsing.
- [x] **Task 8.3:** Transpile classes into C `struct` definitions and initialize them safely via implicit `_new` calls.
- [x] **Verify:** Instantiate `class Person(val name: String, var age: Int)` successfully.

### Phase 9: Type Checker Enforcement (COMPLETED)
- [x] **Task 9.1:** Introduce `Scope` (Symbol Table) for resolving variables inside blocks.
- [x] **Task 9.2:** Add `resolved_type` mapping to the AST.
- [x] **Task 9.3:** Emit detailed, rich compiler errors (pointing to exact line and column) when assigning incompatible types.
- [x] **Verify:** The compiler intercepts a `String` to `Int` reassignment, prints a rich `TypeError`, and aborts.

### Phase 10: Standard Library & Advanced Primitives (COMPLETED)
- [x] **Task 10.1:** Implement a native `String` type structure (size + buffer) rather than raw C pointers (`const char*`).
- [x] **Task 10.2:** Transpile `+` operator on Strings into native functions using AST `resolved_type`.
- [x] **Verify:** Manipulate strings natively.

### Phase 11: Methods and Operator Overloading (COMPLETED)
- [x] **Task 11.1:** Add methods support inside classes (`fun` within `class_decl`).
- [x] **Task 11.2:** Inject `self` automatically into method scopes via the TypeChecker.
- [x] **Task 11.3:** AST Desugaring! Convert `a + b` to `a.plus(b)` dynamically during semantic analysis.
- [x] **Verify:** Class `Vector` successfully overloads the `+` operator natively.

### Phase 12: Function Modifiers (COMPLETED)
- [x] **Task 12.1:** Introduce `kw_override` and `kw_operator` to the Lexer and AST.
- [x] **Task 12.2:** Update Parser to parse modifier arrays before function declarations.
- [x] **Task 12.3:** Semantic Enforcement: Block compilation if an overloaded math method is missing the `operator` modifier.
- [x] **Verify:** Strict Kotlin-like enforcement prevents accidental overload.

### Phase 13: Null Safety (COMPLETED)
- [x] **Task 13.1:** Introduce nullable types (`String?` and `String | null`).
- [x] **Task 13.2:** Introduce safe call `?.`, elvis operator `?:`, and not-null assertion `!!`.
- [x] **Task 13.3:** Semantic Enforcement: Block compilation if a nullable type is accessed unsafely.
- [x] **Task 13.4:** Add support to `print()` as a native built-in function via a bypass in the TypeChecker mapping the invocation to C `_Generic printf`. (Note: Later cleaned up via standard library packages).
- [x] **Verify:** Compiler intercepts null-safety violations and the C transpilier emits ternary checks.

### Phase 14: CLI & Build Pipeline (COMPLETED)
- [x] **Task 14.1:** Implement the `eiwa build file.ei` command in the CLI (`main.zig`).
- [x] **Task 14.2:** The `build` command compiles the code generating a standalone static binary without executing it.
- [x] **Task 14.3:** Optimize the pipeline of the C Transpiler to erase intermediate `.c` and `.o` files, leaving only the executable.

### Phase 15: Memory Management & Garbage Collection (COMPLETED)
- [x] **Task 15.1:** Replace manual allocations (`malloc`) in the C Transpiler with a conservative Garbage Collector (Boehm GC) via the `-lgc` linker flag.
- [x] **Task 15.2:** Eliminate memory leaks in native objects (`EiwaString`, class instances).
- [x] **Task 15.3:** Ensure runtime object lifecycles are safe and do not freeze execution.

### Phase 16: Módulos & Multi-file Compilation (COMPLETED)
- [x] **Task 16.1:** Add support for the `import` keyword in the Lexer/Parser.
- [x] **Task 16.2:** Allow the compiler to read, analyze, and compile multiple `.ei` files into a single Global AST.
- [x] **Task 16.3:** Resolve namespace collisions between files using dynamic Name Mangling.

### Phase 17: Core Library, Arrays & For-Loops (COMPLETED)
- [x] **Task 17.1:** Remove the native bypass of functions like `print()`, `assert()`, `exit()` in the TypeChecker, utilizing the hidden standard library package instead.
- [x] **Task 17.2:** Native support for Collections/Arrays (`[String]`).
- [x] **Task 17.3:** Support native iteration with `for` loops (`for (item in list)`).

### Phase 18: Short Ternary Operator (COMPLETED)
- [x] **Task 18.1:** Add support in the Lexer/AST for the Ternary Operator (`condition ? true_expr : false_expr`).
- [x] **Task 18.2:** Implement short ternary (`condition ? true_expr`), which returns `null` automatically if the condition is false.
- [x] **Task 18.3:** Implement semantic validation (verify matching types, forcing short ternaries to return union types with `null`).
- [x] **Task 18.4:** Transpile control structure safely to the C ternary operator.

### Phase 19: Exception Handling & Multi-Catch (COMPLETED)
- [x] **Task 19.1:** Implement support for `try` and `catch` blocks (excluding `finally` to simplify design).
- [x] **Task 19.2:** Add support for Multi-Catch (`catch (e: ExceptionA | ExceptionB)`) and optional catch blocks (`catch { ... }`).
- [x] **Task 19.3:** Map Exceptions and non-local unwinding in the C Transpiler via `<setjmp.h>` (setjmp/longjmp).

### Phase 20: LLVM Native Emitter & Release Pipeline (COMPLETED — LLVM é o único backend, ver Phase 68)
> **Nota (2026-08, Phase 68):** com a remoção do backend C (Fase F da Phase 68), o LLVM deixa de ser
> "padrão com C secundário" e vira o **único backend** (obrigatório no build.zig). O histórico abaixo
> (paridade e promoção) está mantido; a Task 20.12 foi concluída e o backend C entra em remoção.
> **Nota de paridade (Ago 2026, branch `feat/llvm-backend-parity`):** a Task 20.12 (promoção do LLVM a padrão) está **bloqueada** — o emissor ainda não tem paridade total com o backend C.
> **Avanços estruturais recentes (Fev/Ago 2026):**
> 1. **Resolução Estática de Propriedades de Classe na AST (`owner_type_c_name`)**: Adicionamos o campo `owner_type_c_name` aos nós `identifier` e `assignment` da AST (`src/core/ast.zig`) e sua anotação estática no Type Checker (`src/core/type_checker/infer_expr.zig`). Isso eliminou heurísticas frágeis de varredura/adivinhação de structs via HashMap no backend LLVM (`statement.zig` e `expression.zig`), garantindo calculo exato de offsets `GEP2` e prevenindo colisões com structs da stdlib (ex: `json_JsonParser`).
> 2. **Gaps de Paridade Corrigidos:** `hashCode` de primitivos, builtins de `NativeArray` (`.length`/`.push`/`.get`/`.set`), `String.replace`, comparadores de String via `strcmp` (`==`/`!=`), literais de array com wrap em `List<T>`, `for`-in, e terminators de control-flow.
> 3. **Erros de null-termination de Enums:** Corrigidos com `dupeZ` no registro de nomes de enum globals em LLVM IR.
> 4. **Isolamento de Suíte de Teste com `setjmp`**: Suíte de teste LLVM atualizada para envolver cada bloco de teste em quadros de exceção `setjmp`, permitindo isolar falhas e relatar resultados exatos sem abortos silenciosos.
> Gap estrutural remanescente: **dynamic dispatch de contratos** (Phase 61 prioritária). Todos os special cases estão marcados com `TODO(emitter): SPECIAL CASE` para revisão.
Substituição completa do backend C por um emissor nativo LLVM IR construído 100% em memória via LLVM C-API 21 (`llvm-c/Core.h`), eliminando I/O de disco e subprocessos shell.
- [x] **Task 20.1:** Adicionar suporte às flags `--backend=c|llvm` e `--release` na CLI (`src/main.zig`), com detecção dinâmica do LLVM 21 em `build.zig`.
- [x] **Task 20.2:** Construir a infraestrutura básica do emissor nativo LLVM (`src/backend/llvm_emitter/`) traduzindo a AST Resolvida (primitivos, variáveis, condicionais, loops `while` e funções) diretamente em estruturas LLVM em memória.
- [x] **Task 20.3:** Conectar passes de otimização LLVM via PassBuilder (`default<O3>` para `--release` e `mem2reg` para dev) para gerar binários nativos de alta performance.
- [x] **Task 20.4:** Otimizações de Build-Time (Dev Loops instantâneos em < 77ms):
  - Eliminar escrita de arquivos `.ll` e `.c` no disco.
  - Execução JIT instantânea via OrcJIT (`LLVMCreateExecutionEngineForModule`) e emissão direta de objeto `.o` (`LLVMTargetMachineEmitToFile`) sem invocar `clang`/`llc`.
- [x] **Task 20.5:** Suporte a Binário Nativo Direto (`eiwa build --backend=llvm`) com `-O3` e `-lgc` ativado.
- [x] **Task 20.6:** Tipos Compostos & Instanciação (`type`, `object`, `enum`):
  - Mapear campos de `type` para `LLVMStructTypeInContext`.
  - Instanciação de objetos gerenciada pelo GC (`malloc` / `GC_MALLOC`).
  - Leitura e escrita de propriedades (`LLVMBuildStructGEP2`, `.get_expr`, `.set_expr`) e chamadas de métodos de instância.
- [x] **Task 20.7:** FFI Nativo & Bibliotecas C (`lib Name { ... }`):
  - Declaração dinâmica de protótipos de funções C externas no módulo LLVM (`declareLib`).
  - Interoperabilidade com bibliotecas nativas C (`libcurl`, `libpq`, `Boehm GC`, POSIX libc).
- [x] **Task 20.8:** Arrays & Coleções Genéricas (`List<T>`, `Map<K, V>`, `[1, 2, 3]`):
  - Tradução de literais de array (`array_literal`) e expressões de índice (`arr[i]`, `index_expr`, `index_set_expr`).
  - Suporte a layout de array buffer (tamanho, capacidade e elementos) em LLVM IR.
- [x] **Task 20.9:** Lambdas & Closures (`() -> T`):
  - Emissão de funções anônimas em LLVM IR (`lambda_expr`).
  - Suporte a chamadas dinâmicas a ponteiros de função/lambdas em LLVM IR.
- [x] **Task 20.10:** Sistema de Composição (`contract` & Dynamic Dispatch):
  - Emissão e vinculação de implementações de contratos (`contract`) em `type` no LLVM IR.
  - Suporte a chamadas polimórficas de contrato no LLVM backend.
- [x] **Task 20.11:** Exceções & Fibras (`try/catch` e `task { }` / `.await()`):
  - Suporte a propagação de exceções e controle de fluxo seguro em LLVM IR.
  - Suporte a concorrência e tarefas em LLVM IR.
- [x] **Task 20.12:** Transição Completa & Promoção do Backend LLVM a Padrão Oficial (**CONCLUÍDA — paridade total alcançada**):
  - Promover o LLVM Native Emitter (`--backend=llvm`) como o backend oficial padrão da linguagem Eiwa.
  - Backend C mantido como suporte secundário legado (`--backend=c`).
  - Critério objetivo de promoção: paridade total na suíte nativa — `eiwac test samples/tests` com `--backend=llvm` (default quando LLVM disponível) passa 53/53, idêntico ao backend C; `failing_llvm` zerado (Phase 64); suíte completa verde nos dois backends + `zig build test`.

### Phase 21: Native Test System & CLI Refinements (COMPLETED)
- [x] **Task 21.1:** Add native `test "name" { ... }` blocks in the AST and Parser.
- [x] **Task 21.2:** Implement the `eiwa test` CLI command to search for `_test.ei` files and run test suites in isolation.
- [x] **Task 21.3:** Make file extensions optional in imports (focusing strictly on `.ei` files).
- [x] **Verify:** Native tests run and pass using `eiwa test`.

### Phase 22: Top-Level Statements & Hybrid Main (COMPLETED)
- [x] **Task 22.1:** Update the AST and Parser to allow free statements (e.g. `print`, function calls) at the root level of files.
- [x] **Task 22.2:** The TypeChecker scopes all root-level statements and compiles them in order.
- [x] **Task 22.3:** The CTranspiler wraps top-level statements inside the generated `eiwa_main()` or `main()`, avoiding the need for `fun main()`.
- [x] **Task 22.4:** Support Hybrid Main: if the user provides `fun main()`, top-level statements are either wrapped or checked for conflicts.
- [x] **Task 22.5:** Ensure imported modules do not execute their top-level statements; only the entry file or tests run.
- [x] **Verify:** Samples run correctly without needing an explicit `fun main()`.

### Phase 23: Function Overloading & Global Symbol Table (COMPLETED)
- [x] **Task 23.1:** Replace the temporary `.Unknown` type with a global symbol table supporting Function Overloading and C backend Name Mangling.
- [x] **Task 23.2:** Resolve overloaded calls (e.g. `System.print(String)` and `System.print(Int)`) checking argument types statically.
- [x] **Task 23.3:** Validate cross-file overloaded functions in the Global AST.

### Phase 24: Native SDK Architecture (COMPLETED)
- [x] **Task 24.1:** Eliminate utility methods from raw C runtime (`eiwa_runtime.h`), moving primitive logic into the Eiwa SDK.
- [x] **Task 24.2:** Create clean C bindings (`lib C { fun printf(...) }`) and implement the `String` class entirely in Eiwa.
- [x] **Task 24.3:** Move print overloads, `toString` conversions, and concatenation to `std/core.ei`.

### Phase 25: User-Defined Annotations & Metadata (PENDING / LATER)
- [ ] **Task 25.1:** Add support in the Lexer, AST, and Parser for user-defined annotations (e.g. `annotation Header(files: [String])`).
- [ ] **Task 25.2:** Validate that annotations used in code are declared in scope and have matching argument types.
- [ ] **Task 25.3:** Save annotations as reflectable metadata or compile-time options.

### Phase 26: Standard Library Packages & Time API (COMPLETED)
- [x] **Task 26.1:** Map the virtual prefix `std.*` in imports to resolve files inside the compiler's internal `std/` directory.
- [x] **Task 26.2:** Migrate core utilities to the `std.core` package (`std/core.ei`).
- [x] **Task 26.3:** Implement `std.time` package featuring the **Epoch-First** `Time` and `Duration` abstractions.
- [x] **Task 26.4:** Encapsulate `<time.h>` calls inside the `lib NativeTime` block.

### Phase 27: Unary Operators (COMPLETED)
- [x] **Task 27.1:** Add support in the Lexer and Parser for unary prefix operators (e.g. `-10`, `!condition`).
- [x] **Task 27.2:** Update the AST to support `UnaryExpression`.
- [x] **Task 27.3:** Infer unary types in the TypeChecker (`!` requires/returns `Bool`, `-` requires/returns numeric).
- [x] **Task 27.4:** Emit unary expressions in the C Transpiler.

### Phase 28: Native File I/O (`std.fs`) (COMPLETED)
- [x] **Task 28.1:** Design the `std.fs` package containing modern abstractions for reading and writing files (e.g. `File`, `Path`).
- [x] **Task 28.2:** Implement bindings via `lib NativeFS` encapsulating standard POSIX/C library calls (`fopen`, `fread`, `fwrite`, `fclose`).
- [x] **Task 28.3:** Ensure resource clean-up and prevent file descriptor leaks.
- [x] **Task 28.4:** Implement convenience methods (e.g. `fs.readFile(path: String) -> String`).

### Phase 29: True Generics & Collections (`std.collections`) (COMPLETED)
- [x] **Task 29.1:** Add support for Generics in the Parser and TypeChecker (via Monomorphization) to allow container classes without casting.
- [x] **Task 29.2:** Update C Transpiler to emit clean monomorphized structs (e.g. `Box_Int`, `Box_String`) without compiler errors.
- [x] **Task 29.3:** Implement `std.collections` package featuring `List<T>`, `MutableList<T>`, `Set<T>`, `MutableSet<T>`, `Map<K, V>`, and `MutableMap<K, V>`.
- [x] **Task 29.4:** Add dynamic memory allocations (`GC_REALLOC`) for growing arrays in the runtime.
- [x] **Task 29.5:** Implement hash codes (`hashCode()`) for native types (`String`, `Int`) to support hash map bucket placement.

### Phase 30: Class Inheritance & Polymorphism (COMPLETED)
- [x] **Task 30.1:** Introduce the `open` keyword to the Lexer and Parser.
- [x] **Task 30.2:** Update class declaration syntax to parse inheritance: `class SubClass : SuperClass(args)`.
- [x] **Task 30.3:** Support method overrides (`override` keyword check) and resolve member inheritance in the Type Checker.
- [x] **Task 30.4:** Implement struct embedding in the C Transpiler (first field represents the parent class).
- [x] **Task 30.5:** Emit function pointers for polymorphic methods in the struct and wire them up in constructors.
- [x] **Task 30.6:** Implement type compatibility and casting rules (upcasting and downcasting/smart casts) in the Type Checker.

### Phase 31: Lambda Expressions & Higher-Order Functions (COMPLETED)
- [x] **Task 31.1:** Add support in the Lexer and Parser for function types (e.g. `(Int, Int) -> String`) and lambda literals (e.g. `{ x, y -> x + y }`).
- [x] **Task 31.2:** Update the TypeChecker to resolve lambda argument types and return types, implementing parameter type inference where possible.
- [x] **Task 31.3:** Implement scope capturing (closures) in the TypeChecker to detect variables captured from outer scopes.
- [x] **Task 31.4:** Update the C Transpiler to generate struct representations for closures (containing function pointers and captured environments) and handle invocation.

### Phase 32: Pattern Matching & `when` Expressions (COMPLETED)
- [x] **Task 32.1:** Add the `when` keyword to the Lexer and AST.
- [x] **Task 32.2:** Update the Parser to support pattern matching syntax (matching by value, type check via `is`, and default `else` branch).
- [x] **Task 32.3:** Implement smart-casting in the TypeChecker for matching branches (e.g. if matched via `is String`, treat variable as `String` in that branch).
- [x] **Task 32.4:** Transpile `when` expressions into clean C `switch` statements or chained `if-else` blocks in the C Transpiler.

### Phase 33: Interfaces & Abstract Classes (OBSOLETE — SUPERSEDED BY PHASE 41)
> **Nota:** Esta fase nunca será implementada. O modelo de herança/abstração foi substituído pelo sistema de composição (`contract` + `skill`) definido na Phase 41 e no ADR 25.
- [ ] ~~**Task 33.1:** Add the `interface` and `abstract` keywords to the Lexer and Parser.~~
- [ ] ~~**Task 33.2:** Update AST declarations to support abstract methods (methods without a body) and interface inheritance.~~
- [ ] ~~**Task 33.3:** Implement semantic validation in the TypeChecker: verify that non-abstract classes implement all inherited interface/abstract methods.~~
- [ ] ~~**Task 33.4:** Update the C Transpiler to generate virtual tables (vtables) for interfaces, enabling runtime dynamic dispatch.~~

### Phase 34: Extension Functions (COMPLETED)
- [x] **Task 34.1:** Add support in the Parser and AST for declaring extension functions (e.g., `fun String.lastChar(): String`).
- [x] **Task 34.2:** Resolve extension methods in the TypeChecker statically, registering `this` in scope and binding to receiver type.
- [x] **Task 34.3:** Desugar extension function calls (e.g., `str.lastChar()`) to static function calls with receiver as first argument in LLVM backend.

### Phase 35: Standard Library HTTP & Networking (`std.http` & `std.net`) (COMPLETED)
- [x] **Task 35.1:** Design `std.net` defining Socket and TCP abstractions using POSIX socket FFI bindings.
- [x] **Task 35.2:** Implement `std.http.Client` binding to C `libcurl` to support standard HTTP methods (GET, POST) and return `std.http.Response`.
- [x] **Task 35.3:** Implement `std.http.Server` utilizing `libuv` or lightweight non-blocking sockets with custom C wrappers for event dispatching.
- [x] **Task 35.4:** Write integration tests and sample scripts verifying basic HTTP requests and responses.

### Phase 36: Concorrência Estruturada — Fibras + Tasks (UNIFIED — merged former Phase 36 + Phase 50) (COMPLETED — SUPERSEDED BY PHASES 51/68)
> **Nota (2026-08):** o runtime de **fibras** (`fiber.c`/`fiber.h`) foi substituído pelo neco
> (Phase 51) e este por **coroutines stackless** (Phase 68). `task {}`/`await()` hoje são state
> machines geradas pelo compilador, sem stack switching. Histórico mantido.
> **Nota:** O runtime de fibras foi implementado em **C** (`fiber.c`/`fiber.h`) em vez de Zig, integrando-se diretamente com o C transpilado. A passagem de ponteiros para `makecontext` no macOS arm64 exigiu o workaround de empacotar ponteiros 64-bit como dois argumentos `int`.

#### Camada 1 — Runtime de Fibras e Scheduler (C)
- [x] **Task 36.1:** Implementar runtime de fibras cooperativas em C via `makecontext`/`swapcontext`. Fiber stack de 64KB. Scheduler single-threaded com fila round-robin.
- [x] **Task 36.2:** Scheduler com `enqueue`/`dequeue` para fibers ready. Gestão de fiber finished com yield automático para `calling_fiber`.
- [x] **Task 36.3:** Primitivas `eiwa_fiber_yield()`, `eiwa_fiber_resume()`, `eiwa_task_init()`. Fiber entry via função auxiliar que executa o callback, marca `finished`, e cede controle.
- [x] **Verify:** Fibras executam e cedem corretamente sem bloqueio da thread.

#### Camada 2 — API `task { }` / `await()`
- [x] **Task 36.4:** `type Task<T>` declarado em `std/core.ei` com `Task<T>` tratado como GenericInstance no type checker. Codegen mapeia para `EiwaTask*` (heap-allocated via GC).
- [x] **Task 36.5:** `fun task<T>(block: () -> T): Task<T>` declarado. Type checker intercepta `task { }` como caso especial em `infer_call.zig` (linha 44), inferindo `Task<T>` diretamente.
  - ⚠️ **Dívida técnica:** Este caso especial deve ser substituído por monomorfização real (Generic method) quando disponível.
- [x] **Task 36.6:** Codegen no CTranspiler: `task { }` heap-allocates `EiwaTask` via GC e cria fiber; `.await()` loop com `while(!done) eiwa_fiber_resume`.
  - ⚠️ **Dívida técnica:** O special case no transpiler (`expression.zig:373`) e no type checker (`infer_call.zig:44`, `infer_member.zig`) devem ser removidos quando a monomorfização substituí-los.
- [x] **Task 36.7:** Structured concurrency básico — fibers tracking via `calling_fiber`; fiber pai automaticamente cede para a fibra que a resume.
- [x] **Verify:** `eiwa test samples/tests/task_test.ei` — todos os 8 testes passam (task simples, múltiplas tasks, nested, captura de escopo, tipos complexos).

#### Camada 3 — I/O Não-Bloqueante e std.http
- [ ] **Task 36.8:** Refatorar `std.net.Socket` para ser fiber-aware: operações de I/O que bloqueariam a thread agora yield a fibra e registram o fd no event loop.
- [ ] **Task 36.9:** Refatorar `std.http.Client` e `std.http.Server` para usar o socket não-bloqueante, eliminando a dependência de `libcurl` para operações concorrentes.
- [ ] **Task 36.10:** Atualizar `arest` (servidor HTTP de exemplo) para servir múltiplas conexões concorrentemente em uma única thread usando `task { }`.
- [ ] **Verify:** Servidor `arest` aceita N conexões simultâneas; `std.http.Client` faz requisições paralelas sem bloquear.

#### Evolução Futura (Execution Contexts)
- [ ] **Task 36.11 (Future):** Implementar Execution Contexts (estilo Crystal ADR 36/50) — schedulers concorrentes (1 thread), paralelos (N threads com work-stealing) e isolados (1 fiber = 1 thread OS). Por default, o scheduler permanece single-threaded concorrente. Como Crystal

### Phase 37: Default Parameters (COMPLETED)
- [x] **Task 37.1:** Update AST and Parser to support optional default initializers.
- [x] **Task 37.2:** Implement default parameter injection and validation in the Type Checker.
- [x] **Verify:** Call functions and instantiate classes (`Server()`) using default constructor properties.

### Phase 38: Companion Objects & Boundless Namespaces (COMPLETED)
- [x] **Task 38.1:** Update the Lexer and AST to support the companion `object` keyword both as a named block (`object File { ... }`) and an anonymous block (`object { ... }`).
- [x] **Task 38.2:** Implement Companion Binding in the Parser:
  - If an anonymous `object { ... }` immediately follows a `class Name`, bind the object's contents to the namespace `Name`.
  - If an anonymous `class (...) { ... }` immediately follows an `object Name`, bind the class definition and primary constructor to the namespace `Name`.
- [x] **Task 38.3:** Update the TypeChecker to merge both definitions into a single joint scope:
  - Methods and properties inside `class` belong to instances (implicitly injecting the `self` / `this` pointer).
  - Methods and properties inside `object` are static and bound to the type's static namespace (accessible directly via `Type.member`).
- [x] **Task 38.4:** Support Two-Pass Semantic Analysis to ensure compilation order independence (i.e., resolving `File(path)` inside `object File` even if the `class` definition appears later in the file).
- [x] **Task 38.5:** Update the CTranspiler to emit correct C symbols using static name mangling (e.g., `class File` methods transpile to `File_member(File* self)`, while `object File` methods transpile to static global functions like `File_member(...)` without instance pointer overhead).
- [x] **Verify:** Compile and run a hybrid `File` module where the static factory `File.read(path)` and the instance method `file.read()` coexist seamlessly.

### Phase 39: Standard Library Environment Configuration (`std.env`) (COMPLETED)
- [x] **Task 39.1:** Implement `std.env` using `std.fs.File` to read `.env` files or environment variables. `Env.load()`, `Env.get(key)`, `Env.set(key, value)`, `Env.unset(key)`, `Env.exists(key)`. If `path` is not provided, `Env.load()` should read `.env` in the current directory. If `Env.get()` is called without `Env.load()` being called first, `Env.load()` should be called automatically.
- [x] **Task 39.2:** Implement `Env.get(key, defaultValue: String): String`. If the key is not found, return the default value.
- [x] **Task 39.3:** Implement `Env.get(key, defaultValue: Int): Int`. If the key is not found, return the default value.
- [x] **Task 39.4:** Implement `Env.get(key, defaultValue: Bool): Bool`. If the key is not found, return the default value.
- [x] **Verify:** Compile and run a script that uses `Env.get()` to retrieve environment variables.

### Phase 40: Multi-Pass Compiler Architecture Refactoring (Crystal/Kotlin Style) (COMPLETED)
Refactor the Eiwa compiler from file-by-file recursive typechecking to a global, multi-pass type resolution architecture inspired by Crystal and Kotlin to natively support project-wide namespaces and circular dependencies.
- [x] **Task 40.1:** Refactor file resolution to support a global Parsing Pass. Scan all files in the dependency graph starting from the entry point (`main.ei`) and load their parsed ASTs into a shared registry, rather than recursively compiling imports on-the-fly.
- [x] **Task 40.2:** Implement Type and Signature Declaration Pass. Walk all parsed ASTs and populate a global symbol table with all class, object, and function types and signatures, leaving bodies/initializers un-typechecked.
- [x] **Task 40.3:** Implement Semantic Body Validation Pass. Typecheck function bodies, method definitions, and initializers using the populated global symbol table. Resolves circular imports and cross-file type dependencies natively.
- [x] **Task 40.4:** Deduplicate Transpiler Output. Update `CTranspiler` to leverage the global registry, ensuring each standard library module is transpiled exactly once without duplicate C definitions.
- [x] **Verify:** Run a test verifying circular dependencies between user types (e.g. `CircularUser` referencing `CircularGroup` and vice-versa in `samples/tests/circular_dependency_test.ei`) compiles and executes successfully.

### Phase 41: Composition-Based Type System — `type`, `contract` & `skill` (COMPLETED)
Replace implementation inheritance entirely with the composition model defined in ADR 25: `type` owns state, `contract` defines behavioral APIs, `skill` provides reusable implementation, `object` remains the singleton, `enum` unchanged. **Hard break:** `class`, `open`, `abstract` and inheritance syntax are removed.
- [x] **Task 41.1:** Add `type`, `contract`, `skill`, `implement` tokens and AST nodes with header clauses `:` (contract implementation/requirement) and `+` (skill composition). Remove `class`, `open`, `abstract`, `override` from the Lexer/Parser.
- [x] **Task 41.2:** Parse declaration headers: `type Name(params) : C1, C2 + S1, S2 { ... }`; `contract` bodies restricted to bodyless method signatures; `skill` headers with required contracts.
- [x] **Task 41.3:** TypeChecker contract rules: contracts hold no state/constructors/bodies and cannot be instantiated; implementing types must provide every contract method with the `implement` keyword (`override` is removed with `class`).
- [x] **Task 41.4:** TypeChecker skill rules: skills hold no state/constructors and cannot be instantiated; required contracts (`:`) are *not* implemented — method calls inside a skill resolve against its required contracts.
- [x] **Task 41.5:** Composition validation: a `type` composing `+ Skill` must implement every contract the skill requires, with the exact error `Skill 'Shadow' requires contract 'Drawable'. Type 'Button' does not implement it.`
- [x] **Task 41.6:** Skill conflict resolution: duplicate members across composed skills produce an ambiguity error until the type disambiguates with `implement` and a qualified call (`MouseInput.click()`).
- [x] **Task 41.7:** Replace the `Exception` base class with the `Throwable` contract: `throw`/`catch` accept any type implementing `Throwable`; update `when`/`is` checks to use contract conformance instead of hierarchy.
- [x] **Task 41.8:** Enforce singleton `object` semantics under the new model (direct member access, instantiation forbidden).
- [x] **Task 41.9:** C Transpiler lowering: `type` → struct + methods, `object` → global instance, skill methods → functions on the consuming type, contract-typed values → fat pointers (data + vtable) with dynamic dispatch. Remove struct-embedding inheritance emission.
- [x] **Task 41.10:** Migrate `src/std/*.ei`, samples and tests off `class`/inheritance; delete all inheritance machinery from the TypeChecker.
- [x] **Verify:** Every example in the composition spec (valid and invalid) behaves as specified; full test suite passes with no inheritance code remaining.

> **Known trade-offs (accepted):** skill methods are cloned per consuming type (C++ template-style code duplication in exchange for zero-cost static dispatch); contract-typed values are erased to `void*` in C (the TypeChecker is the only type-safety layer for dynamic dispatch). Follow-ups live in Phases 42–44.

### Phase 42: Null Safety on Contract Receivers (COMPLETED)
Contract-typed receivers are erased to `void*` and dispatch dynamically through `eiwa_find_vtable`. The safe-call path (`?.`) emits a null check wrapper for contract method calls, enabling safe calls (`?.`), non-null assertions (`!!`), and elvis operations (`?:`) on nullable contract receivers (`Drawable?`) without segfaults.
- [x] **Task 42.1:** Emit the null short-circuit (`(obj) == 0 ? 0 : dispatch`) for `?.` calls on contract-typed receivers in the C Transpiler (`expression.zig` contract dispatch branch).
- [x] **Task 42.2:** Validate nullable contract types end-to-end: `val d: Drawable? = null`, `d?.draw()`, `d ?: fallback`, and `!!` assertions on contracts.
- [x] **Task 42.3:** TypeChecker: reject non-safe member access on nullable contract receivers with the standard null-safety error.
- [x] **Verify:** Tests covering `null` contract references using `?.`, `?:` and `!!` pass without crashes (`samples/tests/contract_null_safety_test.ei`).

### Phase 43: Heterogeneous Contract Collections (`List<Drawable>`) (PENDING / LATER)
ADR 25 envisioned heterogeneous collections of contracts (e.g. `List<Drawable>`), but the monomorphizer generates concrete C containers and contract type erasure (`void*`) is not propagated into generic instantiations (element arrays would degrade to invalid `void` element types).
- [ ] **Task 43.1:** Propagate contract erasure into `getCTypeStr` consumers inside monomorphized collections: a `List<Drawable>` must generate its storage as `void*` elements (named e.g. `EiwaArray_voidPtr`) instead of an invalid `void` element type.
- [ ] **Task 43.2:** TypeChecker: allow contract types as generic arguments (`List<Drawable>`, `Map<String, Throwable>`) and ensure method returns/params inside the monomorphized collection keep the contract static type (so returned elements dispatch dynamically).
- [ ] **Task 43.3:** Transpiler: contract dispatch when the receiver expression is a collection element access (e.g. `shapes[0].draw()`).
- [ ] **Verify:** Test that stores `Circle` and `Square` in one `List<Shape>` and dynamically dispatches a method per element.

### Phase 44: Composition Test Coverage Hardening (PENDING)
The composition model (Phase 41) currently has only 5 dedicated tests (`composition_test.ei`). Several interaction paths are unverified.
- [ ] **Task 44.1:** Tests for contracts as function parameters and return types (`fun renderAll(items: List<Drawable>)` without Phase 43, or `fun max(a, b): Drawable` style single-value flows).
- [ ] **Task 44.2:** Cross-module composition: contracts and skills declared in one module, composed in another (including `std`-level contracts beyond `Throwable`).
- [ ] **Task 44.3:** Skills requiring multiple contracts (`skill S : A, B`) and types composing multiple skills with multiple requirements.
- [ ] **Task 44.4:** Negative tests as runnable fixtures: contract with state, contract instantiation, skill instantiation, missing `implement`, unresolved ambiguity, wrong signature/return type.
- [ ] **Task 44.5:** Improve ambiguity error to list all conflicting skills when 3+ collide.
- [ ] **Verify:** New tests pass; negative fixtures fail with the exact expected diagnostics.

### Phase 45: Serialization — `Serializable` Contract + JSON/YAML Skills (COMPLETED)
Compile-time serialization without runtime reflection (ADR 27): the compiler generates `serdeFields(): List<SerdeField>` per `type` marked `: Serializable`; formats are pure-Eiwa skills (`+ Json`, `+ Yaml`) in a new `std.serde` module that walk the field list. Serialization only; deserialization is a future phase.
- [x] **Task 45.1:** Create `src/std/serde.ei`: `contract Serializable`, `SerdeField`, `contract SerdeValue` + std boxes (`IntValue`, `FloatValue`, `BoolValue`, `StringValue`, `ObjectValue`, `ListValue`), and skills `Json`/`Yaml` with `toJson()`/`toYaml()` written 100% in Eiwa.
- [x] **Task 45.2:** TypeChecker: accept the marker contract and resolve the generated `serdeFields()` signature; treat a user-provided `implement fun serdeFields()` as an override of the generated body.
- [x] **Task 45.3:** Compiler codegen: for every `type` implementing `Serializable`, emit the `serdeFields()` body including only serializable fields — primitives, nested `Serializable` types (recursive via `ObjectValue`) and `List<T>` of serializable `T` (via `ListValue`); silently skip all other fields.
- [x] **Task 45.4:** Samples: `samples/serialization_sample.ei` (nested objects, lists, skipped fields) and `samples/tests/serialization_test.ei` covering JSON and YAML output.
- [x] **Verify:** Full suite passes (`zig build`, `zig build test`, `eiwa test samples/tests`); sample output matches expected JSON/YAML.

### Phase 46: General Union Types & Multi-Type Collections (COMPLETED)
General Union types (e.g., `String | Int` or `T1 | T2`) across variable declarations, function parameters, and generic collections like `Map<String, String | Int>`.
- [x] **Task 46.1:** Update Parser (`core_parseType`) to support general Union types (`Type1 | Type2 | ...`) in type annotations and generic type arguments.
- [x] **Task 46.2:** Update TypeChecker (`core_resolveTypeRef` and `core_isCompatible`) to resolve general Union types and perform subtyping checks across union variants.
- [x] **Task 46.3:** Update C Transpiler (`getCTypeStr`) to represent general non-null unions as `void*` with primitive autoboxing/unboxing.
- [x] **Task 46.4:** Support multi-type generic collections such as `Map<String, String | Int>` and `MutableMap<String, String | Int>`.
- [x] **Task 46.5:** Update documentation (`docs/roadmap.md`, `docs/decisions.md`, `docs/language_tour.md`) and add samples (`samples/union_sample.ei`) and tests (`samples/tests/union_test.ei`).

### Phase 47: Core System Contracts & Fundamental Skill Derivation (`Stringable`, `Hashable`, `Equatable`, `Echoable`) (COMPLETED)
Establish a unified language-wide contract hierarchy and automatic skill derivation for all Eiwa types (`type`, `object`, and primitives `Int`, `Bool`, `String`).
- [x] **Task 47.1:** Declare core contracts (`contract Stringable`, `contract Equatable`, `contract Hashable`) and core skills (`skill Echoable`) in `src/std/core.ei`.
- [x] **Task 47.2:** Update TypeChecker to automatically inject core contracts (`Stringable`, `Hashable`, `Equatable`) into the implicit contract implementations of every user-declared `type` and `object`.
- [x] **Task 47.3:** Synthesize missing default method implementations (`toString()`, `equals()`, `hashCode()`) in the TypeChecker for types that do not explicitly provide custom implementations, skipping closure/function properties (`is_function`).
- [x] **Task 47.4:** Declare primitive types (`Int`, `Bool`, `String`, `Pointer`) in `src/std/core.ei` as implementers of `Stringable`, `Hashable`, and `Equatable`.
- [x] **Task 47.5:** Refactor compiler dynamic dispatch and C Transpiler to use contract vtables for `Stringable.toString()` and `Hashable.hashCode()` calls across Union types (`String | Int`) and erased generics (`void*`), with C runtime helpers (`eiwa_to_string`, `eiwa_hash_code`).
- [x] **Verify:** Compile and run test suites (`core_contracts_test.ei`) verifying polymorphic `.toString()` calls, generic `Stringable` parameters, and contract-based dynamic dispatch on custom types, primitives, and union types.

### Phase 48: Standard Library Logging (`std.log`) (COMPLETED)
Design and implement the native logging package `std.log` (`src/std/log.ei`) supporting lazy evaluation via lambdas, ANSI colored console output, Throwable exception logging, and skill-based formatters (`skill TextFormatter`, `skill JsonFormatter`).
- [x] **Task 48.1:** Implement `src/std/log.ei` defining `LogLevel`, `contract LogFormatter`, `skill TextFormatter`, `skill JsonFormatter`, `type Logger`, and static facade `object Log`.
- [x] **Task 48.2:** Implement lazy message evaluation via lambda receivers (`Log.info { ... }`), preventing string building when log level is filtered out.
- [x] **Task 48.3:** Implement `Throwable` exception parameters on `warn` and `error` overloads.
- [x] **Task 48.4:** Implement ANSI color output for `TextFormatter` console logging and structured JSON formatting via `JsonFormatter`.
- [x] **Task 48.5:** Implement unit test suite `samples/tests/log_test.ei`, demonstration sample `samples/log_sample.ei`, and integrate `std.log` into `samples/arest/arest.ei`.
- [x] **Verify:** Execute test suite `eiwa test samples/tests/log_test.ei`, verify sample `eiwa run samples/log_sample.ei`, and run `zig build test`.

### Phase 49: First-Class Enum Types & `std.log` Enum Refactoring (COMPLETED)
Introduce native `enum` declarations in the language (`enum LogLevel { TRACE, DEBUG, INFO, WARN, ERROR, OFF }`) with auto-generated ordinal and string representations, and refactor `std.log` (`src/std/log.ei`) to use `LogLevel` enum instead of integer constants.
- [x] **Task 49.1:** Lexer & Parser: Add `kw_enum` keyword and parse `enum Name { Variant1, Variant2, ... }` declarations into AST `enum_decl`.
- [x] **Task 49.2:** TypeChecker: Register `enum` types with variant values, implicit `ordinal: Int`, `name: String`, `values(): List<EnumType>`, `Stringable`, `Equatable`, `Hashable`.
- [x] **Task 49.3:** C Transpiler: Transpile enum declarations to static C enum structs and integer value descriptors.
- [x] **Task 49.4:** Refactor `src/std/log.ei`: Replace `object LogLevel` with native `enum LogLevel`, updating `LogFormatter`, `TextFormatter`, `JsonFormatter`, `Logger`, and `Log` facade to operate on `LogLevel` enum variants instead of raw `Int`s.
- [x] **Task 49.5:** Update samples and tests (`log_sample.ei`, `log_test.ei`, `arest.ei`, `enum_sample.ei`, `enum_test.ei`) to use `LogLevel` enum variants (e.g., `LogLevel.DEBUG`, `LogLevel.INFO`).

### Phase 50: Monomorfização Real (Generic Method & Generic Functions) (COMPLETED)
> **Nota:** Esta fase implementa o suporte a monomorfização real de funções e métodos genéricos, que é uma dívida técnica herdada da Fase 36 (special case `task { }`).

#### Etapa 0 — Type Params em `contract` e `skill` (COMPLETED)
- [x] **Task 50.0.1:** Parser: `contract Awaitable<T>` e `skill Foo<T>` — `<T>` opcional após o nome
- [x] **Task 50.0.2:** AST: campo `generic_params` em `contract_decl` e `skill_decl`
- [x] **Task 50.0.3:** Type checker: registro de contracts/skills genéricos em `local_symbols`, early return no corpo
- [x] **Task 50.0.4:** Resolução de type params em constraints (`skill Foo : Awaitable<T>`)
- [x] **Verify:** Contract/skill com type param parseiam e registram corretamente

#### Etapa 1 — Monomorfização (COMPLETED)
- [x] **Task 50.1.1:** Mecanismo de clonagem de AST com substituição de type params (`cloneNode`, `cloneTypeRef`)
- [x] **Task 50.1.5:** Tipos genéricos (`type Task<T>`) monomorfizados via `monomorphizeClass`
- [x] **Foundation fixes:** `String` como built-in em `resolveTypeRef`; `String ↔ Custom(String)` em `isCompatible`; transpiler mapeia `Custom(String)` → `core_String*`; fix mangling de métodos de String durante validação
- [x] **Task 50.1.2:** Trigger no type checker: `inferCall` clona e type-check **funções** genéricas monomorfizadas (explicit + inferred type args; free functions + methods)
- [x] **Task 50.1.3:** Transpiler: gera função C separada por instância (nome mangled com type args, ex: `generic_methods_test_Util_wrap_Int`)
- [x] **Task 50.1.4:** Cache de instâncias via `monomorphized_nodes` + `functions_ast` para evitar duplicação
- [x] **Verify:** `zig build && ./zig-out/bin/eiwa test` (128 testes) passa; funções genéricas com `T` funcionam; métodos genéricos com type args funcionam

### Phase 51: Refatoração de `Task<T>` (Corotinas 100% em Eiwa) (DONE — SUPERSEDED BY PHASE 68)
> **Nota (2026-08):** esta fase levou o `Task<T>` ao modelo **neco (stackful)**. A **Phase 68**
> (coroutines stackless) **substitui o neco**: o `@MainWrapper`/`lib Neco` são removidos e o runtime
> de corrotinas vira state machine gerada pelo compilador + Scheduler em Eiwa puro. Histórico mantido.
> **Dependência:** Monomorfização Real (Fase 50) concluída ✅.
>
> **Nota:** Plano detalhado em `docs/plano_mono_task.md`. O destino final é `Task<T>` 100% em Eiwa via `contract + skill + lib {}` (neco — https://github.com/tidwall/neco), removendo todos os casos especiais (special cases) do compilador.
>
> **Ordem de execução:** Etapa 1 (Remover Special Cases) → Etapa 2 (Arquitetura Final).

#### Etapa 1 — Remover Special Cases de `Task<T>`
- [x] **Task 51.1.1:** `fun task<T>` em std/core.ei usa monomorfização em vez de special case
- [x] **Task 51.1.2:** Construtor `Task<T>` usa `lib {}` (neco) em vez de C inline `({ })`
- [x] **Task 51.1.3:** Remover special case `task()` em `infer_call.zig:44`
- [x] **Task 51.1.4:** Remover special case `.await()` em `infer_member.zig`
- [x] **Task 51.1.5:** Remover special case `Task` codegen em `expression.zig:373`
- [x] **Task 51.1.6:** Remover special case `.await()` codegen em `expression.zig:481`
- [x] **Task 51.1.7:** Remover special case `cType("Task")` em `core.zig:55`
- [x] **Task 51.1.8:** Remover `src/runtime/fiber.c` e `src/runtime/fiber.h` (substituído por neco)
- [x] **Verify:** `zig build && ./zig-out/bin/eiwa test` passa; `task_test.ei` passa sem special cases

#### Etapa 2 — Arquitetura Final: Contract + neco
- [x] **Task 51.2.1:** `contract Awaitable<T>` em `std/core.ei`
- [x] ~~**Task 51.2.2:** `skill TaskNeco : Awaitable<T>` com `await()` via neco~~ (ver divergência acima: `await()` ficou em `type Task<T>`)
- [x] **Task 51.2.3:** `lib Neco` binding para neco em `src/runtime/third_party/neco/` (+ `neco/neco_wrapper.c`, referenciado direto pelo `@Header` do `lib Neco`: trampolim de closure, macro `main` própria, cola Boehm GC ↔ stacks de corotina; patch `EIWA PATCH` no `neco.c` para rotear alocação de stacks pelo env allocator)
- [x] **Task 51.2.4:** `type Task<T>(var id: Int, var done: Bool, var result: T?, val block: () -> T) : Awaitable<T>`
- [x] **Task 51.2.5:** `fun task<T>(block)` factory retorna `Task<T>` e inicia a corotina via `Neco.start`
- [x] **Verify:** `zig build && ./zig-out/bin/eiwa test` — suite completa passa (132 testes); zero hacks no compilador

### Phase 52: Captura de `var` por referência em lambdas (boxed captures) (COMPLETED)
 **Motivação:** toda captura de variável por lambda era **por valor**. Mutar uma `var`
 capturada dentro da lambda não propagava para o escopo externo — quebrava o padrão
 fire-and-forget de tasks (ex: sinalizar conclusão, acumular resultado).

 **Causa raiz encontrada (2026-07-26):** a detecção de captura existia apenas no caminho
 de **leitura** (`inferIdentifier`). Uma `var` capturada **exclusivamente por atribuição**
 (ex: `{ flag = true }`) nunca passava por esse caminho, então `is_boxed` não era setado
 e o transpiler emitia cópia por valor no env struct. Resolução: espelhar a detecção de
 captura em `inferAssignment` (`infer_expr.zig`) — ADR 39.

 **Tarefas:**
 - [x] **Task 52.1:** Diagnosticar por que `is_boxed` não é setado → `inferAssignment` não tinha detecção de captura (só `inferIdentifier`).
 - [x] **Task 52.2:** Checker marca como boxed toda `var` mutável atribuída dentro de lambda (cruzando `is_function_boundary`), incluindo corpos de `task {}`.
 - [x] **Task 52.3:** Transpiler emite decl boxed, leituras/escritas via `->value` e capture por ponteiro (caminho já existente, agora exercitado).
 - [x] **Task 52.4:** `val` (imutável) NÃO boxed — cópia por valor preservada.
 - [x] **Task 52.5:** `task {}`: mutação de `var` capturada visível após `await()` — teste "task without return value should complete" passa.
 - [x] **Verify:** novos testes em `closure_capture_test.ei` (4 casos) e `task_test.ei`; suite completa verde (147 testes).

### Phase 53: Driver PostgreSQL — `std.db` + `std.postgres` (COMPLETED)
> **Dependência:** Phase 51 (neco) concluída ✅.
>
> **Referência:** Plano completo em [`docs/plan_pglib.md`](plan_pglib.md).
>
> **Filosofia:** 100% Eiwa — a única camada C é o glue mínimo em `neco_wrapper` (`waitReadable`/`waitWritable`) e um helper opcional em `libpq_wrapper` para conversão de params. Tudo o mais é `.ei` puro.

#### Etapa 0 — Pré-requisitos de Runtime
- [x] **Task 53.0.1:** Adicionar `eiwa_neco_wait_readable(fd)` e `eiwa_neco_wait_writable(fd)` ao `neco_wrapper.c` (padrão idêntico ao `eiwa_neco_sleep`).
- [x] **Task 53.0.2:** Declarar ambas as funções em `neco_wrapper.h`.
- [x] **Task 53.0.3:** Expor `Neco.waitReadable(fd: Int)` e `Neco.waitWritable(fd: Int)` no `lib Neco` em `src/std/core.ei`.
- [x] **Verify:** `zig build` compila sem erros; os bindings aparecem no objeto C.

#### Etapa 1 — Contracts `std.db`
- [x] **Task 53.1.1:** Criar `src/std/db.ei` com `contract Database`, `contract Connection`, `contract Statement`, `contract Result`, `contract Row`, `contract Transaction`.
- [x] **Task 53.1.2:** `contract Connection` usa `params: List<String>` (varargs postergado para fase futura).
- [x] **Task 53.1.3:** `contract Result` expõe `val rowsAffected: Int` e iteração via `for row in result`.
- [x] **Task 53.1.4:** Criar `src/std/db_error.ei` com `type DbError(val message: String) : Throwable`.
- [x] **Verify:** `zig build` com imports de `std.db` funciona; contratos reconhecidos pelo type checker.

#### Etapa 2 — Binding Nativo `lib NativePg`
- [x] **Task 53.2.1:** Criar `src/runtime/third_party/libpq/libpq_wrapper.h` com helper `eiwa_pq_exec_params` (converte `EiwaArray*` de `String` para `char**` antes de chamar `PQexecParams`).
- [x] **Task 53.2.2:** Criar `src/postgres/native.ei` com `lib NativePg { @Link("pq") @Header("<libpq-fe.h>") }` expondo: `PQconnectdb`, `PQfinish`, `PQsendQuery`, `PQconsumeInput`, `PQisBusy`, `PQgetResult`, `PQclear`, `PQresultStatus`, `PQntuples`, `PQnfields`, `PQfname`, `PQgetvalue`, `PQsocket`, `PQerrorMessage`, `PQexec`, `eiwa_pq_exec_params`.
- [x] **Verify:** `zig build` linka contra `libpq`; funções nativas acessíveis.

#### Etapa 3 — Implementação `postgres/`
- [x] **Task 53.3.1:** `src/postgres/row.ei` — `type PgRow(val result: OpaquePointer, val rowIdx: Int, val nfields: Int) : Row` com `int()`, `string()`, `bool()`, `double()`.
- [x] **Task 53.3.2:** `src/postgres/result.ei` — `type PgResult(val rows: List<PgRow>, val rowsAffected: Int) : Result`. Após construção, chama `PQclear()` imediatamente (eager — dados já em memória Eiwa).
- [x] **Task 53.3.3:** `src/postgres/statement.ei` — `type PgStatement(val conn: OpaquePointer, val name: String) : Statement` com `query(params)` e `execute(params)`.
- [x] **Task 53.3.4:** `src/postgres/connection.ei` — `type PgConnection(val conn: OpaquePointer) : Connection`. O loop async: `PQsendQuery → PQsocket → Neco.waitReadable(fd) → PQconsumeInput → PQgetResult`.
- [x] **Task 53.3.5:** `src/postgres/transaction.ei` — `type PgTransaction(val conn: Connection)` com `BEGIN`/`COMMIT`/`ROLLBACK` (rollback automático em exceção).
- [x] **Task 53.3.6:** `src/postgres/postgres.ei` — entry point: `fun driver(): Database`.
- [x] **Verify:** `zig build`; `eiwa run samples/pg_sample.ei` conecta e executa queries básicas.

#### Etapa 4 — Testes e Samples
- [x] **Task 53.4.1:** Executar `eiwa test samples/tests/postgres_test.ei` — todos os testes passam (requer PostgreSQL local com banco `eiwa_test`).
- [x] **Task 53.4.2:** Verificar `samples/pg_sample.ei` como demo completo (connect, query, prepared, transaction).
- [x] **Task 53.4.3:** Documentar variáveis de ambiente de conexão no header do sample.
- [x] **Verify:** Suite completa `eiwa test samples` verde (postgres_test é skip-safe se libpq não disponível).

### Phase 54: Argumentos Nomeados & Framework HTML (`samples/html/`) (COMPLETED)
> **Motivação:** Permitir a construção de DSLs HTML expressivas e legíveis no Eiwa com chamada de funções usando Argumentos Nomeados (`div(class = "container", id = "hero")`), combinando Receiver Lambdas (`HTMLBuilder.() -> Void`), `write("...")` para texto intercalado e higienização automática contra XSS.

#### Etapa 1 — Argumentos Nomeados no Compilador
- [x] **Task 54.1.1:** Adicionar nó `.named_arg` na união de dados de `ASTNode` em `src/core/ast.zig`.
- [x] **Task 54.1.2:** Atualizar o Parser (`src/frontend/parser/expression.zig`) para reconhecer `identificador = expressao` dentro da lista de argumentos de chamadas.
- [x] **Task 54.1.3:** Atualizar o Type Checker (`src/core/type_checker/infer_call.zig`) para associar parâmetros nomeados aos nomes de parâmetros definidos na função, preenchendo valores padrão unsupplied.
- [x] **Task 54.1.4:** Atualizar o C Transpiler (`src/backend/c_transpiler/expression.zig`) para emitir o código C correspondente dos argumentos nomeados na ordem correta de declaração dos parâmetros.
- [x] **Verify:** Testes unitários do compilador `zig build test` e suite nativa `samples/tests/html_test.ei` (100% PASS).

#### Etapa 2 — Framework HTML em `samples/html/`
- [x] **Task 54.2.1:** Criar `samples/html/html.ei` com os builders `HTMLBuilder`, `HeadBuilder`, `BodyBuilder`.
- [x] **Task 54.2.2:** Suporte a `write("...")` para escrita de nós de texto intercalados com sub-tags.
- [x] **Task 54.2.3:** Suporte a parâmetro de texto direto em tags simples (`h1("Título")`, `p("Texto")`).
- [x] **Task 54.2.4:** Suporte a Void Tags (auto-fechadas) como `img`, `input`, `meta`, `link`, `br`, `hr`.
- [x] **Task 54.2.5:** Sanitização e Escape XSS automático para textos e valores de atributos.
- [x] **Task 54.2.6:** Criar `samples/html/main.ei` com o exemplo completo de uso.
- [x] **Verify:** Executar `./zig-out/bin/eiwa run samples/html/main.ei` e testar a saída HTML gerada (100% funcional).

### Phase 55: Identificadores Únicos — `std.uuid` + `std.ulid` + `contract Identifier` (COMPLETED)
> **Motivação:** Fornecer identificadores únicos nativos de alta performance e seguros para bancos de dados, APIs e modelos de domínio.
>
> **Recursos:**
> - `contract Identifier`: Contrato base para IDs (`toString()`, `toBytes()`).
> - `type Uuid`: Geração UUID v7 (Time-ordered por padrão), UUID v4 (aleatório) e parsing/validação de strings formato RFC.
> - `type Ulid`: Geração ULID (128-bit: timestamp + entropia aleatória em Crockford Base32), decoding/encoding e extração de timestamp Unix.
> - Entropy CSPRNG nativa via `eiwa_random_bytes` e timestamp de milissegundos de 64 bits via `eiwa_now_millis`.

- [x] **Task 55.1:** Helpers C de entropia `eiwa_random_bytes` e tempo de milissegundos `eiwa_now_millis` em `src/backend/c_transpiler/eiwa_runtime.h`.
- [x] **Task 55.2:** Bindings em `lib NativeMemory` em `src/std/core.ei` + mapeamento de `Int` para `int64_t` no transpiler C.
- [x] **Task 55.3:** Módulo `src/std/uuid.ei` com `contract Identifier`, `type Uuid` e `object Uuid`.
- [x] **Task 55.4:** Módulo `src/std/ulid.ei` com `type Ulid`, `object Ulid` e algoritmo Crockford Base32.
- [x] **Task 55.5:** Registro dos pacotes `std.uuid` e `std.ulid` no compilador (`src/core/type_checker/infer_decl.zig`).
- [x] **Verify:** Suite de testes `samples/tests/id_test.ei` 100% PASS; suite nativa completa `eiwa test` verde.

### Phase 56: Suporte ao Tipo `Double` (64-bit IEEE 754) (COMPLETED)
> **Motivação:** Fornecer suporte nativo a números de ponto flutuante de dupla precisão (`double` em C) em Eiwa, permitindo literais decimais (ex: `3.14159`), operações aritméticas completas, conversões numéricas e integração com bibliotecas da Standard Library (`std.serde`, `std.json`, `std.yaml`, `std.db`, `std.math`). O tipo `Float` (32-bit) fica diferido para uma fase futura.

#### Etapa 1 — Lexer e AST
- [x] **Task 56.1.1:** Atualizar Lexer (`src/frontend/lexer.zig`) para reconhecer números com ponto decimal (ex: `123.456`) e emitir token `double_literal`.
- [x] **Task 56.1.2:** Adicionar tipo primitivo `Double` em `src/core/type_system.zig` e no AST (`src/core/ast.zig`).

#### Etapa 2 — Type Checker & Semântica
- [x] **Task 56.2.1:** Atualizar o Type Checker (`src/core/type_checker/`) para inferir literais decimais como `Double`.
- [x] **Task 56.2.2:** Suporte a operadores aritméticos (`+`, `-`, `*`, `/`, comparadores) para `Double`, e coerção/promoção com `Int`.
- [x] **Task 56.2.3:** Adicionar métodos de conversão `.toDouble()`, `.toInt()` e `.toString()` para os tipos `Double` e `Int`.

#### Etapa 3 — C Transpiler & Runtime & Standard Library
- [x] **Task 56.3.1:** Mapear `Double` para o tipo nativo C `double` em `src/backend/c_transpiler/`.
- [x] **Task 56.3.2:** Adicionar helper de formatação `sprintfDouble` e helpers inline C `eiwa_double_to_int` e `eiwa_int_to_double` em `eiwa_runtime.h` e `std.core`.
- [x] **Task 56.3.3:** Adicionar suporte a `SerdeDouble` e `SerdeDoubleList` em `std.serde`, `std.json` e `std.yaml`.
- [x] **Task 56.3.4:** Adicionar suporte a `double(name)` em `contract Row` em `std.db` e `Double` em `Math` (`std.math`).

#### Etapa 4 — Testes & Validação
- [x] **Task 56.4.1:** Criar suite de testes nativa `samples/tests/double_test.ei` validando literais, precisão matemática, comparadores, conversões e funções de `Math`.
- [x] **Task 56.4.2:** Executar `zig build test` e `eiwa test` para garantir regressão zero.

### Phase 57: Tipo `Float` (32-bit IEEE 754) & Sufixo de Literal `f` (FUTURE / POSTPONED)
> **Motivação:** Adicionar o tipo de precisão simples (32-bit `float` em C) com literais como `3.14f` para interoperação de baixa nível (FFI), buffers compactos e performance em gráficos/vetores.

### Phase 58: Módulo Monetário e Financeiro — `std.money` + Fowler Allocation Engine (COMPLETED)
> **Motivação:** Prover um modelo financeiro seguro e moderno contra erros binários de ponto flutuante IEEE 754, alinhado ao Money Pattern de Martin Fowler e com taxa de alocação exata sem perda de centavos em rateios de parcelas ou impostos.
>
> **Recursos:**
> - `type Currency(val code: String, val symbol: String, val decimals: Int)` com objetos pré-definidos (`Currencies.BRL`, `USD`, `EUR`, `JPY`, `GBP`).
> - `type Money(val cents: Int, val currency: Currency)` baseado em menor unidade não-fracionada (*Minor Units / Centavos*).
> - Sobrecarga de operadores (`+`, `-`, `*`, `==`) com checagem estrita de integridade de moeda (dispara exceção ao somar `BRL` + `USD`).
> - Métodos `.allocate(ratios: List<Int>)` e `.split(parts: Int)` para distribuição ponderada com alocação sequencial de centavos remanescentes (*remainder cents*).
> - Suporte a sobrecarga de operadores estendida no compilador (`*` para `.times` e `/` para `.div` em tipos personalizados).

- [x] **Task 58.1:** Módulo `src/std/money.ei` com `Currency`, `Currencies`, `Money`, sobrecarga de operadores e engine `.allocate` / `.split`.
- [x] **Task 58.2:** Registro do pacote `std.money` em `src/core/type_checker/infer_decl.zig`.
- [x] **Task 58.3:** Suporte no TypeChecker (`src/core/type_checker/infer_expr.zig`) para desugar `.star` (`*`) em `.times` e `.slash` (`/`) em `.div` em tipos personalizados.
- [x] **Task 58.4:** Registro do ADR 45 em `docs/decisions.md` e atualização do guia da linguagem em `docs/language_tour.md`.
- [x] **Verify:** Sample `samples/money_sample.ei` e suíte de testes nativa `samples/tests/money_test.ei` 100% PASS.

---

### Phase 59: Package Manager — `eiwa` CLI + `eiwac` backend (IN PROGRESS)
> **Motivação:** Unificar a experiência do desenvolvedor em um único CLI (`eiwa`) para projetos e dependências, com o compilador renomeado para `eiwac` e usado apenas como backend. Spec completa em [docs/plan_package_manager.md](plan_package_manager.md).
>
> **Recursos:**
> - Binário do compilador renomeado para `eiwac` (`zig build` instala em `bin/eiwac`).
> - CLI `eiwa` escrito 100% em Eiwa (`cli/src/main.ei`), compilado com `eiwac build -o bin/eiwa`.
> - Projetos com manifesto `eiwa.yaml` (`name`, `version`, `output`, `dependencies`) e entry point fixo `src/main.ei`.
> - Dependências git (`github:` + `branch`/`tag`/`commit`) clonadas em `~/.eiwa/repository/<nome>/<commit>` e repassadas ao compilador como `--module-path`.
> - Compilador: novos flags `-o <nome>` e `--module-path <dir>`; argv exposto ao programa (`eiwa_args_count`/`eiwa_args_get`); includes e `@Source`/`@Include` resolvidos por caminho absoluto independente do cwd; `run` repassa argumentos extras ao programa.
> - Bibliotecas extraídas para repos próprios: `eiwa-lang/html`, `eiwa-lang/arest`, `eiwa-lang/postgres`.

- [x] **Task 59.1:** Renomear binário para `eiwac` e instalar em `bin/` via `zig build`.
- [x] **Task 59.2:** Flags `-o`, `--module-path`, `--help` no `eiwac`; repasse de args em `run`; paths independentes do cwd.
- [x] **Task 59.3:** Runtime expõe argc/argv (`eiwa_args_count`/`eiwa_args_get` em `eiwa_runtime.h`).
- [x] **Task 59.4:** CLI `eiwa` em Eiwa com `build`, `run`, `--help`, `project-dir` e resolução de dependências git (parser minimalista do manifesto, TODO para DTO).
- [x] **Task 59.5:** Extrair `samples/html`, `samples/arest`, `samples/postgres` para os repos `eiwa-lang/*` e consumi-los via `eiwa.yaml` em `samples/project/*`.
- [x] **Task 59.6:** Comando `test` no CLI (executa `test/` do projeto com dependências resolvidas).
- [x] **Task 59.6b:** Comandos `init`, `add`, `remove` no CLI (sources `github:`/`gitlab:`/URL git, flags `--branch|--tag|--commit`).
- [x] **Task 59.6d:** Comando `update` no CLI (re-resolve via `ls-remote`, atualiza `resolutions/` e `eiwa.freeze`).
- [x] **Task 59.6c:** Comando `freeze` no CLI + flag `--frozen` e prioridade do `eiwa.freeze` sobre `resolutions/`.
- [ ] **Task 59.7:** Resolução transitiva (MVS) entre dependências.
- ~~**Task 59.8:** Dependências de registry~~ — cancelada: não haverá registry próprio, apenas sources git (GitHub, GitLab, URL custom).

---

### Phase 60: Default Values Referencing Sibling Parameters (COMPLETED)
> **Motivação:** Suportar o padrão Kotlin de defaults que referenciam parâmetros anteriores do mesmo construtor/função (ex.: `type Dispatcher(val builder: ArestBuilder, val http: HttpDispatcher = HttpDispatcher(builder))`). Hoje o initializer é validado contra o escopo externo em `inferTypeDecl`/`inferFunDecl` (`src/core/type_checker/infer_decl.zig`), e os parâmetros irmãos só são registrados no `class_scope`/`fun_scope` **depois** do próprio default ser checado — a referência falha com `TypeError: Undeclared variable`.
>
> **Exemplo de erro (arest `src/dispatcher/dispatcher.ei`):**
> ```kotlin
> type Dispatcher(
>     val builder: ArestBuilder,
>     val http: HttpDispatcher = HttpDispatcher(builder),
>     val mcp: McpDispatcher = McpDispatcher(builder)
> ) {}
> ```
> ```
> Error in src/dispatcher/dispatcher.ei:9:48:
> REPORT_ERROR: TypeError: Undeclared variable 'builder'.
> ```

- [x] **Task 60.1:** Registrar os parâmetros anteriores no escopo antes de validar o initializer de cada parâmetro em `inferTypeDecl`.
- [x] **Task 60.2:** Mesma correção para defaults de funções em `inferFunDecl` (defaults inferidos contra o `fun_scope` com os parâmetros já definidos).
- [x] **Verify:** `type Dispatcher(val builder: ArestBuilder, val http: HttpDispatcher = HttpDispatcher(builder))` compila e executa; testar também `fun foo(a: Int, b: Int = a)`.

---

### Phase 61: Dynamic Dispatch de Contratos via Fat Pointers + Vtables (PRIORITÁRIA — desbloqueia Task 20.12)
> **Motivação:** O emissor LLVM não possui dispatch polimórfico real — apenas special cases (`toString`/`hashCode`), que falham em métodos arbitrários de contrato (ex.: `this.serdeFields()` de `Serializable`, usado por `List<T>: Serializable + Json`, quebrando `samples/arrays_and_loops.ei`). O backend C usa busca linear em descritores (`eiwa_find_vtable`), que escala mal. Decisão arquitetural em **ADR 47**: fat pointers à la Rust — valor de contract = par `(data_ptr, vtable_ptr)`, uma vtable global por par (tipo, contrato), dispatch O(1), smart casts trocam a vtable do par.
>
> **Escopo:** ambos os backends convergem para o mesmo modelo; os special cases do LLVM (`TODO(emitter): SPECIAL CASE`) são removidos à medida que o dispatch real cobre `Stringable`/`Hashable`/`Serializable`.

- [x] **Task 61.1:** Emitir vtables constantes globais por par (tipo concreto, contrato) no emissor LLVM (`LLVMConstStruct` de ponteiros de função, ordem = ordem dos métodos do contrato).
- [x] **Task 61.2:** Representação fat pointer: valores tipados como `contract` viram `{ptr data, ptr vtable}`; coerção automática concrete → contract nos pontos de passagem (args, retornos, atribuições, casts).
- [x] **Task 61.3:** Dispatch de chamada: `x.metodo()` com `x: Contract` = GEP slot na vtable + call indireto com `data` como receiver.
- [~] **Task 61.4 (parcial — REABRIR):** Smart casts `when (x) is Contrato/Tipo`. As vtables **reais** (61.1) existem, mas o `when (x) is <Contracto>` compara contra **marcadores vazios** `constant {} zeroinitializer` (`@serde_SerdeXxx_SerdeValue_vtable`), não contra as vtables de função reais. Consequência: valor de contract lido de campo (ex. `SerdeField.value`) carrega a vtable real, o `when` compara com o marcador vazio → desce até o branch default ou pendura (`collections_test` teste 12). Alinhar o `when is Contract` às vtables reais.
- [~] **Task 61.5 (NÃO CONCLUÍDA — reaberta):** Remover special cases de `toString`/`hashCode`/`replace` no LLVM emitter, roteando via vtable real de `Stringable`/`Hashable`. **Ainda há 6 `TODO(emitter): SPECIAL CASE`**; os helpers `emitToStringHelper`/`emitHashStringHelper`/`emitStrReplaceHelper` continuam presentes. `String.replace` foi redirecionado a `eiwa_str_replace` (fix AGO/2026) mas continua como special case, não via vtable.
  > **Verificação AGO/2026:** Trabalho estrutural de String (Task 64.11) e vtables de contratos implementados e validados no LLVM backend.
- [ ] **Task 61.6:** Migrar o backend C do modelo `eiwa_find_vtable` (busca linear) para fat pointers, convergindo os dois backends (ou manter C legado sem migração — decidir na execução).
- [x] **Task 61.7 (parcial):** `eiwac test --backend=llvm <file.ei>` agora funciona via Pass 4 (test runner JIT com `eiwa_test_N` + stub pass para símbolos sem body).
- [x] **Task 61.8:** Emissão de bodies de stdlib Eiwa (MutableList, MutableMap, MutableSet) no emissor LLVM para que `collections_test.ei` passe com `--backend=llvm`.
- [~] **Verify (NÃO ATENDIDO — reaberto):** `collections_test.ei` passa apenas os testes 1–11; o **teste 12 (serialize Map → JSON)** ainda falha/pendura. `composition_test` e a suíte de 23 arquivos têm falhas adicionais (ex. "Incorrect number of arguments passed to called function"). Não atende o critério de promoção.

---

### Phase 63: 100% LLVM Backend Parity (`passing_llvm` Test Suite) (COMPLETED — AUG 2026)

- [x] **Task 63.1:** Dynamic Vtable Method Dispatch Param Coercion (`expression.zig`): `call_expr` contract dynamic dispatch coerces Fat Pointer arguments (`LLVMStructTypeKind`), resolving bitcast parameter mismatches on indirect LLVM function calls.
- [x] **Task 63.2:** `when (x) is TargetType` Vtable Identity Search (`expression.zig`): scan global vtables by prefix fallback when static contract name is empty, enabling Fat Pointer dynamic `when` type checking.
- [x] **Task 63.3:** Unescape String Literals in LLVM Emitter (`expression.zig`): handle `\n`, `\t`, `\r`, `\b`, `\\`, `\"`, `\'` backslash escapes.
- [x] **Task 63.4:** Synthesized `equals()` Parameter and Type Checker AST Wiring (`infer_decl.zig`): resolved `equals` parameter and AST subject type handling.
- [x] **Verify 63:** `./bin/eiwac test --backend=llvm samples/tests/passing_llvm` achieves **100% PASS (0 FAIL)** across all test cases, while C backend retains 100% PASS on 150+ tests.

---

### Phase 64: Remaining LLVM Backend Parity (`failing_llvm` Test Suite) (COMPLETED)
> **Motivação:** Resolver as falhas e segfaults restantes no backend LLVM para os 11 arquivos de teste em `samples/tests/failing_llvm`, alcançando a paridade completa com o backend C.
>
> **Status final (AGO 2026):** `failing_llvm` **zerado** — todos os testes promovidos para `passing_llvm` (53 arquivos), guardrail 53/53 nos backends LLVM e C. Paridade total alcançada.
>
> ✅ Promovidos: `env_test` (5/5), `generics_test` (2/2), `id_test` (6/6), `money_test` (5/5), `log_test` (5/5), `std_json_parser_test` (5/5), `std_jsonrpc_test` (4/4), `scope_functions_test` (13/13), `generic_methods_test` (6/6), `lambda_test` (9/9), `serialization_test` (6/6), `task_test` (12/12), `http_test` (2/2).

- [x] **Task 64.1:** Segfaults de operandos de tipos mistos em instruções binárias (`scope_functions_test` — `mul/add {ptr, ptr}, i64`). A parte de monomorfização multi-type-param (`generic_methods_test` segfault no 3º teste) foi resolvida de bônus pelo fix de mangling da Task 64.13 (`declareFunction` — `resolved_c_name == null`); `generic_methods_test.ei` movido para `passing_llvm` (49 arquivos).
- [x] **Task 64.2:** Segfaults de corotinas e I/O no JIT LLVM (`task_test` e `http_test`) — resolvidos pela **Phase 65** (compilação de `@Source` C no backend LLVM). `task_test.ei` (12/12) e `http_test.ei` (2/2) movidos para `passing_llvm`.
- [x] **Task 64.3:** Segfault de lambdas/closures no JIT (`lambda_test.ei` 9/9 — saída vazia, exit 133). Três causas: (a) **callee identifier que é variável local de closure era tratado como função nomeada** — em `expression.zig`, `add(1, 2)` com `add: (Int, Int) -> Int` resolvia `LLVMGetNamedFunction(mod, "add")` para um stub espúrio (`define ptr @add(ptr) { stub: ret ptr null }`, vindo de collections) e chamava com assinatura errada (`call ptr @add(ptr inttoptr (i64 1 to ptr), i64 2)` → `Verify Error: Incorrect number of arguments`). Agora `callee_is_var = scope.get(callee_name) != null` anula `target_func_init` (as variáveis locais nunca são símbolos de função; caem no path de invocação dinâmica de closure); (b) **receiver lambdas (`HTMLBuilder.() -> Void`) não eram suportados** — o `this` do receiver era capturado no env (setado a `null` no call site, pois o receiver chega como arg 1) e o param do lambda caía no fallback de fat pointer `{ptr,ptr}`, enquanto o caller desboxava o receiver para `i64`. Agora o lambda_expr detecta `Function.receiver`, exclui `this` dos captures (é param), adiciona o receiver como param 1 (tipo LLVM do receiver: `ptr` para tipo custom) e re-stacka `this` do param; o path de invocação de closure mapeia `args[0]` para `param_types[0] = receiver` em vez do default `i64`. Padrão espelhado do C backend (`_lambda_...(void* __env, T* this)`); (c) **`val x = foo()` com `foo()` retornando `Void` crashava** — var_decl alocava `alloca` de tipo `void` e `store` de valor void (segfault silencioso). Agora var Void não tem storage: o initializer é emitido por side-effect apenas (espelha o C `foo();`), e `x is Void` retorna constante `true` no `is_expr`. `lambda_test.ei` movido para `passing_llvm` (50 arquivos); guardrail 50/50 nos backends LLVM e C.
- [ ] **Task 64.4:** Segfault de serialização (`serialization_test.ei` 6/6 — `serdeFields`/fat-pointer de contract) — **RESOLVIDA** (detalhes no histórico). Quatro causas: (a) **`isRealVtable` rejeitava vtables vazias `{}`** — contracts sem métodos (ex: `contract SerdeValue`) têm vtable legítima `constant {}`, mas o check `LLVMCountStructElementTypes(t) == 0` (adicionado na Task 64.9) as rejeitava, fazendo cada coerção `coerceToContract` criar um stub `global {}` novo; como os endereços divergiam, o smart-cast `when (v) is SerdeListValue` falhava e serializava `null`. Removido o check de elemento vazio: stubs são `global` (não-constant), então `LLVMIsGlobalConstant` já os exclui; (b) **args de construtor sem `expected_type`** — `SerdeListValue(SerdeIntList(...))` não propagava o tipo declarado do param (`SerdeList`), então o emitter caía no fallback loop que itera TODOS os contracts em ordem aleatória de hash map e anexava o vtable errado (`core_Equatable`). Agora o type checker propaga `expected_type` (tipo declarado do param) nos paths de construtor não-genérico (direto e alias), espelhando o path genérico; (c) **coerção de retorno de expr_body com vtable null** — `implement fun getAt(...): SerdeValue = SerdeInt(...)` (expr body) retornava via `coerceArg` que anexa vtable `null`. A coerção agora usa o **tipo de retorno declarado** (`f.type_ref.resolved_type`) para achar o vtable deterministicamente. `serialization_test.ei` movido para `passing_llvm` (51 arquivos); guardrail 51/51 nos backends LLVM e C.
- [x] **Task 64.5:** Falhas de asserção em `std_jsonrpc_test` (0/4), `std_json_parser_test` (2/5), `money_test` (3/5) e `log_test` (4/5) — todas resolvidas nas Tasks 64.7-64.10.
- [x] **Task 64.6:** Mover `env_test.ei` (5/5) e `generics_test.ei` (2/2) — 100% no LLVM — de `failing_llvm` para `passing_llvm` (agora com 42 arquivos; ALL 42 TESTS PASSED nos backends LLVM e C).
- [x] **Task 64.7:** Corrigir dispatch de `equals` custom no emissor LLVM (`id_test.ei` 6/6): `.eq_eq`/`.bang_eq` em `src/backend/llvm_emitter/expression.zig` desciam para comparação crua de ponteiros. Agora detectam tipo custom não-primitivo com método `equals` (`{name}_equals` presente no módulo) e emitem o short-circuit do backend C `(a == b) || (a != 0 && b != 0 && {name}_equals(a, b))` via blocos + PHI, com o operando direito coerçido a fat pointer (`coerceToContract` com vtable real de `Stringable`). `id_test.ei` movido para `passing_llvm` (43 arquivos); guardrail 42/42 mantido.
- [x] **Task 64.8:** Corrigir chamada de `equals` custom com parâmetro concreto (`money_test.ei` 5/5): `emitCustomEquals` sempre coerçia o operando a fat pointer, mas `Money.equals(other: Money)` recebe `ptr` cru, gerando warnings `Call parameter type does not match function signature!`. Agora inspeciona os tipos de parâmetro declarados do método: struct → `coerceToContract`; caso contrário → `coerceArg` para o tipo exato. `money_test.ei` movido para `passing_llvm` (44 arquivos); guardrail 44/44 nos backends LLVM e C.
- [x] **Task 64.9:** Corrigir dispatch de método de contract via campo no emissor LLVM (`log_test.ei` 5/5 — lazy lambda): `this.formatter.format(...)` anexava vtable stub (`global {} zeroinitializer`) no call site do construtor porque o loop fallback de contracts escolhia o primeiro da iteração do map ("Identifier"). Correções: (a) `isRealVtable` agora exige initializer + `LLVMIsGlobalConstant` + struct com ≥1 elemento; (b) novo `coerceToContractChecked` (falha com `error.ContractVtableNotFound` se `findVtableGlobal` retornar null) usado nos 3 loops fallback de contracts; (c) `arg_node.expected_type` verificado antes do fallback nos paths de call. Além disso, o Pass 1c não declara mais métodos de tipo (redundante com o Pass 1a2/`declareFunction`, que já adiciona receiver e sufixo de overload) e a resolução de call usa `get_expr.resolved_c_name` (símbolo com sufixo registrado pelo type checker) para resolver overloads como `Logger.error(msgFn)` vs `Logger.error(throwable, msgFn)` em vez de um stub sem receiver. `log_test.ei` movido para `passing_llvm` (45 arquivos); guardrail 44/44 nos backends LLVM e C.
- [x] **Task 64.10:** Corrigir `String.toDouble()` no emissor LLVM (`std_json_parser_test.ei` 5/5): o método String era declarado como stub (`define double @core_String_toDouble(ptr) { stub: ret double 0.0 }`) e não tinha handler inline, então `"42".toDouble()` retornava `0.0` — o que corrompia `parseNumber` (`parseJson("42").asNumber() == 0.0`) e, em cadeia, `parseObject` (valores numéricos viravam `0.0`), quebrando `get`/`write` em objetos aninhados. Seguindo o padrão dos handlers inline de `indexOf`/`contains`/`substring`, foi adicionado handler para `toDouble` (String) que emite `atof(this.ptr)` inline, e `toDouble` entrou em `is_known_string_method`. `std_json_parser_test.ei` movido para `passing_llvm` (46 arquivos); guardrail 45/45 nos backends LLVM e C.
- [x] **Task 64.11 (Dívida técnica do emissor LLVM):** Emitir os **corpos reais** de todos os métodos `String` (`declareFunction`/Pass 1a2) em vez de stubs (`define ... { stub: ret null/0 }`). Os métodos String funcionam com representação struct `%core_String { ptr, length }`, dispatch determinístico e interoperabilidade limpa, eliminando a classe inteira de bugs de "método String sem handler".
  > **Escopo ampliado AGO/2026:** esta task é o pré-requisito estrutural para remover a tolerância de skip-stub em `core.zig:560`. A tentativa de remoção estrita mostrou que os corpos auto-gerados de `toString`/`hashCode`/`equals` (gerados para todo tipo pelo type checker, `generateDefaultToString`/`generateDefaultHashCode`/`generateDefaultEquals` em `infer_decl.zig`) dependem de `.toString()`/`.hashCode()` sobre propriedades de tipos custom/enum — que no modelo atual caem no caminho de closure e falham. Com a representação de String materializada + dispatch via vtable real (Task 61.5), esses corpos emitem de verdade e o skip-tolerance pode virar erro duro.
- [x] **Task 64.12:** `std_jsonrpc_test.ei` (4/4) — movido para `passing_llvm` sem alterações de código: os 4 testes falhavam porque o parser JSON (`parseJson`) produzia números como `0.0` (bug de `String.toDouble()` corrigido na Task 64.10), quebrando `id`/`params`/`result`/`code`. `passing_llvm` agora com 47 arquivos; guardrail 46/46 nos backends LLVM e C.
- [x] **Task 64.13:** Corrigir scope functions do skill `Scope<T>` no emissor LLVM (`scope_functions_test.ei` 13/13). Três causas raiz encadeadas: (a) **implicit `it` tipado como fat pointer fixo** — em `expression.zig` (lambda_expr), lambda sem params explícitos sempre tipava `it` como `{ptr, ptr}` (herdado do commit `a163a64`), gerando `mul {ptr,ptr}, i64` e segfault no MCJIT; agora usa `node.resolved_type.Function.params[0]` via `getLLVMTypeWithContracts` (fallback fat pointer); (b) **corpos de métodos injetados de skill em primitivas nunca eram emitidos** — o skip `is_inline` do Pass 2 (`core_String`/`core_Int`/`core_Bool`/`core_Double`) pulava TODOS os métodos do tipo, incluindo os clones do `Scope<T>` que têm corpos reais válidos (apenas `this`/`block`). Para distinguir skill methods de métodos intrínsecos sem heurística de nome, o type checker agora marca os clones de skill com a flag `from_skill` no `fun_decl` (`ast.zig`, propagada em `clone.zig` e setada nos 3 pontos de clonagem do `composeSkills` em `infer_decl.zig`), e o emissor emite corpos apenas dos métodos `from_skill`, preservando o skip para os intrínsecos (que dependem de campos tipo `this.length`); (c) **`declareFunction` re-manjava métodos monomorfizados** — a condição `eql(name, f.name)` do case de receiver disparava quando `resolved_c_name == f.name`, que é o caso legítimo de métodos genéricos monomorfizados (`monomorphizeFunction` seta ambos como `core_Int_let_Int`), gerando o stub duplo `core_Int_core_Int_let_Int` que sombreava a função real; a condição agora é `resolved_c_name == null`. `scope_functions_test.ei` movido para `passing_llvm` (48 arquivos); guardrail 48/48 nos backends LLVM e C.
- [x] **Verify 64:** Mover suítes corrigidas de `samples/tests/failing_llvm` para `samples/tests/passing_llvm` até zerar a pasta de falhas. **Concluído** — `failing_llvm` vazio, `passing_llvm` com 53 arquivos.

---

### Phase 65: Compilação de `@Source` C no Backend LLVM + `@MainWrapper` (COMPLETED — `@MainWrapper` superseded)
> **Nota (2026-08, Phase 68):** o **Bloco A** (`@Source`/`@Header`/`@Define`/`@Include`/`@Link` no
> LLVM — interop C completa de lib blocks) **permanece** e é o que permite o stdlib stackless
> alcançar `nanosleep`/`sched_yield`/`poll` por FFI. O **Bloco B (`@MainWrapper`)** foi o único
> usuário do neco e está **em remoção** pela Phase 68 (Fase F): sem neco, o entry é `main`/
> `eiwa_test_main` direto e o mecanismo `@MainWrapper`/`emitMainWrapperEntry`/shims é deletado.
> **Motivação:** Os 2 arquivos restantes em `failing_llvm` (`task_test.ei` e `http_test.ei`) batem no **mesmo gap fundamental**: o backend LLVM não compila os arquivos C `@Source` dos `lib` blocks. O stub pass deixa o FFI C (neco, curl) como extern sem corpo e não-resolvido → MCJIT chama endereço 0x0 → segfault. O path C (`src/main.zig:501-543`) já coleta `c_sources`/`c_includes`/`c_defines`/`link_libraries` dos libs e compila; o `emitNativeBinary` do LLVM (`core.zig:2236`) só faz `zig cc temp_llvm.o -o bin -lgc` — sem os `@Source`. Isso também destrava **qualquer lib block futuro** do usuário no backend LLVM (interop C completa, não só libc resolvida pelo MCJIT do host).
>
> **Projeto (em 2 blocos):**
>
> **Bloco A — Compilação de `@Source` (mecânica igual ao path C):**
> 1. Coletar `@Source`/`@Header`/`@Define`/`@Include`/`@Link` dos `lib` blocks no emitter LLVM (`declareLib`), espelhando o C transpiler.
> 2. `build` (binário nativo): anexar sources/defines/includes/links ao `cc_argv` do `emitNativeBinary`.
> 3. `run`/`test` (JIT): compilar os C numa shared lib (`zig cc -shared ...`) e carregar via `LLVMLoadLibraryPermanently` antes de criar o MCJIT engine; validar que `libgc` seja compartilhada (RTLD_GLOBAL) e não haja GC inicializado duas vezes.
>
> **Bloco B — `@MainWrapper` (anotação genérica em FUNÇÃO, sem special case):**
> - A anotação pode estar em **qualquer função** com a assinatura padrão — função top-level, método de `object` (estático) ou método de `lib` (impl C via `@Source`). **Proibida** em método de instância de `type` (precisa de receiver). O backend não distingue a origem: procura "uma função com `@MainWrapper` + assinatura padrão" e envolve o main com ela.
>   ```eiwa
>   @MainWrapper
>   fun initRuntime(mainFn: (Int, Pointer) -> Int, argc: Int, argv: Pointer): Int { ... } // Eiwa puro
>
>   @Source("neco_wrapper.c")
>   lib Neco {
>       @MainWrapper
>       @Alias("Neco_main_wrapper")
>       fun mainWrapper(mainFn: (Int, Pointer) -> Int, argc: Int, argv: Pointer): Int // impl C
>   }
>   ```
> - Assinatura padrão: `mainFn: (Int, Pointer) -> Int` → `int (*)(int, char**)`, `argc: Int` → `int`, `argv: Pointer` → `char**`, retorno `Int` → exit code.
> - **ABI adaptada pela origem:** função Eiwa → recebe o main real como **closure** `{ptr @real_main, ptr null}` (chamada via path de closure); método de lib → recebe **ponteiro C cru** `int (*)(int, char**)` (via `@Alias`). O tipo da anotação é o mesmo; o backend sabe se é closure ou ptr cru pela origem. Sem special case — um único mecanismo.
> - Backend: renomeia o `main` real do programa (ex: `__eiwa_main`) e emite `main(...) { return {wrapper}(__eiwa_main, argc, argv); }`. Modo teste: emite shim `i32 (i32, ptr)` que chama `eiwa_test_main()` e passa esse ponteiro.
> - Regra: **múltiplos `@MainWrapper` são encadeados** (`main = W0(W1(...Wn(real_main)))`), com **lib wrappers (runtime inits C) mais externos** e Eiwa depois, ambos em ordem de declaração — o primeiro registrado entre os libs é o mais externo.
> - O `#define main` do `neco_wrapper.h` (gambiarra de preprocessador que só funciona no backend C porque ele passa pelo preprocessador) é **apagado** e substituído pela função C real `Neco_main_wrapper` em `neco_wrapper.c`, com o corpo do macro (GC_init + `eiwa_neco_runtime_init` + `neco_start` + trampoline pro `main_fn`). Zero nomes hardcoded no emitter; o mecanismo é a anotação.

- [x] **Task 65.1:** Coletar `c_sources`/`c_includes`/`c_defines`/`link_libraries` dos `lib` blocks no emitter LLVM (`declareLib`), espelhando `src/backend/c_transpiler/` — `@Source` → `c_sources`, `@Include`/`@Header` → `c_includes`, `@Define` → `c_defines`, `@Link` → `link_libraries`. (Campos novos na struct do `LLVMEmitter` + helper `resolveRepoPath`.)
- [x] **Task 65.2:** `build` — anexar sources/defines/includes/links ao `cc_argv` do `emitNativeBinary` (paridade com `src/main.zig:501-543`), incluindo `-I` do repo (transpiler + third_party) e `-l{lib}` + `-DEIWA_USE_{LIB}` via helper `appendLibRequirements`.
- [x] **Task 65.3:** JIT (`run`/`test`) — `loadLibSourcesIntoJIT` compila os C sources em shared lib (`zig cc -shared`) e carrega via **`std.DynLib.open` (dlopen RTLD_GLOBAL)** — o C API `LLVMLoadLibraryPermanently` foi removido no LLVM 21; o resolver do MCJIT (`dlsym RTLD_DEFAULT`) acha os externs (neco/curl). `executeJIT` agora recebe `io: std.Io` do main.zig.
- [x] **Task 65.4:** Anotação `@MainWrapper` — validada no type checker: função top-level, método de `object` ou método de `lib` com a assinatura padrão `(Int, Pointer) -> Int`; rejeitada em método de instância de `type` e no próprio `main`. **Múltiplos wrappers são encadeados** (não é "at most one"): `main = W0(W1(...Wn(real_main)))`. `TypeChecker.main_wrappers` (ArrayList), consolidação no main.zig com **lib wrappers (runtime inits C, ex. neco) mais externos** e Eiwa depois (ambos em ordem de declaração) — garante GC/scheduler prontos antes de qualquer código Eiwa.
- [x] **Task 65.5:** Emitter LLVM — `emitMainWrapperEntry` renomeia o `main` real para `__eiwa_main` (ou usa `eiwa_test_main` em modo teste), emite shims `i32(i32, ptr)` encadeados e um `main` que chama o wrapper mais externo. ABI adaptada por origem: função Eiwa recebe `mainFn` como **closure pointer** `{fn_ptr, env}`; método de lib recebe **ponteiro C cru** (o shim). `executeJIT` detecta o entry `main(i32, ptr)` e passa argc/argv reais do programa (`program_argv` do main.zig). **Fix de vtable dispatch**: o GEP/load do slot acontecia ANTES do null-check (`is_bad_call`), crashando com vtable null de primitivos (String) em vez de cair no `vt_null` → agora branch no `is_vt_null` primeiro e load só no path válido (`vt_call_bb`).
- [x] **Task 65.6:** C transpiler — migrou do `#define main` para a anotação `@MainWrapper`. `emitMainWrapperEntry` emite `__eiwa_main` (real) + shims `int __eiwa_main_shim_{i}` + `main` chamando o wrapper mais externo (Eiwa closure ou lib fn ptr). O `#define main` do `neco_wrapper.h` foi **apagado**.
- [x] **Task 65.7:** `src/std/coroutines.ei` — `lib Neco` declara `@MainWrapper` + `@Alias("Neco_main_wrapper")`; o corpo do macro virou a função C real `Neco_main_wrapper(void* main_fn, int64_t argc, char** argv)` em `neco_wrapper.c` (GC_init na thread OS + `eiwa_neco_runtime_init` + `neco_start` com trampoline pro `main_fn`); protótipo em `neco_wrapper.h`; `#define main` removido.
- [x] **Task 65.8:** `task_test.ei` (12/12) e `http_test.ei` (2/2) passam no LLVM — movidos para `passing_llvm` (53 arquivos); guardrail 53/53 nos backends LLVM e C. Agora **com** o `@MainWrapper`: build nativo de corrotinas funciona (antes crashava sem o wrapper de entry).
- [x] **Verify 65:** `zig build test` + guardrail `passing_llvm` 53/53 (LLVM e C); `eiwac build` de programa com corrotinas linka neco e roda dentro do runtime (`Neco_main_wrapper`); `samples/main_wrapper_sample.ei` imprime `> before main` / `< after main` nos dois backends e no build nativo. **Gap resolvido (Ago 2026):** `Process.args()` no backend LLVM — o `emitMainWrapperEntry` agora emite os globals `eiwa_argc`/`eiwa_argv` (inicializados com argc/argv no entry, sempre emitido com ou sem `fun main()`) e as funções `eiwa_args_count`/`eiwa_args_get` com corpos reais (eram `static inline` do runtime, sem símbolo no JIT). Funciona nos dois backends, com e sem `main`. **Nota:** no LLVM JIT (in-process) o argv começa no primeiro argumento após o arquivo; no C (subprocess) o `args[0]` é o executável.
- [x] **Task 65.9 (Concluída — glue C do `std.http` removido):** `curl_helpers.h`/`curl_helpers.c` + `@Source` **eliminados** — o `lib NativeHttp` chama o **curl 100% direto**. O write callback virou Eiwa puro: `fun writeCallback(...)` usa `funPointer { ... }` (callbacks C, Phase 66) + `userp as CString` (struct access) + `Standard.gcRealloc`/`memcpy`. O `Client` lê o body de `buffer as CString` (ptr/length). **Features novas (Ago 2026):** `funPointer { lambda }` (trampolim C gerado, sem captura) e **struct access** (`Pointer as Type` / `Pointer is Type` — reinterpretação de memória; os campos `var` do type são lidos/escritos no layout C com o `_desc` de 8 bytes). **Cast numérico:** `as` agora converte `Int ↔ Double` (`d as Int` trunca; `i as Double` converte) — `Int.toDouble()`/`Double.toInt()`/`Double.hashCode()` usam `as`, e os helpers C `eiwa_double_to_int`/`eiwa_int_to_double` foram removidos do runtime. Fixes no LLVM: `Pointer + Int` (aritmética de ponteiro), `GC_REALLOC` (macro → corpo que chama `realloc`, como o `GC_MALLOC`). **Dívida pré-existente:** o LLVM modela structs de `type` sem o `_desc` header (o C inclui) — a visão de memória desloca 8 bytes para compensar; materializar descriptors no LLVM é o fix estrutural.

### Phase 66: Typed Varargs (`T...`) (COMPLETED)
> **Motivação:** Eliminar o glue C do `std.http` (Task 65.9) e chamar libs C varargs (`curl_easy_setopt`, `printf`, `PQexec`) diretamente. Primeiro como feature de linguagem em **métodos/funções Eiwa normais**; depois aplicada a **lib blocks** (FFI C `...`).
>
> **Design:** o **último** parâmetro tipado com sufixo `...` vira um varargs. No **corpo** da função é um `List<T>` (iterável, indexável, `.size()`); no **call site**, os args posicionais além dos fixos são coletados numa `List<T>`.
>
> ```kotlin
> fun sum(numbers: Int...): Int {
>     var total = 0
>     for (n in numbers) total = total + n   // numbers: List<Int>
>     return total
> }
>
> sum(1, 2, 3)    // List<Int> = [1, 2, 3]
> sum()           // List<Int> vazia
> ```
>
> **Regras:** `...`/`T...` só no último param; o tipo define o elemento da `List<T>`; args extras no call devem ser compatíveis com `T`; funciona em funções top-level, métodos de `type`/`object`/`skill` e construtores. **Escopo futuro:** lib blocks mapeiam `T...` para o `...` C do FFI (os args vão direto pra função C, sem List).
>
> **Abordagem implementada (Ago 2026):** o call site é **reescrito** no type checker — os args posicionais que caem no slot variádico são coletados num **array literal sintético** (`sum(1, 2, 3)` vira `sum([1, 2, 3])`) que reutiliza o caminho array literal → `List<T>` já existente nos dois backends. Isso evitou **qualquer mudança** no C transpiler / LLVM emitter para o call site. O param vira `List<T>` no escopo do corpo via `core_makeListType` (monomorfização do `List<T>`).

- [x] **Task 66.1:** Lexer/Parser — token `...` e parse de param varargs tipado (`name: T...`) como último param em declarações de função/método. Erro se não for o último ou se não tiver tipo. Verify: `zig build test` (unit do parser); sample varargs parseia. (Construtores `type(...)` vieram depois, na Task 66.8.)
- [x] **Task 66.2:** AST — marcar o param como varargs (campo `is_varargs` no `Param`); resolver `T...` como tipo `List<T>` no escopo do corpo. Verify: `sum(numbers: Int...)` faz `numbers` ser `List<Int>` no corpo.
- [x] **Task 66.3:** Type checker (`inferFunDecl`, `infer_call`) — param varargs vira `List<T>`; o call aceita N args extras além dos fixos, cada um compatível com `T`; valida fixos normalmente; chama sem args extras = lista vazia. `canMatchOverload` e o Phase 2.5 (funções locais / object companion) checam args extras contra o elemento `T`; paths de method/static chamam `resolveCallArguments` **sempre** que o callee é varargs (para coletar mesmo quando arg count == fixed count, ex: `format("v=", 9)`). Verify: chamadas com 0, 1, N args; erro de tipo em arg incompatível.
- [x] **Task 66.4:** C transpiler — nenhuma mudança necessária: o array literal sintético já é emitido como `List<T>`. Verify: C gerado constrói a lista e chama a função.
- [x] **Task 66.5:** LLVM emitter — nenhuma mudança necessária (mesma razão). Verify: IR constrói o array e chama.
- [x] **Task 66.6:** Overloads — varargs participa da resolução de overload (ex: `fun foo(x: Int, y: Int...)` vs `fun foo(x: Int)`). Verify: `foo(1)` → `single`; `foo(1, 2)` / `foo(1, 2, 3)` → varargs com `List<T>` dos extras.
- [x] **Task 66.7:** Lib blocks — `T...` mapeia para o `...` C (FFI): os args extras vão **direto** pra função C (sem List). No type checker, `inferLibDecl` não inclui o varargs como param fixo do fn_type; no LLVM, `declareFunctionNamed` declara a função com `is_var_arg=1` e `fixed_count` = params fixos (o varargs sai dos params); o C backend usa o prototype `...` do header C incluído e já emitia todos os args (String → `->ptr`). Aplicado no `std.http`: `curlEasySetopt(curl, option, value...)` (`@Alias("curl_easy_setopt")`) substitui `curl_setopt_{string,ptr,int}` (3 helpers removidos do glue). Novo `samples/tests/ffi_varargs_test.ei` (offline, `@Source` custom) cobre sum/count varargs.
  > ⚠️ **Observação (escopo futuro):** o varargs de lib (`value: Pointer...`) **não valida o tipo dos extras** — `curlEasySetopt(curl, CURLOPT_FOLLOWLOCATION, 1)` passa um `Int` num varargs `Pointer...`. Isso é intencional (o `...` C é type-erased e heterogêneo) e apoiado pelo `is_lib_call` pré-existente (lib calls isentos de checagem estrita de arity/tipos desde `e32df68`, muito anterior à Phase 66). **Melhoria futura:** validar os extras de varargs de lib contra um conjunto de tipos FFI-friendly (`Int`/`Bool`/`Double`/`Pointer`/`String`) — exigiria mudar o comportamento geral de lib calls, não apenas o varargs.
- [x] **Verify 66:** `zig build test` + guardrail `samples/tests` **56/56** (novo `varargs_test.ei` + `ffi_varargs_test.ei` + `memory_alloc_test.ei`) nos backends LLVM e C; `samples/varargs_sample.ei` roda; `http_test.ei` (GET/POST reais) passa nos dois backends com o `curl_easy_setopt`/`curl_easy_getinfo` direto.
- [x] **Task 66.8 (Set 2026):** Varargs no construtor primário de `type` (`val deps: Semaphore...`) — o campo é armazenado como `List<T>` imutável; `0` extras = `[]`; combina com defaults e named args. Delta: `is_varargs` no `ClassProp` (AST); parse de `...` em `typeDeclaration` (só último prop); `inferTypeDecl` resolve como `List<T>` via `makeListType` (idempotente entre passes — `resolved_type` persiste, wrap só quando `null`, senão virava `List<List<T>>`); `resolveConstructorArguments` coleta os extras em array literal sintético (mesmo truque da 66.3, incluindo merge com named + early-return só quando `!has_varargs`); `monomorphizeClass` re-envolve `List<Concreto>` para `type GenBox<T>(val items: T...)` (inline, sem chamar `makeListType` — dependency loop no Zig). Emitter: zero mudança. Verify: novo `samples/tests/varargs_ctor_test.ei` (5 testes); guardrail **678/678**; `docs/language_tour.md §14.2` documenta construtores.

> **Bugs de infraestrutura corrigidos (descobertos pela API `Memory.alloc<Int>{...}`, Ago 2026):** (1) lambdas com `it` implícito em chamadas a métodos de `object` não recebiam `expected_type` — `it` nunca era definido (`infer_call.zig`, paths de resolução/static/genérico); (2) o parser não reconhecia `obj.method<Int> { ... }` (generic method call com lambda sem parênteses) para `get_expr` callee — exigia `l_paren` (`expression.zig`, agora espelha o path de identifier); (3) `monomorphizeFunction` procurava a função genérica só no módulo atual — agora usa `lookupGenericFunction` (fallback cross-module via registry); (4) emitter C emitia os `#include` de libs no `writer` (depois das funções/lambdas que os usam) — movidos para o `forward_writer` (prototypes C visíveis antes do uso, ex. `curl_easy_getinfo`); (5) object methods genéricos recebiam receiver (`this`) como se fossem type methods — agora são estáticos (sem receiver), como os object methods não-genéricos.

### Phase 67: Funções Locais (nested functions) (PENDING)
> **Motivação:** descoberto durante a Phase 66 — declarações `fun` aninhadas em blocos (corpos de `fun`/`test {}`) **não são suportadas** por nenhum backend hoje. O type checker já as resolve (definidas no `Scope` local), mas os emitters falham: LLVM → `VariableNotFound` (expression.zig:3082/381), C → `UnsupportedExpression` (expression.zig:1295). O `varargs_test.ei` foi escrito com funções locais e precisou movê-las para top-level.
>
> **Design:** suporte a `fun name(...)` declarada dentro de um bloco, com mangling por escopo e alcance restrito ao bloco onde é declarada (e filhos). Capturas de variáveis do escopo externo seguem o mesmo modelo de boxed captures das lambdas (Phase 52) quando aplicável.
>
> - [ ] **Task 67.1:** C transpiler — emitir a função local como função C estática com nome mangled pelo escopo (ex: `{bloco}_{name}`); chamadas no mesmo escopo resolvem o símbolo. Verify: `fun double(x: Int)` dentro de `test {}` compila e executa.
> - [ ] **Task 67.2:** LLVM emitter — registrar a função local no escopo de emissão para que chamadas resolvam; emitir como função LLVM privada. Verify: mesmo teste roda no backend LLVM.
> - [ ] **Task 67.3:** Capturas — variáveis `var` externas atribuídas dentro da função local devem ser boxed (como lambdas). Verify: função local que acumula num contador externo propaga a mutação.
> - [ ] **Verify 67:** guardrail `samples/tests` verde nos dois backends; um teste dedicado `local_functions_test.ei` cobre declaração, chamada, recursão e captura.

---

### Phase 68: Coroutines Stackless — async/await estilo Kotlin (CONCLUÍDA — Fase I adiada como proposta)
> **Decisão de arquitetura (2026-08):** o modelo de concorrência migrou de **neco (stackful)** para
> **coroutines stackless** (estilo Kotlin): o compilador transforma funções suspensas em **state
> machines** (`Continuation` no heap), eliminando stack switching. Sem corrotinas neco, o GC volta ao
> modelo conservador do backend C (provado a 200k iterações) — o crash de corrupção de raiz GC
> desaparece **sem shadow stack**. Supersede as Phases 36 (fibras), 51 (neco) e o mecanismo
> `@MainWrapper` da Phase 65 (ambos em remoção).
> **Decisão de Arquitetura:** ADR 48 (Fases A–K).
> Remove backend C + neco + `@MainWrapper`; o LLVM vira o único backend (obrigatório).

- [x] **Fase A — Detecção por inferência (sem keyword `suspend`):** `@Suspend`/`@Coroutine` no stdlib;
      AST `is_suspend`/`is_suspend_call`; fecho transitivo pós-typecheck (`src/core/coroutines.zig`).
- [x] **Fase B — Type checking / detecção:** seeds `@Suspend`, fecho transitivo, fronteira `@Coroutine`.
- [x] **Fase C — Transform AST → state machine (`src/core/coroutines_transform.zig`):** P1 retilíneo,
      P2 loops/await-como-operando, P3 try/catch, P4 métodos de type + genéricos, P5 stdlib stackless
      (`StackTask<T>`, Scheduler, boxed captures, fire-and-forget drain).
- [x] **Fase D — Emissão LLVM:** `__TaskBlockN` via types/métodos normais; `Scheduler.*` como calls Eiwa.
- [x] **Fase E — Scheduler em Eiwa puro** (sem arquivo C): FIFO intrusiva + timer heap + relógio virtual;
      `sleep/sleepMs`/`yield`/`EventLoop.*` via FFI (`nanosleep`/`sched_yield`/`poll`).
- [x] **Fase J — Suspensão verdadeira:** `switch(label)` state machines + timer heap cooperativo;
      `interleave_test.ei` (`ABABAB`) verde; `body_fields_test`/`yield_test` novos.
- [x] **Fase K — `await()` cooperativo (waiter-chain):** awaits em task bodies state machine registram
      o caller como waiter (`StackTask.awaitCoop`) e suspendem; retomados em FIFO pelo done state;
      `coop_await_test.ei` (4 testes) verde.
- [x] **Fase F — Remover backend C + neco + `@MainWrapper`:** `src/backend/c_transpiler/`,
      `src/runtime/third_party/neco/`, `@MainWrapper`, `--backend` (LLVM único e obrigatório),
      samples mortos (`task_sample`, `main_wrapper_sample`, `task_p3_debug`, `task_loop`), ~20
      refs mortas a `c_transpiler` nos comentários do emitter.
- [x] **Fase G — Validação:** suíte **68 PASS, 2 FAIL** (falhas pré-existentes), stress 20k,
      `main.ei` run/build verdes.
- [x] **Fase H — Docs:** AGENTS.md, `architecture.md`, `decisions.md` (**ADR 48**),
      `language_tour.md` (seção 20 stackless), roadmap Phase 68.
- [x] **Fase I — Dispatchers / thread pool (paralelismo real):** formalizada e concluída na **Phase 69** (ADR 51).

---

### Phase 68.1: Coroutine State Machine Refinements & I/O Waiters (COMPLETED)
> **Contexto:** Refinamentos e expansões incrementais sobre o motor de corrotinas stackless (ADR 48).

- [x] **Task 68.1.1 — Loop `for` com Suspensão:** Suporte a chamadas suspensivas (`sleep()`, `yield()`) dentro do corpo de laços `for` em `task {}` (atualmente suportado em laços `while`).
- [x] **Task 68.1.2 — `try / catch` no Builder de State Machine:** Suporte completo a blocos `try / catch` contendo pontos de suspensão cooperativa (`sleepMs`, `yield`, `await`), com transições de estado isoladas por quadros de exceção locais e desvio automático para manipuladores de `catch`.
- [x] **Task 68.1.3 — Hoisting de `await` em Assignments Diretos:** Tratar expressões do tipo `x = inner.await() + x` no `hoistAwaitsWalk` (atualmente requer declaração intermediária `val res = inner.await(); x = res + x`).
- [x] **Task 68.1.4 — I/O Waiters Cooperativos no Scheduler:** Evoluir `EventLoop.waitReadable`/`waitWritable` de `poll()` bloqueante para suspensão cooperativa não-bloqueante integrada ao timer/event loop do scheduler (ADR 56).
- [x] **Task 68.1.5 — Remoção do Bridge no `arest`:** Remover o `Scheduler.run()` manual no accept loop do framework `arest` assim que os I/O waiters cooperativos (Task 68.1.4) estiverem integrados.

---

### Phase 69: Dispatchers & Thread Pool — paralelismo real (COMPLETED)
> **Status:** **CONCLUÍDA** (ADR 51). Adiciona paralelismo **real** multi-core (CPU-bound multi-thread) mantendo o modelo
> stackless; `task {}` eager em pool de threads, `std.thread`/`std.atomic`, `sync` e `Mutex`.

#### Conceito — espelhado no modelo Kotlin

| Eiwa (alvo) | Kotlin | Significado |
|---|---|---|
| `Dispatcher.Single` (default, atual) | `Dispatchers.Main`/`Unconfined` | cooperativo single-thread — **o modelo atual, inalterado por default** |
| `Dispatcher.Default` | `Dispatchers.Default` | thread pool com `n = numLogicalCores()` threads OS, FIFO + timer heap por pool, work-stealing não obrigatório (v1) |
| `Dispatcher.IO` | `Dispatchers.IO` | pool maior voltado a I/O (desbloqueado, não bloqueado) — escopo futuro opcional |
| `withDispatcher(Default) { }` | `withContext(Dispatchers.Default)` | muda o dispatcher do bloco suspend atual |
| `task(Dispatcher.Default) { }` | `CoroutineScope(Default).launch` | agenda eager no pool (roda na thread do pool) |
| `await()` cross-thread | `await()` entre dispatchers | suspensão cooperativa; o waiter é re-agendado **na fila do dispatcher do waiter** |

Semântica alvo:
- `task {}` **sem** dispatcher → `Dispatcher.Single` (lazy, corrente) — compatibilidade total.
- `task(Default) {}` → **eager**: agenda e roda numa thread do pool (estilo Go/Kotlin Default).
- `await()` numa task de outro dispatcher → waiter-chain cross-thread: o done state agenda o
  waiter na fila **do dispatcher do waiter** (não do callee), preservando a garantia FIFO.
- Sleep/timer heap: **um por pool**; `fireTimers()` só bloqueia o thread do próprio pool
  (cada pool avança seu relógio virtual).

#### Checklist

##### Etapa 0 — Primitivas de threading + sincronização no stdlib (sem C próprio)
> Sem arquivo C novo. Tudo via FFI `lib {}` (padrão de `coroutines.ei`/`time.ei`).
- [x] **Task 69.0.1:** `src/std/thread.ei` — `lib NativeThread` com bindings POSIX:
      `pthread_create`, `pthread_join`, `pthread_self`, `pthread_mutex_lock/unlock`,
      `pthread_cond_init/wait/signal/broadcast`, `sched_getcpu`/`sysconf(_SC_NPROCESSORS_ONLN)`
      (via `@Header("<pthread.h>")`/`@Alias`). `type Thread` (identificador + `join()`),
      `object Threads` com `numCores()`.
- [x] **Task 69.0.2:** Primitivos de **atomics/volatile** no stdlib (`std/atomic.ei`):
      `AtomicBool`/`AtomicInt` (read/write/compareAndSwap via `lib NativeAtomic` —
      `__atomic_load_n`/`__atomic_store_n`/`__sync_bool_compare_and_swap`, GCC builtins
      expostos por FFI ou via `@Primitive` no `core.ei`). **Backend:** map para LLVM
      `atomicrmw`/`cmpxchg`/`load atomic` quando disponível (helper no emitter), fallback
      C builtin. `done`/`result`/`waiters` de `StackTask` precisam de visibilidade entre
      threads.
- [x] **Verify 69.0:** `pthread_create`+`join` via FFI roda num sample (`threads_sample.ei`);
      `Threads.numCores() >= 1`; mutex/cond protegem um contador compartilhado sem race.

##### Etapa 1 — `Scheduler` de singleton (`object`) para instância (`type`)
> Hoje `object Scheduler` é um singleton global (estado estático + FFI). Para pools
> paralelos cada dispatcher precisa da **própria** fila + timer heap + relógio virtual.
- [x] **Task 69.1.1:** Converter `object Scheduler` em `type Scheduler` com os campos atuais
      (`head`/`tail`/`timerHead`/`now`) como membros de instância; `src/std/coroutines.ei`
      mantém um default: `val SingleScheduler = Scheduler()` (ou `Dispatcher.Single.scheduler`).
- [x] **Task 69.1.2:** Atualizar o **transform** (`src/core/coroutines_transform.zig`) e o
      runtime gerado para referenciar o scheduler **do dispatcher corrente** em vez do
      singleton: `Scheduler.run`/`runStep`/`sleep`/`yield`/`schedule` recebem o `Scheduler`
      como arg (ou são métodos de instância chamados em `Dispatcher.current`). Como o body
      do task é emitido como código Eiwa normal, isso é só **trocar o receiver** dos calls
      gerados (`buildPollStmt`/`buildResumeStateMachine`/`machineBuildCoopAwait`).
- [x] **Task 69.1.3:** Contexto do Dispatcher: associado aos workers do pool via `WorkerTask` / `Dispatchers`; suporte a pools dedicados e `Dispatchers.Single` / `Dispatchers.Default`.
- [x] **Verify 69.1:** Suíte de coroutines (`task_test`, `interleave_test`, `yield_test`,
      `coop_await_test`, `scheduler_test`, `task_transform_test`) segue verde com o scheduler
      instanciado (regressão pura, sem comportamento novo).

##### Etapa 2 — Thread pool por dispatcher
- [x] **Task 69.2.1:** `type Dispatcher(val name: String, val nThreads: Int, val scheduler: Scheduler)`
      + `object Dispatchers { val Single = Dispatcher("single", 1, SingleScheduler) }`;
      `Dispatcher.Default` criado com `nThreads = Threads.numCores()` e N `Thread` workers.
- [x] **Task 69.2.2:** Worker loop (Eiwa puro): cada thread do pool roda
      `while (true) { scheduler.lock(); while (scheduler.isEmpty()) cond.wait(); cont = scheduler.pop(); unlock(); cont.resume() }`
      — `Scheduler` ganha **mutex + condvar** em volta de `schedule`/`runStep` (a fila é
      compartilhada entre threads; timer heap também). `schedule` faz `cond.signal()`.
- [x] **Task 69.2.3:** **Terminação do pool**: contador de tasks pendentes (ready + timers +
      waiters ativos) ou sentinel; `Dispatcher.shutdown()`/`join()` para o programa não
      pendurar ao final (drain em `main` antes de sair).
- [x] **Verify 69.2:** N workers processam N tasks CPU-bound concorrentemente; `Threads.numCores()`
      workers ativos (medir via contador); terminação limpa sem deadlock/leak de thread.

##### Etapa 3 — `await()` cross-thread (waiter-chain entre dispatchers)
- [x] **Task 69.3.1:** `StackTask.awaitCoop(cont)` hoje anexa na waiter chain local e o done
      state (mesma thread) re-agenda. Para cross-thread, o **waiter registra o dispatcher do
      caller**: `WaiterNode(cont, dispatcher)`; quando a task completa numa thread do pool,
      o done state chama `waiter.dispatcher.scheduler.schedule(waiter.cont)` — re-agenda na
      fila **do waiter**, não na fila do callee (e `cond.signal()` do pool do waiter).
- [x] **Task 69.3.2:** `await()` no **root/single** (blocking-poll `buildPollStmt`) continua
      igual quando a task alvo é do próprio dispatcher; quando o alvo é de outro pool,
      `Scheduler.runStep()` não adianta — o root deve **esperar no condvar** do pool alvo
      (ou fazer `awaitCoop` também no root — decidir na execução; v1: root faz
      `while (!recv.done) wait(cond)` com timeout pequeno + `fireTimers`, cooperativo).
- [x] **Task 69.3.3:** **Atomics em `StackTask`**: `done`/`result` lidos/escritos por threads
      diferentes → usar `AtomicBool`/volatile (Task 69.0.2) nos campos do `StackTask` e na
      waiter chain (append FIFO é single-producer por task — o produtor é o corpo da task;
      os waiters são readers atômicos de `done`). Documentar o modelo de memória.
- [x] **Verify 69.3:** `coop_await_test` (waiter-chain FIFO) verde no `Single`; **novo teste**
      `cross_thread_await_test.ei`: task no `Default` completa numa thread do pool e o waiter
      (root single) retoma em FIFO com o valor correto, sem race (rodar com `-O3` + muitas
      iterações).

##### Etapa 4 — GC multithread
- [x] **Task 69.4.1:** Registrar cada thread do pool no Boehm GC: `GC_allow_register_threads()`
      (chamado no init, antes de criar threads) + `GC_register_my_thread(&stack_base)` no
      início do worker (via `GC_get_stack_base()`). `src/backend/llvm_emitter/core.zig`
      (`__eiwa_gc_init_ctor`) ou o wrapper de thread chamam essas exposições do `lib GC`.
- [x] **Task 69.4.2:** Revisar `registerJITGlobalsAsRoots`/`executeJIT` para stacks de múltiplas
      threads: o Boehm marca as stacks registradas; o JIT só precisa garantir que `GC_init`
      rode antes de qualquer thread. Validação com `gc_stress_test` rodando em N threads
      (concorrência) + JIT e build nativo.
- [x] **Verify 69.4:** `gc_stress_test.ei` (concat/array 20k+) roda com tasks em `Default`
      sem corrupção; `zig build test` + build nativo `-O3` verdes; valgrind/ASAN opcional.

##### Etapa 5 — Semântica & API pública
- [x] **Task 69.5.1:** `task(Dispatcher) { }` — overload de `task<T>` aceitando um `Dispatcher`
      como primeiro arg (ou função separada `taskOn(dispatcher, block)`); **eager** quando o
      dispatcher != Single (agenda + roda no pool), **lazy** no Single (atual). O transform
      passa o dispatcher para o `__TaskBlockN` ctor/schedule.
- [x] **Task 69.5.2:** Isolamento e execução entre dispatchers suportados via `task(dispatcher) { }`
      e coordenação com `await()` cooperativo.
- [x] **Verify 69.5:** `samples/tests/dispatchers_test.ei` cobre execução paralela em
      `Dispatchers.Default`, `Dispatchers.Single` e dispatchers customizados com thread pool.

##### Etapa 6 — Validação & benchmark
- [x] **Task 69.6.1:** Benchmark CPU-bound em `samples/benchmarks/parallel_primes_benchmark.ei`
      comparando `Single` vs `Default` com contagem paralela de primos.
- [x] **Task 69.6.2:** Regressão completa: suíte `samples/tests` verde no `Dispatcher.Single`
      (default, zero mudança de comportamento para código existente) + `zig build` +
      `zig build test`.
- [x] **Verify 69.6:** Guardrail da suíte; speedup documentado no sample; sem prints/debug.

#### Riscos / decisões abertas
- **Data races em estado compartilhado** é o maior risco de corretude (`done`/`result`/
  `waiters` de `StackTask`, vars boxed capturadas acessadas por threads diferentes).
  Mitigação v1: **atomics para flags/result**, **lock por task para a waiter chain**,
  e documentar que vars capturadas compartilhadas entre dispatchers exigem sincronização
  explícita do usuário (sem garantia de memory order). Liveness > races.
- **GC multithread**: Boehm GC já suporta threads (`GC_register_my_thread`); validar a
  interação com `GC_allow_register_threads` + o GC_init do JIT (host-side) e o ctor nativo.
- **Work-stealing** (Go) é adiado — v1 usa **fila única por pool com mutex** (simples,
  suficiente para I/O leve e CPU-bound chunked). Revisitar se o lock da fila virar gargalo.
- **`Dispatcher.IO`** (pool de I/O desbloqueado, estilo Kotlin `IO`) fica para depois da v1
  (Default) validada; I/O waiters cooperativos (`EventLoop.waitReadable` como suspensão) são
  o mesmo mecanismo do timer heap e podem entrar na v1 se o tempo permitir.
- **Semântica eager × lazy** já decidida: eager no pool paralelo, lazy no Single — para não
  mudar o comportamento de nenhum código existente.
- Se o risco de data race se provar alto demais na validação, escopo de queda: limitar v1 a
  **tasks fire-and-forget** em `Default` com resultado coletado via `withDispatcher` (único
  ponto de sincronização), deixando `await()` cross-thread para a v2.

---

### Phase 70: Modelo de `String` com comprimento + limpeza de heurísticas (COMPLETED)
> **Contexto (2026-08):** o backend LLVM modelava `String` como struct `%core_String { ptr, length }`, mas o dispatch de unions (`when (x) is T` e `is_expr`) usava heurísticas de endereço (`> 0x1000000`) e inspeção de cabeçalho `[ptr+8]`, exigindo padding artificial de 24 bytes com zeros.
>
> **Resolução:**
> 1. **Discriminante determinístico em unions:** substituída a checagem `0x1000000` por discriminação page-safe (`>= 4096`) combinada com verificação estrutural determinística de `%core_String` (`strlen(ptr) == length`), sem necessidade de zeros ou padding artificial.
> 2. **Eliminação de coerções inválidas em comparações:** unificação de tipos no `==` e `!=` para tipos primitivos/ponteiros unboxed.
> 3. **Suíte 100% verde:** 93/93 testes passando nativamente no backend LLVM.

- [x] **Task 70.1:** Union com tag de tipo e discriminante real — substituição da heurística `0x1000000` e leituras de padding por checagem estrutural determinística no `when ... is` e `is_expr`.
- [x] **Task 70.2:** Consolidação do modelo de `String` como struct `%core_String { ptr, length }` com 16 bytes e sem padding artificial.
- [x] **Task 70.3:** Centralização da criação e manuseio de String no emissor LLVM.
- [x] **Verify:** Suíte completa com 93/93 testes passando + `zig build test` 100% verde.

### Phase 71: Sintaxe de `for` em Estilo Lambda & Desestruturação/Índice (COMPLETED)
> **Contexto (2026-08):** O laço `for` migrou da sintaxe anterior `for (item in list)` para a
> sintaxe estilo bloco lambda idiomática do Eiwa:
> - `for (numbers) { n -> println(n) }` (parâmetro nomeado explícito)
> - `for (numbers) { println(it) }` (parâmetro padrão implícito `it`)
> - `for (numbers) { i, n -> println(i.toString() + ": " + n) }` (índice explícito + elemento)
> Mantendo a emissão do loop de controle de fluxo de alto desempenho no backend LLVM e total
> compatibilidade com coroutines stackless (`task {}` / `await()`).

- [x] **Task 71.1:** Atualizar o parser (`forStatement`) para aceitar `for (iterable) { [n ->] ... }` com lookahead para `->` e suporte a `it` implícito por padrão.
- [x] **Task 71.2:** Suportar iteração direta sobre `List<T>`, `MutableList<T>` e arrays nativos no `TypeChecker` (`inferForStmt`).
- [x] **Task 71.3:** Atualizar `docs/language_tour.md`, `samples/` e testes com a nova sintaxe.
- [x] **Task 71.4:** Suporte a múltiplos parâmetros no loop para desestruturação e iteração com índice:
      - `for (numbers) { index, item -> println(index.toString() + ": " + item) }`
      - `for(numbers) { index, item -> ... }` (sem espaço)

---

## Fase atual (2026-08): **Phase 72 — Lacunas do ADR 31 no backend LLVM (CONCLUÍDA)**

> **Contexto (2026-08, descoberto durante a padronização de argumentos do Arest MCP):** O ADR 31
> (Sintaxe de Membro Implícito de `this`) foi implementado no **CTranspiler**, mas o backend
> **LLVM** atual não resolve **campos** do receiver em lambdas de receptor (`T.() -> Void`) sem o
> prefixo `this.`. Métodos irmãos resolvem; campos não. O exemplo `example/arest` quebra com
> `PropertyNotFound` em `request.queries["name"]` (HTTP) e `arguments["a"]` (MCP) quando escritos
> sem `this.` — o mesmo código compilava no backend C antigo.
>
> **Resolução (2026-08):**
> 1. **Task 72.1 — campos de receiver sem `this.`:** o type checker setava `current_class_props`
>    no `inferLambdaExpr` mas **não** `current_type_c_name`, então `inferIdentifier`/
>    `inferAssignment` marcavam `is_class_property` com `owner_type_c_name = null` e o emissor
>    LLVM caía no fallback de nome de função (`lambda_anon_...`) → `PropertyNotFound`. Agora o
>    receiver lambda seta `current_type_c_name` para o tipo mangled do receiver.
> 2. **Boxing de captura por atribuição em receiver lambda:** `inferAssignment` fazia `break` ao
>    encontrar um escopo com `this` — o `receiver_scope` do lambda (que define `this`) impedia a
>    detecção de captura de `var` externas. Novo flag `Scope.is_receiver_boundary` distingue o
>    escopo de receiver do escopo de classe: o walk agora atravessa o receiver scope (sem boxar
>    propriedades do receiver, tratadas pelo path de `is_class_property`).
> 3. **Task 72.4 — coerção primitivo→contract dentro de receiver lambda:** `this.show(42.0)` (método
>    irmão via `this`) era roteado pelo path "static-method" (get_expr com `Function.c_name`) que
>    usava só `coerceArg` — fat pointer com vtable `null` → `eiwa_to_string` dereferenciava o bit
>    pattern (`0x4045...`). O path agora constrói o fat pointer real via `coerceToContract`
>    (espelhando o path sibling).
> 4. **Task 72.2 — safe-calls encadeados `?.`:** builtins em receivers union/nullable
>    (`toString`/`toInt`/`toDouble` sobre `Int?`/`Double?`/`Bool?`/`String?`) agora são emitidos
>    por `emitUnionBuiltin` (null-check `?.` + desboxagem do variant + re-boxing do resultado), e
>    comparações `T? ==/!= scalar` usam `emitNullableScalarCompare` (null-check primeiro, para
>    `null` nunca igualar scalar zero).

- [x] **Task 72.1:** Corrigir resolução de campos do receiver em lambdas de receptor (`T.() -> Void`) no backend LLVM sem exigir `this.` (espelhar o ADR 31 / CTranspiler). Caso mínimo que falha hoje:
      ```eiwa
      type Box(val name: String, var count: Int = 0)
      fun runBox(init: Box.() -> Void) { val b = Box("x", 1); init(b) }
      fun main() { runBox { println(name); println(count) } }  // PropertyNotFound
      ```
      Com `this.` explícito compila e roda. Também quebra em lambdas de receptor aninhadas (padrão do Arest: `arest {}` → `routing {}` → `get("/") { }`).
- [x] **Task 72.2:** Corrigir safe-calls encadeados `?.` (ex.: `arguments["a"]?.asNumber()?.toInt()`). Hoje `PropertyNotFound`/ICmp verification error no LLVM; `!!` por valor presente e `?:` único funcionam.
- [x] **Task 72.3:** Adicionar teste de regressão em `samples/tests/` cobrindo campo `val` e `var` em receiver lambda simples e aninhado.
- [x] **Task 72.4:** Corrigir coação de primitivo → contract (`Stringable`/`SerdeValue`/etc.) **dentro de receiver lambda** no backend LLVM. Fora de lambda funciona; dentro de lambda, o fat pointer `{data, vtable}` não é construído e o valor cru do primitivo vira o `data` (segfault ao dereferenciar o bit pattern do double). Caso mínimo que falha:
      ```eiwa
      type Box(val label: String) {
          fun show(value: Stringable): String { return label + ":" + value.toString() }
      }
      fun runBox(init: Box.() -> Void) { val b = Box("x"); init(b) }
      fun main() {
          runBox {
              show(40.0 + 2.0)   // segfault: 0x4045000000000000 (bit pattern de 42.0)
          }
      }
      ```
      `show("ola")` (String) funciona mesmo no lambda — String já é ponteiro; só primitivos numéricos/bool quebram. É o que impede `respond(value: Stringable)` no Arest MCP (`McpCall.respond(a + b)`).
- [x] **Verify:** `samples/tests/receiver_lambda_fields_test.ei` (10 testes) cobre campo `val`/`var` simples e aninhado, captura por atribuição, coerção primitivo→contract (Double/Int/Bool), safe-calls encadeados e semântica null-check; suíte completa **94/94 PASSED** (LLVM único) + `zig build test` verde. **Nota:** `example/arest` não está neste repositório (extraído para repo próprio); os cenários `request.queries["name"]`, `arguments["a"]` e `McpCall.respond(a + b)` são cobertos pelos testes de regressão equivalentes.

---

### Phase 73: Incremental Object Cache & Fast `run` — Two-Unit Split (COMPLETED)
> **Contexto (2026-08):** O tempo de inicialização do `eiwa run` em projetos com dependências (`example/home`, `arest`, etc.) levava ~2.8s porque o compilador reprocessava, fazia typecheck e emitia IR LLVM para a árvore completa de dependências e stdlib do zero.
>
> **Resolução (Entregue em `perf/incremental-cache` — Fases B, A0, A1, A2, A3):**
> 1. **Cache de Binário Completo (A0/A1):** Execuções com fontes inalterados checam o hash da árvore de fontes e disparam o binário nativo em cache diretamente em **~0.01s - 0.02s (140x mais rápido)**.
> 2. **Separação de Emissão em Duas Unidades (A2/A3):**
>    - `deps.o`: Toda a Standard Library + dependências externas (`--module-path`, `arest`, `html`, `postgres`) são emitidas e cacheadas em `~/.eiwa/cache/objects/<hash>.o`.
>    - `entry.o`: Apenas o código do projeto do usuário é emitido em cada ciclo de edição.
> 3. **Resolução Determinística de Símbolos:**
>    - Helpers e intrinsics emitidos com linkage `internal` (evita `duplicate symbol`).
>    - Variáveis globais mutáveis de runtime (`eiwa_exception_stack`, `eiwa_active_exception`, `GC_init`) de posse exclusiva do `entry unit`.
>    - Inclusão de **Pool Signature** (nomes ordenados de `classes_ast`) no hash do `deps.o` para garantir vtables genéricas consistentes.
> 4. **Resultados:** Tempo de rebuild em edição caindo de 2.78s para **0.27s** (nível `go run`), com 95/95 testes passando na suíte de regressão.

- [x] **Task 73.1:** Implementar otimizações de hotpaths do emissor (Fase B — build ReleaseSafe por padrão, token index para reachability/vtables).
- [x] **Task 73.2:** Implementar infraestrutura de cache com SHA-256 e fast-path AOT para `eiwa run` (Fases A0/A1).
- [x] **Task 73.3:** Desacoplar emissão de objeto (`emitObjectFile`) e linkagem nativa (`linkObjects`) com arquivos temporários únicos por PID (Fase A2).
- [x] **Task 73.4:** Implementar split de emissão em duas unidades (`deps.o` × `entry.o`) com linkage `internal` para helpers e ownership de runtime no entry unit (Fase A3).
- [x] **Task 73.5:** Estabilizar vtables de genéricos com Pool Signature no hash do `deps.o` e validar suíte completa (95/95 PASSED).
- [x] **Verify:** `eiwa run` no projeto `home` inicializa em ≤ 0.1s (hit: ~0.01s / warm edit: ~0.27s).

---

### Phase 74: Compilação Incremental em Escala — Package-Level Cache & Export Data (FUTURE / BACKLOG)
> **Contexto:** Com a Phase 73, projetos pequenos e médios (até ~10.000 linhas) compilam no dev-loop em ~0.27s (onde o link físico de ~100ms é o teto). Conforme surgirem projetos de grande escala em Eiwa (30k a 100k+ linhas de código próprio), o `entry unit` começará a dominar o tempo de compilação.
>
> **Gatilho de Ativação:** Reabrir esta fase quando o tempo de rebuild do `entry.o` em projetos reais ultrapassar **0.8s - 1.0s** (projetos > 15.000 - 20.000 LOC de código do usuário).

- [ ] **Task 74.1: Particionamento Granular por Pacote/Diretório (Package-Level Cache):**
      - Em vez de $N$-way por arquivo individual (que sobrecarregaria o linker com centenas de arquivos `.o`), emitir e cachear **um `.o` por pacote/pasta** (modelo Go), mantendo a lista de objetos no linker entre 10 e 25 arquivos.
- [ ] **Task 74.2: Export Data Hashing (Assinaturas Públicas):**
      - Extrair e armazenar o hash apenas das declarações e assinaturas públicas exportadas de cada módulo.
      - Alterações em corpos de funções privadas ou comentários não invalidam os pacotes dependentes, eliminando re-typecheck e re-link em cascata desnecessários.
- [ ] **Task 74.3: Deduplicação de Monomorfizações com `linkonce_odr`:**
      - Com múltiplos pacotes de usuário gerando código separadamente, tipos genéricos monomorfizados de `classes_ast` instanciados em múltiplos pacotes devem ser emitidos com linkage `linkonce_odr` para fusão automática no link-time.
- [ ] **Task 74.4: Otimização de Linker Driver (`lld` / `mold`):**
      - Adicionar detecção e suporte opcional a linkers modernos ultrarrápidos (`lld` no Linux/Windows, `mold`) para reduzir o piso de linkagem de ~100ms para < 30ms em projetos com múltiplos pacotes.
- [ ] **Verify:** Projeto com 50.000+ LOC de código de usuário recompila e linka uma alteração pontual em ≤ 0.35s.

---
### Phase 75: `for` sobre `Map` / `MutableMap` (OPEN)
> **Contexto:** O `for` estilo lambda da Phase 71 (`for (xs) { it }`, `for (xs) { n -> }`, `for (xs) { i, n -> }`)
> só funciona com `Array` / `List<T>` / `MutableList<T>`. `Map<K, V>` e `MutableMap<K, V>`
> (`src/std/collections.ei`, hash table sobre `entries: List<Node<K, V>?>`) caem no erro do
> `inferForStmt` (`src/core/type_checker/infer_stmt.zig:104`):
> `TypeError: for loop iterable must be an Array or List`. O emissor LLVM
> (`src/backend/llvm_emitter/statement.zig:329`) também só sabe iterar o layout de buffer
> de array (slot 0 = size, slots 2.. = elementos).
>
> **Semântica alvo (mantém o índice natural do `for` Eiwa — sem desestruturação `(k, v)`):**
> ```kotlin
> for (map) { echo(it.key) }   // `it: Node<K, V>` transparente, sem `->`
> for (map) { entry -> println(entry.key.toString() + "=" + entry.value.toString()) }
> for (map) { i, entry -> println(i.toString() + ":" + entry.key.toString()) } // i: Int, entry: Node<K, V>
> ```
> * 1 param = `Node<K, V>` (acesso `.key` / `.value`), nas duas formas: `it` implícito transparente (`for (map) { echo(it.key) }`) ou nome explícito (`entry ->`).
> * 2 params (`i, entry ->`) = **índice de enumeração `Int` + `Node<K, V>`** — o primeiro slot continua sendo índice como em `List` (`i, item ->`); **não** há forma `(k, v)` porque ela colidiria com `(índice, item)`. Chave/valor via `entry.key` / `entry.value`.
> * `i` é o contador de iteração `0..size()-1` (ordem de visitação dos buckets/cadeias), não o bucket hash.
> * Mapa vazio = zero iterações; buckets `null` pulados; colisões percorridas via `Node.next`.
> * Suspensão (`sleepMs`/`yield`/`await`) no corpo segue o caminho `for`+suspend da Task 68.1.1.

- [x] **Task 75.1:** TypeChecker (`inferForStmt`): detectar `Map`/`MutableMap` (`GenericInstance.base_name` + fallback `Custom` como já feito para `List`), extrair `K, V`, definir bindings do escopo (1 param → `Node<K,V>`; 2 params → `Int` índice + `Node<K,V>`) e atualizar a mensagem de erro para `Array or List or Map`. **Implementado via desugar** para `while` aninhado sobre `entries.items` (zero-alloc, sem mudança no emissor/transform).
- [x] **Task 75.2:** Emissor LLVM (`statement.zig` `for_stmt`): **não precisou mudar** — o desugar do checker emite só `while`/`block`/decls já suportados (walk dos buckets + `null`-skip + cadeia `next`, bind do `Node` ou `índice + Node`).
- [x] **Task 75.3:** Coroutines transform (`coroutines_transform.zig` `for_stmt`): **sem mudança** — o desugar acontece antes da detecção, que enxerga só `while` (caminho `for`+suspend da Task 68.1.1 preservado). Detalhe: o avanço usa `__curr = __node.next` (get em val não-nulo) em vez de `curr!!.next` — get sobre resultado de `!!` em var boxeada quebra na re-inferência do estado resumido.
- [x] **Task 75.4:** Testes `samples/tests/for_map_test.ei` (12 testes): mapa vazio, 1 param (`entry.key`/`entry.value` + `it` transparente sem `->`, ex. `for (map) { echo(it.key) }`), 2 params (`i, entry ->` com índice `0..size()-1`), `MutableMap.put`/update, açúcar `["k" of v]` + `map[k]`/`map[k] = v`, `Map.freeze()`/`mut()`, `keys()`/`values()`, `sleepMs(1)` dentro de `task {}`.
- [x] **Task 75.6:** Views lazy `MapKeys<K, V>` / `MapValues<K, V>` + `keys()`/`values()` em `Map` e `MutableMap` (`src/std/collections.ei`): seguram o mesmo `entries` (sem cópia, live view — `size()` conta por walk); `for` sobre a view anda nos buckets direto (O(n) total, zero-alloc) com projeção `.key`/`.value` (`for (map.keys()) { k -> }`, `for (map.values()) { i, v -> }`).
- [x] **Task 75.5:** Docs/samples: forma Map em `docs/language_tour.md` (§3.1 + §7.2 com `for`, `keys()`/`values()`, exemplos verificados via `eiwac run`) + `samples/map_sample.ei` + ADR 63.
- [x] **Task 75.7:** `implement` explícito de `toString`/`hashCode` sobrevive à monomorfização (`src/core/type_checker/monomorphize.zig`): o filtro por nome da Phase 50 (intenção: só os auto-gerados) descartava também os explícitos — como templates genéricos retornam antes da síntese, só os explícitos eram atingidos e a síntese gerava o default por cima (ex.: `Node.toString` ignorado, saía `collections_Node_...(key=..., next=null)`). Agora o explícito é clonado e a síntese (`generateDefault*`) o respeita. Exceção: instanciações zumbi com type args não substituídos (`Node<T, Bool>` de defaults `= MutableMap()` em contexto genérico, detectados via `typeContainsGenericParam`: `GenericParam`/`Unknown`/`Custom` irresolvível) mantêm o strip antigo + default null-safe, pois seus corpos com `T` aberto quebram o emissor. Cobertura: `collections_test.ei` (formato exato, generics invertidos, cadeia via `next!!`) + `for_map_test.ei` (`entry.toString()`).
- [ ] **Task 75.8 (limpeza futura):** Fix raiz do `get` sobre `!!` na transform de corrotinas — `curr!!.next` com `curr` sendo `var` boxeada falha na re-inferência do estado resumido (`TypeError` em `inferGetExpr`), o que hoje exige o `val __node` intermediário no desugar do `for-map` (Task 75.3). Quando corrigido, simplificar o desugar (remover `__node`, avançar com `__curr!!.next`).
- [ ] **Task 75.9 (limpeza futura):** Não monomorfizar defaults com type params abertos — `= MutableMap()` dentro de `type MutableSet<T>` gera instanciações zumbi (`Node<T, Bool>`, `MapKeys<T, Bool>`, …) que hoje só sobrevivem via strip + default null-safe da Task 75.7. Quando a criação for suprimida/adiada, remover o `typeContainsGenericParam` e o caminho de exceção no `monomorphizeClass`.
- [x] **Task 75.10 (DONE 2026-10-05, lang-gaps #1):** `for` sobre Map com valor genérico (`MutableMap<String, MutableList<String>>`): o `indexOf("MutableList")` no `Custom` casava o argumento genérico *aninhado* e o `for` era tratado como `MutableList` (`Unresolved property 'list'`); o `indexOf("_MutableMap_")` do `mapForKind` também perdia nomes sem prefixo de módulo. Troca por match ancorado na posição 0 contra a base mangled do `alias_map` (`customIsBase`: exata ou `base_`-aplicada) — aninhado nunca casa. Cobertura: `samples/tests/for_map_generic_value_test.ei` (3 testes: iteração, key+value com `.size()`, índice+entry).
- [x] **Verify:** `for_map_test.ei` verde (13/13) + `for_map_generic_value_test.ei` (3/3) + `collections_test.ei` (16/16) + suíte completa (`eiwac test samples/tests`, 436 PASSED) e `zig build test` verdes sem regressão em `for_lambda_test` / `for_index_test` / `arrays_and_loops_test`.
---
### Phase 76: `for` como expressão (`List<T>`, estilo `.map`) (COMPLETED)
> **Status:** GREEN. Plano em `docs/plan_phase76_forvalue.md`, decisão em ADR 65,
> cobertura em `samples/tests/for_value_test.ei` (11 testes).
>
> **Semântica:** sempre `List<T>` (`break v` anexa e encerra, `break` bare devolve
> o prefixo); skip por null (corpo `Void` em posição de valor = erro dedicado);
> `if` sem `else` em posição de valor vale `T?` (conserto do `Void` calado —
> statement continua `Void`, regressão zero por construção); MVP sync +
> `List`/`Array` (Map e `task` = erro explícito).
>
> **Implementação:**
> - Parser cirúrgico: `for` em init de `val`/`var`, `return` e RHS (nunca
>   expressão geral — args, operandos e condições seguem rejeitando).
> - Checker: `markTrailingValue` (slots-valor locais, sem mudar assinaturas);
>   `T?` no `if`-valor (achata, Void Safety) + unificação `T/Null` no
>   `if`/`else`; `List<T>` via `makeListType` (igual ao literal); pós-passe de
>   `break v`; trailing `Void` estrito (só anotação `Void` explícita escapa).
> - Emissor: `emitForCollect` (buffer + `emitBufferPushRaw`/`wrapBufferAsList`
>   extraídos do literal/`push`, trailing avaliado uma vez); `break v` anexa
>   via `LoopFrame.collect`; `if`-valor sem `else` armazena `null`.
> - Transform: rejeição uniforme em `task` + guarda no desugar `for→while` +
>   erro na state machine.
>
> - [x] **Task 76.1:** investigação (slots, `List<T>`, push com realloc).
> - [x] **Task 76.2:** parser + flags `collect`/`is_value` (+ `clone`).
> - [x] **Task 76.3:** checker + rejeições Map/task.
> - [x] **Task 76.4:** emissor + extrações compartilhadas.
> - [x] **Verify:** `for_value_test.ei` 11/11 + suíte completa (**ALL 468 TESTS
>   PASSED**) e `zig build test` verdes; 4 negativas manuais (Map, task, corpo
>   `Void`, `break v` incompatível) + `for` aninhado + single-execution.

---

### Follow-ups Phase 76/78 & Known Gaps (OPEN)
> Consolidado da auditoria pós-76. Nada aqui quebra código existente; são
> extensões, cobertura e um bug pré-existente encontrado por probing.

- [x] **G1 — `if`/`when` em args de call com tratamento-valor:** `foo(if (c) { 1 })`
  com param `Int?` agora vale `T?` (`need = is_value or expected`, excluindo
  `Void` explícito — espelha a regra da lambda).
- [ ] **G2 — `for` como argumento de call:** `foo(for (xs) { it })` nem parseia
  (`Expected expression`). Fácil no futuro: só aceitar no parser, o `expected`
  já flui (igual G1).
- [ ] **G3 — Atribuição em membro com `for`:** `obj.x = for ...` (path `set_expr`)
  sem marking — cai em erro de compat. Mesmo tratamento dos slots.
- [ ] **G4 — `for`-valor sobre `Map`/`keys()`/`values()`:** append-adiado do
  `__brk_val` + `if (__brk_val != null)` no desugar da 75.
- [ ] **G5 — `for`-valor em `task {}`/`@Suspend`:** coletor como body field da
  state machine (hoje: `TypeError` uniforme).
- [ ] **G6 — Labels de `break` (`break@outer`):** aninhados hoje = mais interno.
- [ ] **G7 — `T` heterogêneo no collect:** união como elemento (hoje: primeiro
  tipo comum, como branches do `if`).
- [ ] **G8 — Mensagens cruas em `@Suspend fun`:** `CollectForInSuspendContext` /
  `BreakInSuspendContext` vazam o nome interno (em `task` já há mensagem dedicada).
- [ ] **G9 — Cobertura:** `for`-valor como trailing de `when`, `for`+`sleep` com
  `break` (68.1.1 × 78), `break`/`for`-valor em lambda aninhada dentro de `task`
  (passa por desenho — sem teste), `for` sobre `MutableList` em modo-valor.
- [ ] **G10 — `while` como valor:** fora de escopo por desenho (só `for` coleta).
- [x] **BUG (pré-existente, achado por probing — FIXED):** elvis com default
  escalar (`x ?: -1`, `d ?: 1.5`) quebrava o verifier (PHI misturava `ptr`
  boxeado com literal cru). Fix: o emissor entrega a base desembrulhada do
  checker (unbox no branch presente, `coerceArg` no fallback, tudo dentro dos
  branches para o PHI ficar no topo). Cobertura `samples/tests/elvis_test.ei`
  (5 testes: `Int`/`Double` presente+nulo, `String`, `?.` encadeado).
---
### Phase 77: analisar feature de dart para adicionar em eiwa
---
### Phase 78: Saída antecipada com `break` / `break v` (COMPLETED)
> **Status:** GREEN. `break` bare sai do `while`/`for` mais interno; `break v`
> sai da lambda com valor (substituto do `return` proibido pelo ADR 53);
> `break v` em loop-statement é checado e descartado (ponte para o `for` com
> valor da Phase 76). Só síncrono: `break` em `task {}` = erro. Sem `continue`
> (decisão de escopo: `if`/`else` cobre o caso).
>
> **Semântica:**
> - `break` bare só em `while`/`for` (mais interno; sem labels nesta fase);
>   fora de loop/lambda = `TypeError`.
> - `break v` em lambda: valor compatível com o retorno inferido/esperado
>   (checagem no fim da inferência); `break` bare em lambda exige lambda `Void`.
> - `break` em `task {}` = `TypeError` uniforme, mesmo sem pontos de suspensão
>   (aceitar ali quebraria ao adicionar um `sleep` depois).
> - `return` em lambda continua proibido (ADR 53, sem mudança).
>
> **Implementação:**
> - Lexer `kw_break`, AST `break_stmt{value, is_lambda_break}`, parser
>   (`breakStatement`, mesmo padrão do `returnStatement`).
> - Checker: flag `is_loop_boundary` no `Scope` (innermost wins em
>   `inferBreakStmt`); `checkLambdaBreaks` no fim da lambda; desugar `for-map`
>   ganha flag `__brk` (`{__brk = true; break}` + `&& !__brk` no bucket-walk,
>   pois o `br` do emissor só sairia do `while` interno da cadeia).
> - Emissor LLVM: pilha de `after_bb` por função (global, com chave no
>   `func_val`); `break v` em lambda baixa como `ret` via helper compartilhado
>   com `return`; transform rejeita `break` em task (`BreakInSuspendContext`) e
>   no choke point `rewriteTaskCall` (erro uniforme com mensagem dedicada).

- [x] **Task 78.1:** `break` bare em `while`/`for` (+ `it`, índice, aninhados, Map).
- [x] **Task 78.2:** `break v` em lambda (+ trailing-expression intacto, `break v` descartado em loop).
- [x] **Task 78.3:** Negativas: break fora de loop, break em task, `break v` incompatível, `return` em lambda (regressão ADR 53).
- [x] **Verify:** `break_test.ei` 9/9 + suíte completa (`./bin/eiwac test samples/tests` → **ALL 457 TESTS PASSED**) e `zig build test` verdes, sem regressão.
---
### Phase 79: if com blocos retorna valor (estilo Kotlin)
> **Status:** GREEN (2026-09-11). `val x = if (c) { v1 } else { v2 }` retorna a
> última expressão do bloco executado, como em Kotlin.
>
> **Causa raiz (validada no RED):** o Parser cria branch `{ ... }` como nó
> `.block`, e o `inferIfExpr` (`src/core/type_checker/infer_stmt.zig`) inferia
> o branch via `inferNode` → `checkBlock`, que **sempre retorna `Void`**. O
> `when` não tinha esse bug (`inferBlockAsExpression`); o emissor LLVM já
> estava pronto (`emitBlockOrExpr`).
>
> **Regras implementadas (Task 79.1):**
> - Branch em bloco vale a última statement (`inferBranchAsExpression` /
>   `inferBlockAsExpression` compartilhados com o `when`, que teve sua cópia
>   privada removida — `if` e `when` concordam).
> - Branch que diverge (`return`/`throw` como última statement) é `Nothing`:
>   não participa da compatibilidade (ex.: `takeIf` em `std/core.ei`,
>   `if (p(this)) { return this } else { return null }`, que quebrava o build
>   do stdlib no primeiro GREEN).
> - Com `expected_type` (`val x: String = if ...`), cada branch é checado
>   contra o tipo esperado com erro preciso.
> - Sem tipo esperado e branches incompatíveis → `Void` (Kotlin: `Unit`), sem
>   erro: `if` statement idiomático (`skipWhitespace` em `std/json.ei` tem
>   branches terminando em assignments `Int` vs `Bool` — como assignment em
>   Eiwa retorna valor, exigir compatibilidade quebraria todo `if` statement).
>   O mau uso como valor ainda falha downstream (o `Void` inferido não casa
>   com uso anotado).

- [x] **Task 79.0 (RED → GREEN):** Suíte `samples/tests/if_expr_test.ei` (12 testes):
  `if` com blocos retorna `String` (true/false), retorna `Int`, bloco
  multi-statement usa a última expressão, `if` aninhado, `if` com blocos em
  posição de `return` (`fun` top-level — sem `fun` local, cf. Phase 67),
  formas mistas (bloco × expressão, validadas: antes falhavam em *compile time*
  com `incompatible types: Void and String`), `else if` encadeado, tipo
  esperado anotado (`val n: Int = if ...`); guards: `if` statement sem `else`
  e expressão sem chaves (`when_test.ei:86`).
  Verify: `./bin/eiwac test samples/tests/if_expr_test.ei` → **12 passed, 0 failed**.
- [x] **Task 79.1:** Checker — `inferIfExpr` infere branches em bloco como expressão
  (regras acima). `checkBlock` (blocos como statement) inalterado: `if` sem
  `else` continua `Void`.
- [x] **Task 79.2 (follow-up, gap pré-existente do transform — DONE via F2, 2026-10-20):**
  trailing `if`-valor em `task {}` devolvia zero silencioso (gate `isValueStatement`
  não reconhecia `if`/`when` como valor). Mesmo fix do F2; cobertura em
  `task_trailing_value_test.ei`.
- [ ] **Task 79.3 (follow-up, achado na 97):** ternário com ramos incompatíveis
  infere o primeiro ramo (`val s = if (c) A() else B()` tipa `A`; `s is B`
  responde `true/true` via heurística em vez de erro). Covaria com a frouxidão
  da Task 95.6; unificação correta exigiria tipo união + coerção dos ramos.
- [x] **Verify 79:** `if_expr_test.ei` 12/12 + suíte completa
  (`./bin/eiwac test samples/tests` → **ALL 448 TESTS PASSED**) e
  `zig build test` verdes, sem regressão.
> **Notas de investigação:** `{ "a" }` solitário é lambda, não bloco aninhado —
> `.block` só existe em posições estruturais, então não há caso "bloco trailing
> aninhado" a tratar (tentativas de recursão checker/emissor revertidas).
---
### Phase 80: Boxing de escalares anuláveis (`Int? == 0` colide com `null`) (COMPLETED)
> **Status:** GREEN (2026-09-13/14, branch `fix/nullable-scalar-zero`). Representação
> **heap-box estilo JVM**: todo escalar com alvo `Int?`/`Bool?`/`Double?` é boxeado
> numa célula de 8 bytes via GC_malloc (bits do valor); `null` continua ponteiro
> nulo. Sem colisões para nenhum valor (uma tentativa intermediária com sentinela
> `(ptr)0x8` foi descartada: colidia com o literal `8` — verificado por teste RED).
>
> **Semântica de `!!`:** null-safe — `null!!` produz o valor zero em vez de falhar
> (desvio documentado do Kotlin, que lançaria NPE; o emitter não tem trap de NPE
> e o fluxo silencioso é exigido pelo machinery de `task.result!!` em tasks sem
> retorno). Unbox de null nunca falta; unbox só acontece após null-check ou via
> `!!`/comparações que tratam null primeiro.
>
> **Pontos instrumentados:** `boxNullableScalar`/`unboxNullableScalar`/
> `unboxNullableScalarOrZero`/`scalarBitsToVariant`/`nullableScalarVariant`/
> `coerceToNullableScalar`/`isNullableSource`/`unboxScalarOperand`
> (`expression.zig`); unbox roteado por tipo-fonte em `unboxUnionVariant`,
> elvis, `emitUnionBuiltin` (resultado `toInt` usa variante `Int`),
> `emitNullableScalarCompare`, normalização de binops, `as`-casts,
> value-cases de `when` (semântica null-first via `emitNullableScalarCompare`);
> produtores em `var_decl`, `return`, `storeBlockOrExprResult` (ramos if/when),
> short-ternary sem `else` (ramo ausente vira null real), for-collect,
> array literals (flag nos elementos em `infer_literal.zig`),
> call args (via `expected_type` do checker + wrapper no `emitExpression`),
> `set_expr` (flag `box_nullable_scalar` marcada no `inferSetExpr`).
> Cobertura: `samples/tests/nullable_scalar_zero_test.ei` (17 testes: zero vs
> literal vs `null` para `Int?`/`Bool?`/`Double?`, `==`/`!=`, `!!`, `?:`, `?.`,
> params, returns, `?.toInt()`, `try { 0 }`, valores 8/negativos/grandes,
> receivers de método, `when`, `as`, containers, array literals).
>
> **Bônus:** `try { 0 }` (Phase 81) agora retorna `0` em vez de `null`.
>
> **Limites conhecidos (follow-ups, sem impacto na suite — 549 verdes):**
> `print(x)`/`"${x}"` de escalar nullable via dispatch de contrato passa o box
> como `this` (imprime endereço em vez do valor — corrigir exige unbox nos
> receivers de método/fat-ptr de contratos); `Map<K, Int?>` com valores zero
> já era rejeitado pelo checker na main (pré-existente, fora do escopo);
> uniões gerais (`String | Int`) mantêm value-in-pointer legado de propósito.
>
> **Bug original (histórico):** escalares anuláveis usavam boxing direto
> `IntToPtr`/`PtrToInt`, de modo que o valor `0` boxeava para ponteiro nulo.
> `emitNullableScalarCompare` checava `IsNull` primeiro, então `Int?(0) == 0`
> era `false` e `Int?(0) == null` era `true`. Workaround antigo (`!!`) nos
> testes de `byName` mantido (inofensivo).
>
> **Follow-ups de hardening do backend (dívidas da ADR 66, sem impacto no verde atual):**
> - [ ] **H1 — `emitEnumList` assume o layout de `List` na mão:** usa o struct
>   genérico (`collections_List`/`List`) ou um struct anônimo `{ptr}` de fallback,
>   com alloc hardcoded de 16 bytes para um struct de 1 campo — em vez do tipo
>   monomorfizado real (`collections_List_TaskState`) via `wrapBufferAsList`.
>   Funciona (offset do campo 0 é sempre 0, over-alloc é inofensivo no GC), mas
>   quebra silenciosamente se `List` ganhar um campo antes de `items`. Fix:
>   threadar o nome mangled do `List<Enum>` até o emissor. (`core.zig`)
> - [ ] **H2 — Unwraps `.?` que viram panic do compilador:** `emitEnumByName` usa
>   `LLVMGetNamedFunction(mod, "eiwa_string_equals").?` e
>   `self.structs.get(enum_name).?` — uma futura reordenação das passes
>   transforma isso em crash em vez de erro diagnosticado. Fix: `orelse return
>   error.*` como no resto do arquivo. (`core.zig`)
> - [ ] **H3 — `customEqualsClass` com lista fechada de prefixos:** o fix do
>   falso-positivo (`List_TaskState` casando `TaskState`) restringiu o fallback
>   a match exato + prefixos conhecidos (`collections_`, `serde_`, …). Um `type`
>   de usuário em módulo customizado com `equals` próprio pode não ter o dispatch
>   reconhecido (cai em comparação de ponteiro). Sem cobertura hoje; documentar
>   se alguém reportar `equals` ignorado em projeto multi-arquivo.
>   (`expression.zig`)
---

### Phase 81: `try` como expressão (`T?`, estilo `runCatching {}.getOrNull()`) (GREEN)
> **Status:** GREEN. Plano em `docs/plan_phase81_tryvalue.md`, decisão em ADR 67,
> cobertura em `samples/tests/try_expression_test.ei` (8 testes).
>
> **Semântica:** só bare `try` sem `catch` vira expressão — `val r: T? = try { f() }`
> (sucesso → trailing, exceção → `null`, achata `T??`, corpo `Void` = `TypeError`);
> statement continua `Void` (regressão zero); `try/catch` em valor e try-valor
> em `task {}` = `TypeError` explícito (follow-ups).
>
> **Implementação (desvio do plano: expressão primária, não slots):**
> `try` entrou como expressão primária ao lado de `if`/`when`
> (`expression.zig`), não nos slots cirúrgicos do `for` — assim compõe em
> parênteses/aninhamento de graça e o checker decide via `need`
> (`is_value` ou `expected` não-`Void`, espelho do `if`). `markTrailingValue`
> propaga para `try` e seu corpo; `clone` preserva `is_value` (`if`/`when`
> também, de brinde) e clona `try` profundo. Emissor: moldura
> `setjmp`/`longjmp` com slot `res` (`emitBlockOrExpr` no `try.body`,
> `null` no caminho `catch`); `try` `Void` como trailing delega ao statement.
> Transform rejeita try-valor em `task` uniformemente (espelho G5/78).
> O LHS do elvis conta como slot-valor (`try { f() } ?: fallback` funciona;
> demais operandos/binários e ramos de ternário continuam fora).
>
> - [x] **Task 81.1:** parser + flag `is_value` (+ `clone`).
> - [x] **Task 81.2:** checker + `T?`/flatten/Void-error + rejeição catch-valor.
> - [x] **Task 81.3:** emissor valor (slot + null no catch path).
> - [x] **Task 81.4:** transform (rejeição task) + docs `language_tour.md §6.4`.
> - [x] **Verify:** `try_expression_test.ei` 8/8 + suíte cheia
> (**ALL 485 TESTS PASSED**) e `zig build test` verdes; 3 negativas manuais
> (corpo `Void`, catch-valor, try-valor em `task`) + `return`/atribuição-RHS.
> - [x] **Cleanup pós-GREEN:** frame `setjmp` compartilhado
> (`emitTryBegin`/`emitTryPop`) + walkers de task unificados
> (`taskNodeHas(node, kind)` — `break`/`collect_for`/`try_value`).

---

### Follow-ups Phase 81 & Known Gaps (OPEN)
> Nada aqui quebra código existente; são extensões e um bug pré-existente
> exercitado pelo feature (mesmo modelo do consolidado pós-76).

- [x] **F1 — `try/catch` como expressão com fallback (DONE 2026-09-16):** `val r = try { a } catch { b }`
  com unificação `T` (checker `unifyTryCatchBranch`/`nullableTryBranch` em `infer_stmt.zig`;
  emissor `emitTryCatches` compartilhado statement/valor em `statement.zig`; dispatch por
  tipo + `catch (e: T)` + `catch {}` + rethrow sem match; `Null` absorve em `T?`; ramos
  divergentes (`return`/`throw`) excluídos; `Void` = `TypeError`). Cobertura
  `try_expression_test.ei` (+6 testes: fallback, var tipada, multi-catch, Int, Null, rethrow).
- [x] **F2 — try-valor em `task {}` (DONE 2026-10-20):** raiz era o gate
  `isValueStatement` (`coroutine_syntax.zig`) — trailing `if`/`when` não eram
  reconhecidos como valor, então `buildCompletionStmts` nunca armazenava
  `this.task.result` (silent-zero no `await`; o hang original de 2026-09-16 já
  não reproduzia — shapes diretos falham alto via `taskNodeHas`). Achado extra:
  `when`-valor + subject `try`-elvis dava ramo errado só em `task` (P3). Fix:
  `.if_expr`/`.when_expr` no gate (emitem inline no done state, sem split) +
  erro loud dedicado p/ suspensão dentro do trailing (`suspend call in task
  result value...`, espelho G8); `try`/`for`-valor mantêm as rejeições
  dedicadas (res-slot/collect entre estados seguem não-implementados).
  Cobertura `task_trailing_value_test.ei` (6) + `task_trailing_suspend_xfail_test.ei`.
  Bônus: fecha o 79.2 (trailing `if`-valor em `task`). Suíte 902/902.
- [ ] **F3 — `try` como operando geral:** ramos de ternário e operandos
  binários (exceto LHS do `?:`, que conta como slot-valor) continuam fora;
  `obj.x = try {...}` não verificado.
- [ ] **F4 — Cobertura `T` contract/genérico:** `val r: Drawable? = try {...}`
  sem teste (emissão via fat pointer não exercitada).
- [x] **BUG (pré-existente, Phase 80 — CONFIRMADO via try, FIXADO na Phase 80):** `try { 0 }` retornava
  `null`: escalar zero boxeava para ponteiro nulo, indistinguível de exceção
  (`Int?(0)`, `Bool?(false)`, `Double?(0.0)`). Com o zero-sentinel da Phase 80,
  `try { 0 } == 0` passa (cobertura em `nullable_scalar_zero_test.ei`).

### Phase 82: `this` em default initializers de extension functions (COMPLETED)
> **Status:** COMPLETED (2026-09-16, working tree limpa na `main`). TDD RED →
> GREEN em `samples/tests/default_params_test.ei` (8 testes).
>
> Surgiu ao escrever testes de default params em extensões
> (`samples/tests/default_params_test.ei`, "should use default arguments in
> extension functions").
>
> **Causa:** o checker resolve os defaults do param fora do scope do receiver
> (`resolveCallArguments` em `infer_call.zig` clona o initializer e infere no
> scope do **call site**, onde `this` não existe). Confirmado que métodos
> comuns de `type` tinham o mesmo problema (`this.field` em default).
>
> **Fix (Kotlin-like):** no fill de defaults, quando a chamada é member call
> (`callee` é `get_expr`), `this` é substituído pela expressão do receiver
> via `substituteParam` (que já clona o replacement e para em fronteiras de
> lambda — `this` dentro de lambda aninhada mantém seu próprio significado).
> Free functions não têm receiver e mantêm o comportamento anterior; o erro
> de declaração (`this` fora de método/extensão) continua falhando alto no
> `inferFunDecl`, sem código silenciosamente errado em métodos estáticos de
> `object`.
>
> **Verificação (2026-09-16):** guardrail reativado (`code: Int = this.code` +
> `OnboardingError(7)` → `"E7E"`, provando leitura do receiver e não literal);
> novo teste `should use this defaults in type methods`; `default_params_test.ei`
> 8/8 + suíte completa **ALL 595 TESTS PASSED** + `zig build test` exit 0.
>
> **Gap pré-existente encontrado (fora de escopo, sem relação com o fix):**
> leitura de propriedade de `type` em top-level retorna lixo
> (`val error = OnboardingError(7); print(error.code)` → `-7998388550200493059`),
> sem defaults/extensões/`this` envolvidos — reproduzido idêntico na main limpa
> (stash + rebuild). Provável codegen do hybrid main (Phase 22), não do
> mecanismo de defaults. Registrar como fase futura se confirmado o impacto.

### Phase 83: Visibilidade de extension functions por import (COMPLETED)
> Hoje qualquer extensão de qualquer módulo do build ficava visível em todos os
> call sites, mesmo sem `import` — diferente do Kotlin, onde extensões precisam
> ser importadas (ou estar no mesmo arquivo/pacote).

- **Causa:** o fallback de registry em `infer_member.zig` e em `infer_call.zig`
  (default params) varria `registry.modules` inteiro sem verificar a lista de
  imports do módulo chamador.
- **Fix:** novo registro `imported_extension_names` no `TypeChecker`, populado
  no processamento de imports (`infer_decl.zig`): imports não-destruturados
  tornam visíveis as extensões locais do módulo; destruturados tornam visível
  o nome importado. Implicit std imports passam pelo mesmo caminho, então
  `std.*` continua funcionando. Os fallbacks cross-module agora só consideram
  nomes importados; uso sem import gera erro com hint do módulo de origem.
- **Validação:** suíte completa 516/516 verde sem ajustes; repro manual
  (`import { User }` sem `greet`) agora falha com
  `Extension function 'greet' exists in module '...' — add it to your imports.`

### Phase 84: `Map` com valor nullable — `contains` confunde `null` com chave ausente (COMPLETED)
> **Status:** COMPLETED (2026-09-16, working tree limpa na `main`). Cobertura
> promovida de `samples/tests/map_nullable_xfail_test.ei` (XFAIL) para
> `samples/tests/map_nullable_test.ei` (3 testes, todos verdes).
> Suporte `*_xfail_test.ei` mantido no harness em `src/main.zig` (XPASS falha
> o build para forçar a remoção do marker).
>
> **O bug (era):** `MutableMap<String, Int?>` compilava, `put`/`get` funcionavam
> (inclusive `get("a") == 0` graças ao heap-box da Phase 80), mas
> `put("b", null)` seguido de `contains("b")` retornava `false` —
> `contains(key)` era implementado como `get(key) != null`
> (`src/std/collections.ei`), então valor `null` era indistinguível de chave
> ausente.
>
> **Fix (só-stdlib, sem compilador):** `Map.contains` e `MutableMap.contains`
> agora caminham os buckets comparando chaves (mesmo walk do `get`: hash →
> index → cadeia `next`), retornando `true` no match independente do valor.
> Cobertura extra: chave ausente (`!contains("c")`) e `Map` imutável via
> `freeze()` com valor `null`.
>
> **Verificação (2026-09-16):** `map_nullable_test.ei` 3/3 + suíte completa
> **ALL 594 TESTS PASSED** (XFAIL restante: só `nullable_arg`) +
> `zig build test` exit 0. Nota: stdlib é `@embedFile` no binário — a mudança
> exigiu `zig build` antes de validar.
>
> **Mensagens fantasmas ELIMINADAS (2026-09-14):** compilar esse teste imprimia
> dois `error:` que não abortavam o build. Causas, ambas corrigidas:
> 1. `serdeFields` chamava `.toString()` direto em valor genérico `V`
>    (`collections.ei:237`) — fix de 1 linha: `curr!!.value?.toString() ?: "null"`.
> 2. Inferência de type-args de construtor genérico a partir do nome mangled
>    (`infer_call.zig`): strip manual do sufixo `"Opt"` destruía a nulabilidade
>    (`String_IntOpt` → `String_Int`), gerando "Expected Node.. but found Null"
>    no `push(null)` dos buckets. Removido — `resolveTypeName` já trata `"Opt"`
>    com precedência para tipos reais (`ThreadOpt`). Posições bogus
>    (linhas da stdlib atribuídas ao entry) sumiram junto.
> Verificado idêntico na main limpa antes do fix: pré-existente, sem relação
> com Phase 80 (`MutableList<Int?>` funciona totalmente).

### Phase 85: Build falha em stub — IR inválido substituído silenciosamente (issue #5) (COMPLETED)
> **Status:** COMPLETED (2026-09-16, fix em `05fd76c` sobre o RED `d008b62`;
> working tree limpa na `main`). Cobertura TDD em
> `samples/tests/issue5_stub_invalid_ir_test.ei` (10 testes).
>
> **O problema (eiwa-lang/eiwa#5):** o release build emitia erros de verificação
> LLVM para funções da stdlib, dizia explicitamente que elas viraram stub, e
> ainda assim reportava build com sucesso — binário "válido" com implementações
> de mentira (ex: `"hello".equals("hello")` retornava `false`).
>
> **Causas-raiz corrigidas:**
> 1. `String.equals` (`icmp eq i32 %ffitmp, i64 0`): o `==` não coagia larguras
>    de int (FFI `strcmp` retorna C `int`/i32, literal Eiwa é i64). Novo
>    `coerceIntWidths` (`expression.zig`): i1→zext, demais→sext; no-op em
>    larguras iguais (zero instruções extras no caminho comum).
> 2. `Int.toDouble`/`Double.toInt`/`Double.hashCode` (`sitofp`/`fptosi ptr`):
>    receivers `this` são declarados `ptr`; casts `as` e fast paths não
>    recuperavam o valor. Novo dispatcher único `scalarOperandToRaw`
>    (`expression.zig`): cells nuláveis via unbox null-safe (null→zero),
>    resto via PtrToInt; helpers compartilhados `emitIntToDouble`,
>    `emitDoubleToInt`, `lowerScalarHashCode` (unificam `as` + fast paths de
>    get/call, eliminando 6 arms duplicados de hashCode).
> 3. `strcmp` declarado 2× com tipos diferentes (helper i32 × FFI i64 do std;
>    vencia quem declarasse primeiro): trunc order-safe no helper.
> 4. `PropertyNotFound` em `*_toString`/`*_hashCode` (`IntVar`, `RawMutex`,
>    `Thread`, `Atomic*`, `CString`, `StackTask`, ...): `type Pointer` não
>    declarava os métodos (regra: toda API user-space em `src/std/`) —
>    declarados `toString`/`hashCode` em `src/std/core.ei`; gerador pula props
>    sem dispatch no emissor (`Void?`, unions multi-variante) via
>    `propSkippedInGeneratedBody` (`infer_decl.zig`).
> 5. `FunctionNotFound` (`pthreadCreate`, `getCores`, `entrySize`, `resolve`):
>    emissão Pass 2 de `object` não tinha o guarda `matchesTarget` que a
>    declaração (Pass 1c) tem — membros de plataforma errada tentavam corpo sem
>    declaração. Guarda espelhada.
> 6. Comparações `Bool?` (`icmp eq i1 vs ptr`, stubs de `__TaskBlock`):
>    `emitNullableScalarCompare` não reduzia o lado escalar `Bool` a i1.
> 7. Diagnóstico amigável (pedido do usuário, não da issue): o erro inicial
>    listava símbolos mangled sem posição (`html_BodyBuilder_renderCollageGrid`).
>    Cada stub agora guarda nó AST + erro + lookup que falhou
>    (`last_failed_lookup` nos 4 sites de `PropertyNotFound`); o relatório usa
>    o **mesmo template do checker** (`diagnostics.printDiagnostic`, mesmas
>    cores/caret/`help:`) — `could not resolve 'size'` no ponto de uso com
>    snippet, ou `could not compile 'X'` por função (severidade `.ice` em bug
>    do compilador). `diagnostics.sourceLine` extraído como helper
>    compartilhado (antes duplicado no emissor).
>
> **Mudança de comportamento (o pedido central da issue):** stub de função
> alcançável agora **falha o build** — `stubbed_functions` (`core.zig`)
> registra todo fallback e o fim do Pass 2 retorna `error.LLVMCodegenFailed`
> (exit 1, nomes listados; `main.zig` trata como erro com diagnóstico próprio).
>
> **Verificação:** suíte completa 551/551 com fail-loud ativo (= zero stubs) +
> `zig build test` exit 0 + release build com valores corretos
> (`equals=true`, `toInt=42`, hash real). Performance intacta: micro-benchmark
> release 0.03s antes/depois; loop do usuário gera IR idêntico (instruções
> novas só nos corpos que antes eram inválidos).
>
> **Re-verificação (2026-09-16):** `issue5_stub_invalid_ir_test.ei` 10/10 +
> suíte completa **ALL 592 TESTS PASSED** (XFAILs esperados: `map_nullable`,
> `nullable_arg`) + `zig build test` exit 0, com fail-loud ativo (= zero stubs).
>
> **Dívidas restantes (follow-ups, não bloqueiam):**
> - [x] Wrapper C `eiwa_strcmp` retornando `int64_t` + `@Alias` no std (DONE):
>   `src/runtime/third_party/eiwa_string/` + `@Source`/`@Header` no
>   `lib NativeString`; helper `eiwa_string_equals` chama `eiwa_strcmp`
>   (declaração única i64, trunc deletado). Bare `strcmp` nunca mais é
>   declarado pelo compilador. Cobertura: `equals` exato + suíte verde.
> - Dispatch de union multi-variante/`Void` para `toString`/`hashCode` no
>   emissor (o gerador hoje omite esses campos; chamada explícita do usuário
>   continua falhando alto).
> - Tensão `unboxScalarOperand` (raw→LOAD) vs PtrToInt — caminho morto,
>   documentado no código; não mexer sem caso reprodutível.
> - [x] Helper compartilhado para os aliases escalares (DONE):
>   `isScalarName`/`isScalarType`/`scalarMangled` em `types.zig`; ~15 sites
>   em `expression.zig` convertidos (incluindo `concreteCNameForVtable` e a
>   deleção dos closures `is_int_type`/`is_double_type`). Sites com forma
>   divergente (switch com `.Null`, checks de contrato com `endsWith`)
>   mantidos. Unificação amplia match `std_core_*` onde faltava (correto:
>   é o mesmo tipo).
> - [x] Tipos renderizados como dump de debug nas mensagens (DONE): causa raiz
>   era o Zig 0.16 — `{}` nunca despacha para método `format` (só `{f}` chama
>   `value.format(w)`, provado com teste mínimo). Migradas ~175 mensagens do
>   checker de `{}` para `{f}` onde o arg é `EiwaType` (contagens/índices/erros
>   mantêm `{}`/`{d}`; compilador acusa qualquer site errado). Agora
>   `Persona?`, `Expected String but found String?`, `String | Int`.
>   Nomes `Custom` exibem short name sem prefixo snake_case de módulo
>   (`persona_dtos_PersonaResponse?` → `PersonaResponse?`, via `shortName`:
>   corta segmentos minúsculos até o primeiro PascalCase; sem underscore ou
>   sem segmento maiúsculo mantém o nome cheio). Cobertura: unit test
>   `shortName` em `type_system.zig` + repro cross-module.
> - [x] Warnings 91.9 silenciam em clones monomorfizados (DONE): corpos
>   genéricos são re-inferidos por instanciação, poss. no checker de outro
>   módulo com arquivo/posição trocados — warnings ali confundem (erros
>   continuam disparando). Via `monomorph_depth` no checker (mesmo padrão do
>   `speculative_depth` pré-existente).

### Phase 86: View `MutableList` → `List` na borda de chamadas (segfault em projeto real) (COMPLETED)
> **Status:** COMPLETED (fix `5474b9a` de 2026-09-14; working tree limpa na `main`).
> Cobertura: `samples/tests/nullable_chain_test.ei` (2 testes, era xfail com
> segfault) + `samples/tests/mutable_list_view_test.ei` (4 testes).
>
> **Sintoma:** segfault no JIT (endereço constante com bytes de string) ao
> passar `MutableList<Post?>` onde se espera `List<Post?>` — forma real:
> `p?.mediaUrl?.optimizeMedia(600) ?: ""` com `p` de for-lambda sobre a lista.
> Em AOT o mesmo shape deu ICE de verificação; sem elvis/`+` passava.
> Pré-existente na main limpa (não regressão).
>
> **Causa-raiz:** layouts diferentes (`MutableList{list: List}` vs
> `List{items: NativeArray}`) com ponteiro passado cru — o callee lia o campo
> errado (lixo/crash). O checker aceita porque `isCompatible` compara pares
> `GenericInstance` só pela tag, sem `base_name`/args.
>
> **Fix:** conversão para view no emissor — passa o campo `list` (índice por
> nome, verificado no mapa de structs; sem isso, comportamento antigo). View
> viva com backing compartilhado (estilo Kotlin). Ligado em: args de chamada
> (caminhos direto + método), inicialização de `val` e `return`
> (`coerceCollectionArg`, `mutableListView`, `callParamType` em
> `expression.zig`). Nuláveis passam intocados (exigem branch).
>
> **Verificação:** 557/557 + `zig build test` exit 0; release nativo correto.
> **Re-verificação (2026-09-16):** `nullable_chain_test.ei` 2/2 +
> `mutable_list_view_test.ei` 4/4 + suíte completa **ALL 592 TESTS PASSED** +
> `zig build test` exit 0.
>
> **Dívidas restantes:**
> - Apertar `isCompatible` para `GenericInstance` (exigir `base_name` + args;
>   hoje `List<Int>` × `Map<String>` passa!) — sem isso, pares incompatíveis
>   continuam aceitos e a view pode mascarar.
> - `MutableList?` → `List?` (nulável exige branch null-safe).
> - Mensagem `Undeclared function 'f'` para mismatch de argumento (existe a
>   função; o argumento não conforma) — enganosa, pré-existente.

### Phase 87: Shadowing top-level & top-level nos testes (COMPLETED)
> **Status:** COMPLETED (2026-09-16). TDD RED → GREEN em
> `samples/tests/toplevel_shadow_test.ei` (teste REAL, quebrava o gate alto
> via `*[FAIL] (no tests ran)`).
>
> **O bug:** `val error` no top-level perdia para `fun error(msg: String): Void`
> (`std/exceptions.ei`, import implícito):
> - run (SILENT): o identificador resolvia para a função; `error.code` lia de
>   um function pointer (`-7998388550200493059`); até `val error = 7` imprimia
>   um endereço (`4475610336`). Prova de que era só o nome: `err` → 7.
>   (Shadowing em bloco sempre funcionou — cf. `shadow_test.ei`.)
> - test: zero testes executavam, exit 0 — e o harness contava 0/0 como verde.
>
> **Causas-raiz (3):**
> 1. Checker — `inferIdentifier` (`infer_expr.zig`): `is_local` exigia
>    `parent != null`, então variável do escopo raiz mantinha o
>    `resolved_c_name` do `alias_map` (nome mangled da FUNÇÃO sombreada); o
>    emissor caía no fallback `LLVMGetNamedFunction` e lia `.code` do ponteiro
>    da função.
> 2. Emissor (test mode) — `eiwa_test_main` nunca chama `main`, e cada
>    `eiwa_test_N` ganhava escopo zerado: bindings top-level invisíveis
>    (`VariableNotFound`) e efeitos perdidos.
> 3. Harness (`main.zig`) — filho sem `[SUMMARY]` + exit 0 contava como verde.
>
> **Fix:**
> - Checker: variável com `var_decl` próprio sem `resolved_c_name` sempre
>   sombreia, em qualquer profundidade; alias legado só para nós sem `var_decl`
>   (importados/sintéticos). Membros de `object` (globais reais, com `resolved_c_name`
>   próprio) e o path `is_class_property` intactos.
> - Emissor: Pass 3 (`main` sintetizado, morto em test mode) pulado quando
>   `is_test_mode`; Pass 4 emite o top-level no início de CADA teste (setup
>   hermético, locals próprios por teste — espelha o Pass 3 do run).
> - Harness: exit limpo com zero testes executados = `*[FAIL] (no tests ran)`.
>
> **Verificação (2026-09-16):** `toplevel_shadow_test.ei` 1/1 + repros run
> (`error.code`, `val error = 7`, `err`) → 7 + suíte completa
> **ALL 596 TESTS PASSED** + `zig build test` exit 0.
>
> **Follow-ups:**
> - `eiwac test <arquivo-avulso>` em arquivo zero-testes ainda sai silencioso
>   (o check `no tests ran` vive no modo diretório, o gate).
> - Referência bare a função como valor (`val f = error`) agora falha alto em
>   vez de resolver silencioso (loud > silent; sem cobertura — ninguém fazia).

### Phase 88: Renomear palavra reservada `break` → `leave` (COMPLETED)
> **Status:** COMPLETED (2026-09-17, decisão em ADR 69). Hard break sem alias:
> `leave`/`leave v` substitui `break` em todos os sentidos; `break` volta a ser
> identificador válido (`val break = 1` compila). Semântica das Phases 76/78
> intacta — só a grafia muda. (Labels futuros do G6 viram `leave@outer`.)
>
> **Mapeamento (levantado 2026-09-16):** stdlib (`src/std`) não usa `break`;
> `cli/src` e `samples/*.ei` também não. Uso concentrado em `break_test.ei`,
> `for_value_test.ei`, `docs/language_tour.md` e mensagens de erro.
- [x] **Task 88.1:** Lexer (`src/frontend/lexer.zig:107`): reconhecer `leave` como keyword; remover `break` da lista. Decidir: renomear o token `kw_break` → `kw_leave` ou só a grafia (recomendado: renomear o token junto).
- [x] **Task 88.2:** Parser (`declaration.zig:58`, `statement.zig:114`): `breakStatement` passa a aceitar `kw_leave` (renomear para `leaveStatement` se o token for renomeado).
- [x] **Task 88.3:** Internos: decidir se `.break_stmt` (AST), `is_lambda_break`, `BreakInSuspendContext`, `TaskRejectKind.@"break"` e walkers (`coroutines.zig`, `coroutines_transform.zig`, `clone.zig`, `core.zig`, emissor) são renomeados (recomendado: manter os nomes internos, trocar só o user-facing — diff mínimo, risco zero na state machine).
- [x] **Task 88.4:** Diagnósticos user-facing: `'break' is only allowed inside a loop or lambda` (`infer_stmt.zig:193`), `break value type ...` (`infer_stmt.zig:348,672`), `bare 'break' in lambda ...` (`infer_stmt.zig:677`), `'break' is not supported inside task blocks` (`coroutines_transform.zig:2540`).
- [x] **Task 88.5:** Testes: renomear `samples/tests/break_test.ei` → `leave_test.ei` (corpos + nomes dos testes), atualizar `for_value_test.ei`; adicionar regressão do hard break (`val break = 1` deve compilar).
- [x] **Task 88.6:** Docs: `docs/language_tour.md` (§ for-valor ~130-163, § lambda ~1528-1544).
- [x] **Verify:** suíte completa verde + `zig build test`; `break` sem nenhuma ocorrência restante em `samples/`, `src/std/` e docs (exceto histórico/roadmap).

### Phase 89: String multilinha com `"` única (COMPLETED)
> **Motivação:** aceitar quebra de linha literal dentro de `"..."` (espírito do
> `"""` do Kotlin, mas com uma aspa só — sem delimitador triplo, sem `trimIndent`).
> Quebras preservadas literalmente no valor (sem `trimMargin`, sem dedent).
>
> **Mapeamento (levantado 2026-09-16):** o lexer (`string()` em
> `src/frontend/lexer.zig:143`) já atravessa `\n` cru atualizando `line`/`column`
> (linhas 186-189); o literal vira slice do fonte (`parser/expression.zig:644`); o
> emissor desescapa via `emitRawCharBuffer` (`expression.zig:4347`). Falta confirmar
> o fim-a-fim e travar com testes.
- [x] **Task 89.1:** Lexer: `\n` cru dentro de `"..."` produz um único `string_literal` com tracking de linha/coluna correto no span; EOF sem fechar continua erro (unterminated).
- [x] **Task 89.2:** Pipeline do valor: byte 0x0A cru preservado fim-a-fim (slice do parser → passthrough no `emitRawCharBuffer`, sem mangling); interpolação `${}` através de linhas funciona.
- [x] **Task 89.3:** Decisões (v1, explícitas): SEM `trimIndent`/`trimMargin` (fora de escopo — valor preserva exatamente, incluindo newline inicial e indentação); `\r\n` preservado como está (sem normalização); `"""` NÃO é introduzido.
- [x] **Task 89.4:** Testes: `samples/tests/multiline_string_test.ei` (básico 2-3 linhas, interpolação entre linhas, mix de `\n` escape + newline cru, string de só-newlines); negativa manual: unterminated continua falhando.
- [x] **Task 89.5:** Docs: seção de strings em `docs/language_tour.md`.
- [x] **Verify:** suíte completa verde + `zig build test`.
> **Nota:** nenhum código de compilador mudou — o pipeline já suportava `\n` cru fim-a-fim; a fase travou o comportamento com testes + docs (GREEN de primeira).

### Phase 90: `throw` como valor de `return` / `leave` (COMPLETED)
> **Status:** COMPLETED (GREEN). `return throw E(...)` e `leave throw E(...)`
> (grafia pós-Phase 88) com `throw` divergente (`Nothing`, compatível com
> qualquer tipo esperado). Cobertura em `samples/tests/throw_value_test.ei`
> (5 testes). Fora de escopo mantido: `throw` geral (`val x = throw`,
> `foo(throw)`) continua `Expected expression`.
> **Implementação:** parser aceita `kw_throw` nos slots de `returnStatement`/
> `leaveStatement` (`statement.zig`, sem tocar `expression()`); checker pula
> compat em `inferReturnStmt`/`inferBreakStmt`/`checkLambdaBreaks`/
> `checkForBreakValues` (`throw` nunca anexa em `for` coletor);
> emissor com helper compartilhado `emitThrowStmt` (sem segundo terminador);
> `clone.zig` com arm profundo de `throw_stmt`; `task {}` sem mudança
> (`leave` já rejeitado no nível do `break`, `return` já proibido em lambda).
> Docs em `language_tour.md` (§6 `throw`, §15 `leave`).
> **Motivação:** permitir `return throw E(...)` e `leave throw E(...)` (grafia
> pós-Phase 88). Como `throw` diverge (nunca produz valor), ele é compatível com
> qualquer tipo esperado — equivale a lançar direto, mas sem quebrar o fluxo de
> leitura `return x / return throw ...`.
>
> **Estado atual (levantado 2026-09-16):** NÃO suportado — `throw` é statement
> (`throwStatement` sai de `declaration`, não de `expression`), e os slots de valor
> de `return`/`break` (`parser/statement.zig:90-115`) chamam `self.expression()`:
> `return throw E("boom")` falha com `Expected expression`. (Throw como trailing
> de bloco em `try/catch`-valor já é pulado como Nothing pela F1.)
- [x] **Task 90.1:** Parser: aceitar `kw_throw` nos slots de valor de `returnStatement` e `leaveStatement` — `throw` como valor tipa `Nothing` (bottom, compatível com tudo), sem virar expressão geral.
- [x] **Task 90.2:** Checker: valor-`throw` aceito contra qualquer tipo esperado — compat de `return`, `checkLambdaBreaks` (`leave` com valor em lambda), trailing de `for` coletor; `throw` bare como ramo inteiro (`try { throw E() } catch { "fb" }`) já funciona via F1.
- [x] **Task 90.3:** Emissor: emitir o `throw` (longjmp + unreachable) nessas posições sem segundo terminador; código após é morto (nada a armazenar no slot de valor).
- [x] **Task 90.4:** Transform/walkers: `return`/`break` com valor-`throw` passam pelos walkers existentes (`b.value`/`r.value` já genéricos) — só validar `task {}` (rejeição uniforme, espelho F2/G5).
- [x] **Task 90.5:** Testes: `return throw` nos dois ramos de `fun` com retorno, `leave throw` em lambda (chamador observa exceção via `try/catch`), `leave throw` em loop (propaga para fora); `throw` fora dessas posições continua erro.
- [x] **Task 90.6:** Docs: `docs/language_tour.md` (§ `throw`, § lambda/`leave`).
- [x] **Verify:** suíte completa verde + `zig build test`.
>
> **Fora de escopo (futuro):** `throw` como expressão geral (`val x = throw E()`, `foo(throw E())`, operandos) — só `return` e `leave` nesta fase.

### Phase 91: Smartcast de nullable estilo Kotlin — `if`, `when` e ternário (COMPLETED)
> **Motivação:** hoje qualquer acesso a receiver nullable sem `?.`/`!!` é erro
> duro (`Only safe (?.) or non-null asserted (!!.) calls are allowed on a
> nullable receiver`), mesmo após checagem explícita — validado no RED:
> `if (s != null) { return s.length }` e o early-return
> `if (s == null) { return -1 } return s.length` falham em `String?`. O
> smartcast existe só para `is` no `if` (`infer_stmt.zig:25-36`, then-branch)
> e para subject no `when` (`infer_when.zig:76-94`). Kotlin estreita `T?` → `T`
> após `!= null` / early-return `== null`, em `if`, no ternário e em `when`
> com ramo `null`; Eiwa deve fazer o mesmo.
>
> **Semântica alvo (v1, conservadora — só `val`, sem análise de mutação):**
> ```kotlin
> fun len(s: String?): Int {
>     if (s != null) {
>         return s.length   // s: String aqui (sem ?. / !!)
>     }
>     return -1
> }
> fun early(s: String?): Int {
>     if (s == null) {
>         return -1         // ramo diverge → código abaixo vê s: String
>     }
>     return s.length
> }
> val n: Int = s != null ? s.length : -1        // ternário estreita o ramo não-null
> when (s) {
>     is null -> -1
>     else -> s.length                           // subject estreitado nos demais ramos
> }
> ```
> * `if (s != null)` estreita `s: T?` → `T` no then-branch (ramo `else` mantém `T?`); `if (s == null)` espelha (then mantém, `else` estreita).
> * Ternário `cond ? a : b`: quando `cond` é `s != null`/`s == null`, estreita o ramo correspondente (then no `!=`, else no `==`); ternário curto sem else (`s != null ? s.length`) vale `T?` com o then estreitado.
> * `when (s)`: ramo com cond `null`/`is null` restringe `s` a `Null` nele; ramos sem `null` (e o `else` depois de um ramo `null`) estreitam `s` → `T` (espelho do smartcast de `is` já existente, `infer_when.zig:76-94`).
> * Early-exit: then-branch que diverge (`return`/`throw`/`leave`, cf. `stmtDiverges`) com `== null` estreita o fluxo após o `if` — incluindo `||` (`if (a == null || b) return` estreita `a` abaixo, 91.3).
> * Só identificadores `val` (imutáveis — estreitamento sempre sound, sem dataflow). `var` local e escalares boxeados são tasks separadas.
> * Vale para `T?` referência (String, types, contracts como `Drawable?`, coleções): nullable é `Union(T, Null)` e o estreitamento é projetar a variante não-`Null` — mesmo mecanismo do smartcast de `is`, que já flui no emissor sem mudança (o receiver deixa de ser nullable e o erro de `?.`/`!!` some por construção).
>
> - [x] **Task 91.1:** Checker (`inferIfExpr`): detectar `s != null` / `s == null` (`binary_expr` `bang_eq`/`eq_eq` com `null_literal`) sobre identificador de tipo nullable; criar child scope com `s` redefinido na variante não-`Null` (espelho do path `is_expr`, `infer_stmt.zig:25-36`) no ramo estreitado.
> - [x] **Task 91.2:** Early-exit: then divergente (`stmtGuaranteesReturn`) com `== null` redefine `s` estreitado no escopo corrente após o `if` (sound só para `val`; `var` mantém erro — documentar). Espelho `!= null` + else divergente incluído.
> - [x] **Task 91.3 (DONE 2026-09-28, lang-gaps #9):** `&&` encadeado na condição (`if (s != null && s.length > 0)`): estreitamento da esquerda vale para a direita e para o then-branch — via `collectThenNarrowings` (`core.zig`) + `inferLogicExpr` com escopo estreitado para o operando direito (`infer_expr.zig`) + then-scope multi-fato (`infer_stmt.zig`/ternário). Bônus no mesmo escopo: `||` else/early-return (`if (a == null || b) return` estreita `a` abaixo, via `collectElseNarrowings`), else divergente com `&&` (`if (s != null && b) ... else { return }` estreita abaixo), e `leave` (`break_stmt`) como divergência linear via `stmtDiverges` (separado de `stmtGuaranteesReturn`, que segue sem `leave` para a análise de retorno de função). Cobertura: `samples/tests/smartcast_logic_test.ei` (10 testes).
> - [ ] **Task 91.4 (follow-up):** Escalares boxeados (`Int?`/`Bool?`/`Double?`, Phase 80): o valor runtime é cell heap, não o escalar cru — o binding estreitado precisa de flag de unbox no load (espelho de `box_nullable_scalar`); v1 documenta referência-apenas.
> - [x] **Task 91.10 (DONE 2026-10-05):** `if` braceless com branch statement: o slot sem chaves chamava `expression()`, então `return`/`throw`/`leave` falhavam com `Expected expression`. O branch agora parseia `declaration()` embrulhado em bloco sintético de 1 statement (espelho do `{ stmt }` no checker/emissor); `return`/`leaveStatement` param o valor em `kw_else` (`if (c) leave else x`). Cobertura em `leave_test.ei` (braceless `leave`, `leave`/`else` com assignment, early `return`); `if` braceless-valor já coberto pela 91.5.
> - [x] **Task 91.7:** Ternário (`inferTernary`): mesma detecção da 91.1 nos dois ramos; curto (`cond ? s.length`) estreita o then e tipa `T?`.
> - [x] **Task 91.8:** `when (s)` com ramo `null`/`is null`: `Null` naquele ramo; estreitamento para `T` nos ramos restantes e no `else` (espelho do smartcast de `is`); `when` como valor segue a unificação normal.
> - [x] **Task 91.9 (warning, cheap):** `!!` / `?.` redundante após o smartcast — o checker emite `warning` (não erro, sem quebrar o build) quando o receiver/operando é um identificador com binding estreitado (`is_narrowed`, sem análise nova). Restrito a narrowings (não a todo `?.` não-nullable, que é estilo defensivo legítimo no stdlib). Cobertura no teste da 91.5 (warning presente, build passa). Limpas 7 redundâncias reais no stdlib (`std/env.ei` ×4, `std/regex.ei` ×3).
> - [x] **Task 91.5:** Testes `samples/tests/smartcast_nullable_test.ei` (15 testes): `!= null` then, `== null` else + early-return/`throw`, ternário (cheio, curto e espelho `== null`), `when` com ramo `null` e `is Null` + `else` estreitado, `if` braceless (statement e valor), `else` do `if` mantém nullable (uso direto segue erro — negativa), contract nullable (`Drawable?` → dispatch), campo nullable do receiver sem `this.` + `val` em receiver lambda, warnings de `!!`/`?.` redundantes (91.9); `smartcast_var_xfail_test.ei` trava a negativa do `var` (XPASS força promoção quando 91-var existir); negativas manuais verificadas: `var` mutada entre check e uso segue erro, `while (s != null)` sem estreitamento (fora de escopo v1). Erro de receiver nullable em `var` ganhou hint (`bind to a val first (`val p = x`) or use ?./!!`).
> - [x] **Task 91.6:** Docs: seção null-safety em `docs/language_tour.md` (§5.2, `?.`/`!!`/`?:` + smartcast em `if`/ternário/`when`, com exemplos verificados via `eiwac run`).
> - [x] **Verify:** suíte completa verde (**ALL 621 TESTS PASSED**) + `zig build test` exit 0; `?.`/`!!`/`?:` com regressão zero (warning não quebra o build).
>
> **Implementação (helpers):** `type_system.stripNull` (projeção `Union(T, Null)` → `T`), `core.matchNullCheck` (detecção `s !=/== null`, ambas as ordens), `TypeChecker.defineNarrowed` (rebind forçado + flag `is_narrowed` em `VariableSymbol`), `TypeChecker.reportWarning` (severidade `.warning`); `inferIdentifier` atravessa bindings estreitados na busca por `this` (propriedade estreitada continua field access).
>
> **Bug pré-existente encontrado e corrigido (exigido pela cobertura contract):** `val c: Drawable? = Circle(1)` armazenava vtable nula — o `var_decl` do emissor LLVM só anexava vtable com `res_type` `Custom` direto (`isContractType` enxerga através de Union mas o nome vinha vazio). Agora alvos `Union` usam a variante stripada + rebuild sobre null-fill prematuro (`statement.zig` `var_decl`). Cobertura pelo teste contract da 91.5 (antes: `?.` retornava null silencioso / dispatch direto dava NPE).
>
> **Fora de escopo (futuro):** `var` com análise de atribuição (invalidação por mutação/captura em lambda — modelo Kotlin), `?.let`-style, estreitamento de `get_expr` (`this.field != null`), ramos `null` múltiplos com `|` no `when`.

### Phase 92: `leave`-as-break em blocos `@Leaveable` via `throw Leave()` (COMPLETED)
> **Status:** COMPLETED (GREEN, 2026-10-05, tag `v0.0.78`). Bare `leave` mirando
> bloco `@Leaveable` (`repeat`/`loop`/`retry` do std + helpers do usuário que
> optarem) desuga para `throw Leave()`, pego internamente pelo driver — break
> de verdade. Antes: `leave` só saía da lambda (continue) e `loop { leave }`
> travava em loop infinito.
>
> **Semântica:**
> - Helpers continuam lambdas; só `leave` pelado que mira direto o bloco
>   converte (`leave v`, `leave throw E`, `leave` em `for`/`while`/lambda
>   aninhados, `return` em lambda — tudo intacto).
> - `Leave : ControlFlow` (contrato novo em `std.exceptions`, não `Throwable`):
>   handlers genéricos (`catch {}`, `catch (e: Throwable)`, `try` pelado/valor)
>   nunca o observam — só `catch (e: Leave)` / `catch (e: ControlFlow)` explícito.
> - `while`/`for` seguem `br` local (custo zero); `retry` com `leave` aborta
>   quieto (descarta `err` pendente); demais HOFs mantêm `leave`-sai-do-bloco.
>
> **Implementação:**
> - Parser/AST: `Param.annotations` + `@X` antes do nome do param
>   (`funDeclaration` — vale p/ fun/método/extensão).
> - Checker: reescrita em `resolveCallArguments` (params alinhados — cobre free
>   functions, métodos e extensões), com stop em loop/lambda/fun aninhados;
>   idempotente + re-inferência (limpa `resolved_type`); `@Leaveable` exige tipo
>   função explícito (`inferFunDecl`); `throw`/`catch` aceitam `ControlFlow`.
> - Emissor (`statement.zig`): `throw` coage p/ vtable `ControlFlow` em tipos
>   puros; dispatch com gate de kind (`take = matched AND kind-agrees`,
>   `*_ControlFlow_vtable` por scan de sufixo — futuros `type X : ControlFlow`
>   ganham o bypass sem mudar o emissor); `try` pelado propaga em vez de
>   engolir; `checkVtableMatch` com fallback; `emitRethrowException` extraído.
> - Std: `catch (e: Leave)` interno em `repeat`/`loop`/`retry` (`system.ei`).
> - Docs: tour §3 (sem `continue` em destaque) + §3.4 (`leave`/helpers custom).

- [x] **Task 92.1:** Std (`ControlFlow` + `Leave(val code: Int = 0)`, `catch` interno, `@Leaveable` nos 3 helpers).
- [x] **Task 92.2:** Parser/AST (anotações em params de função).
- [x] **Task 92.3:** Checker (desugar + validação da definição + `ControlFlow` em `throw`/`catch`).
- [x] **Task 92.4:** Emissor (kind-gate, `try` pelado, rethrow compartilhado).
- [x] **Task 92.5:** Docs (tour + MCP em `example/home/src/mcp`).
- [x] **Verify:** cenários (repeat/loop/retry/nested/custom/catch-all/task/plain + erros preservados de `return`/`leave v`) + suíte completa **752/752** + `zig build test` verdes, sem regressão.

### Phase 93: `@Embed` — inlining geral + forma-valor via `LeaveValue<T>` (COMPLETED)
> **Status:** COMPLETED (GREEN, 2026-10-06, branch `feat/embed`). Substitui
> a pilha `@Leaveable`/`@LoopDriver`/throw-desugar por um mecanismo geral
> (ADR 71): `repeat`/`loop` viram `@Embed`, `leave v` entrega via
> `throw LeaveValue<T>()` pego por expansão, `return` não-local em blocos
> inlineados (reversão pontual do ADR 53), `@LoopDriver` aposentado, `retry`
> segue chamada normal. Endurecimento P3: `leave v` em closure opaca sempre
> `TypeError` (early-return com retorno declarado preservado), forward de
> bloco como valor rejeitado na definição, recursão via inline vira erro
> limpo (era segfault), `from_embed_body` distingue ciclo real de aninhamento
> fonte-a-fonte; named/defaults/varargs, function-value, embeds aninhados,
> `task`+`sleep` verificados em `embed_harden_test.ei`.

- [x] **Task 93.1 (P0):** parse/validação `@Embed` (só free functions).
- [x] **Task 93.2 (P1a):** núcleo do inline (paste textual + higiene).
- [x] **Task 93.3 (P1b):** `return` próprio do callee via `EmbedReturn` + `retry` como `@Embed` (depois revertido p/ chamada normal no P2).
- [x] **Task 93.4 (P2):** delivery `LeaveValue<T>` + catch por site; remove desugar de valor + `@LoopDriver`; `retry` de-`@Embed`ed; `rejectValuedLeaves`.
- [x] **Task 93.5 (P3):** endurecimento (H1/H2/ciclo) + `embed_harden_test.ei` (7) + 3 xfail novos (`forward`, `detached`, `recursive`).
- [x] **Task 93.6:** Docs (tour §3/§3.4 valor + `@Embed`, ADR 71, `plan_embed.md`, MCP) + merge em `main`.
- [x] **Verify:** snippet `val x = repeat(5) { leave "Get it!" }`, matriz completa (statement/valor/custom/plain/named/nested/task/suspend + 8 negativos xfail) + suíte completa verde + `zig build test` verde, sem regressão.

### Phase 94: remoção total de `@Leaveable` + `Leave()` (COMPLETED)
> **Status:** COMPLETED (GREEN, 2026-10-06, em `main`). Limpeza final do
> §2 do plano: `@Leaveable` deletado (validação, reescrita, hooks), `Leave`
> deletado de `std.exceptions`, `repeat`/`loop` de volta a `while` puro sem
> anotações, `retry` sem braço `Leave` (`leave` finaliza o attempt).
> Bare-break de loop-drivers convertido para `throw EmbedReturn()` dentro
> da expansão — com shape-gate estrutural (`driverLoopsAroundBlock`, sem
> nomes); drivers sem loop seguem textuais. Travado por
> `embed_never_leaveable_xfail_test.ei`.

- [x] **Task 94.1:** Checker (deleta reescrita + validação + shape-gate + conversão p/ `EmbedReturn`).
- [x] **Task 94.2:** Std (`system.ei` limpo, `Leave` deletado).
- [x] **Task 94.3:** Docs (tour §3 mecânica textual, MCP, plano §2, ADR 71) + push em `main`.
- [x] **Verify:** suíte completa **789/789** + `zig build test` verdes, 10 negativos xfail, sem regressão (incl. task+suspend).

### Phase 95: Closed Unions (`union`) with Serde Dispatch (COMPLETED)
> **Status:** COMPLETED (GREEN, branch `feat/union-sealed`). Closed sums with payload over the composition model: `union Step { Goto, Collect, Paginate }` over `Serializable` member types, externally-tagged wire (`{"goto": {...}}`), generated `serialize`/`deserialize` on the `SerdeValue` layer (format-agnostic: JSON + YAML), `when` exhaustiveness without `else` (statement and value), member→union conformance with fat-pointer runtime identity over member `Serializable` vtables. Non-goals stay out: inline payloads, generics, top-level `fromJson<List<Step>>`, dedicated LLVM layout, flat-format migration (opt-in per type).
> Plano em `docs/plan_union_sealed.md`; cobertura em `samples/tests/union_serde_test.ei` (14 testes) + `union_nonexhaustive_xfail_test.ei`.

- [x] **Task 95.1:** Syntax (`kw_union`, `union_decl` AST, `@Alias` per member) + checker registration/validation (concrete `Serializable` members, declared-before-use order, no primitives/generics/nested unions).
- [x] **Task 95.2:** Serde codegen: synthetic `serialize` (variant dispatch), `deserialize` companion (single-key cardinality + unknown-tag errors with detail, recursive inner rules), `toString`/`hashCode`/`equals` delegation; `List`/`Map`/direct/`@Alias` positions; member→union conformance + explicit `as` upcast on reassignment/field stores; unions are nominal in `isCompatible` (unrelated conversions fail instead of passing silently).
- [x] **Task 95.3:** `when` exhaustiveness over unions without `else` (missing members listed, positioned `TypeError`).
- [x] **Task 95.4:** Emitter: fat-pointer lowering, member→union coercion (returns, var-init, globals, call args, literals, `as`), `is`/`when` vtable identity, narrowed rebind, method declaration/emission/reachability; tripwire for thin union values.
- [x] **Task 95.5:** Docs (tour §1/§5/§10/§11/§21, MCP `docs.ei` + lesson 16) + roadmap.
- [x] **Verify:** `union_serde_test.ei` 14/14 (decode ×3, unknown/empty/double tag, recursive missing field, round-trips incl. `List` pipeline, `@Alias`, exhaustive `when`, YAML, arg coercion, reassignment) + xfail + suíte completa **819/819** + `zig build test` verdes, `eiwac build` split-mode smoke OK.
- [x] **Task 95.6 (DONE):** `isCompatible` rejeita `Custom` → `Custom` não-relacionados (`val b: FooB = FooA(...)` agora é erro loud; antes compilava e lia lixo). O braço `else` em `core_isCompatible` retorna falso para Customs distintos, com três escapes auditados: (1) mesma base genérica (registro exato `mangled → {base, args}` no `monomorphizeClass`, sem adivinhação por string; convergência de spellings via `alias_map` + fallback no registry de módulos); (2) conformidade automática (`Stringable`/`Equatable`/`Hashable`/`Echoable` em posição upcast, espelho exato da regra do emissor via sufixo — `Echoable` não é injetado, só runtime); (3) vista mutável→readonly (`MutableList_X`→`List_Y`, `MutableMap_X`→`Map_Y`, com checagem recursiva de args quando ambos têm registro; reverso rejeitado). Fixes colaterais: `Nothing` (ficção do transform para slots null) resolve a `Null` em `resolveTypeRef`; `gc_roots_test.ei` anotado `List<Equatable>` (era unificação heterogênea por acidente). Seguem frouxos por desenho (fases próprias): pares `GenericInstance`×`GenericInstance` não-monomorfizados, e a inconsistência funda de spelling entre módulos na resolução de nomes (aqui só convergida, não corrigida).
- [x] **Task 95.7 (achado na 97, DONE):** escrita em membro estreitado (`when (s) { is Goto -> s.x = ... }`) quebrava a verificação LLVM (GEP no fat em vez do objeto; leitura já desempacotava). Fix: `set_expr` espelha o `real_obj` do `get_expr`. Cobertura (`narrowed member field write`).

### Phase 96: Uniões anônimas (`A | B`) + descritores de identidade (COMPLETED)
> **Status:** COMPLETED (GREEN). Plano em `docs/plan_phase96_anonymous_union.md`; 13/13 em `samples/tests/union_anonymous_test.ei` (decode, lowercase, lista mutável, round-trip, tag desconhecida, membro `String`, `when` sobre `String`, campo estrutural em container, `List`/`Map` com união); suíte 846/846 + `zig build test` + smoke `eiwac build`. Tuplas inline em genéricos/campos/params/`fromJson` com chaves lowercase fixas; nominal ≠ estrutural; identidade por `{Type}_descriptor` (declarado migrado junto, 16/16 intactos); `String` junto, escalares na 97.

- [x] **Task 96.1:** Abstração de membros (`closedUnionOf`/`isClosedUnionShape`) + `when` exaustivo estrutural + guarda nominal estendida.
- [x] **Task 96.2:** Descritores + migração do declarado; `is`/`when`/`as`/rebind/coerções sobre descritores; `is String` nominal no `when` (fast-path corrigido).
- [x] **Task 96.3:** Checker: `fromJson<A | B>` (superfície do `T` monomorfizado), literais/coleções/`Map`/direto, `T.deserialize` via companion anônimo.
- [x] **Task 96.4:** Emissor: `isRegisteredUnion` (nome OU `.Union` com chave) em layout/coerções/`is`/`when`/literais/args; fattening de inits `String`.
- [x] **Task 96.6 (robustez):** entrada anônima registrada no `resolveTypeRef` (cobre returns/params/locais/genéricos aninhados sem serde); corpos ocos curados no primeiro uso fora do pass `declaration`; `catch (e: A|B)` vincula `e` como `Throwable` (despacho por contrato, §6.2); `cloneTypeRef` preserva `union_types` (campos `List`/`Map`).
- [x] **Task 96.5:** Docs (plano + roadmap + ADR 73).
- [x] **Limpeza:** fallback short-name no `is` removido (`expression.zig`, ramo `is_not_null_cmp` por igualdade de sufixo sem identidade; suite 829/829 com o ramo desativado provou desuso). Frouxidão geral do `isCompatible` segue na Task 95.6.
- [x] **Task 96.7 (follow-up):** literais de `Map` com valores union (`val ms: Map<String, A | B> = ["k" of A(...)]` falhava loud na checagem textual de mangled em `inferMapLiteral`; aceitar sem reconstruir o V gerava `is` falso-falso). Fix: quando o V esperado é união registrada e todos os elementos são membros, o literal infere `Map<K,U>` (monomorfiza `Node`/`Map` com `U`, fattening no `put` via `expected_type`); mismatch segue loud. Resta `fromJson<Map<...>>` top-level (mesma família da limitação `fromJson<List<Step>>` da §21.10, pré-existente para mapas simples).
- [x] **Perna escalar Int→Double (DONE):** o caso acima foi corrigido — `expected_type` do elemento carrega o tipo esperado (`infer_literal.zig`, espelho do flag da Phase 80) e o emissor converte com `SIToFP` no store (`expression.zig`). Cobertura `list_scalar_layout_test.ei` (leitura + `toString`). Direção oposta (`Double`→`Int`) segue erro loud; demais pares escalares e a perna contrato→fatten seguem futuros, cada um com RED.
- [x] **Verify:** 13/13 + suíte 846/846 + `zig build test` + `eiwac build` smoke.

### Phase 97: Membros escalares em uniões (`Int`/`Double`/`Bool`) (COMPLETED)
> Box na fronteira (célula heap, Phase 80), `is` nominal por descritor, unbox no load estreitado (follow-up 91.4). Primitivos seguem fora das uniões abertas (representação value-in-pointer intocada).

- [x] **Task 97.1:** Box de escalar na coerção membro→união + `is` nominal. Folhas aceitas em `closedUnionOf`/`isClosedUnionShape` (chaves `int`/`double`/`bool`); boxes `SerdeInt`/`SerdeDouble`/`SerdeBool` + `asInt`/`asDouble`/`asBool` no serde; `coerceToUnion` em célula heap (`boxNullableScalar`, zero ≠ null); `unionDescriptor` normaliza `core_*`; `is`/`when` por descritor (Int(5) ≠ Double(5.0)); `as`→escalar desempacota a célula; reatribuição com upcast estrutural; `==`/`!=` com unbox de célula. Cobertura `union_scalar_test.ei` 10/10; legado `union_test.ei` intacto.
- [x] **Task 97.2:** Unbox no binding estreitado (fecha o follow-up 91.4 para uniões). `if (s is Int)` e ramos de `when` com alvo escalar único rebindam com load da célula (só escalares — membros `Custom` mantêm sem-rebind). Cobertura no RED (`narrowed use`).
- [x] **Task 97.3:** Negativas: escalar em união **declarada** segue erro loud (verificado); `.equals` com membro `Double` é erro loud em runtime (`==` em Double fat quebra verificação LLVM em geral, pré-existente); `null`/zero sem colisão.
- [x] **Follow-up (ICE pré-existente, achado na 97.2 — DONE):** `==` com operando `Double` em fat-pointer quebrava a verificação LLVM (`icmp eq ptr, double`), inclusive sem união (`e == 2.5` com `e: Equatable`). Fix: `unboxDoubleOperand` agora cobre os três casos — célula de união registrada (load null-safe), escalar nulável (load da célula) e demais ponteiros (bits value-in-pointer via `PtrToInt`+bitcast, null-safe por construção) — com `FCmp` quando ambos viram double, espelho do caminho inteiro. Cobertura em `contract_scalar_test.ei` (`double equality on fat operands`, `int-typed fat vs double literal`) + RED de união (`double equality`, `equality across members`).
- [x] **Task 95.8.1 (DONE):** operador `==`/`!=` união×união compara payload, não endereço de célula. `emitUnionEquals` (`expression.zig`): fast path data-idêntico (cobre `null == null` + reflexivo), mismatch de descritor → falso, senão cadeia por membro (escalares via load null-safe + `ICmp`/`FCmp`, `String` via `eiwa_string_equals`, `Custom` via `_equals` com fallback identidade). Cobertura: `union_anonymous_test.ei` (+3: payload, custom-equals, double/string), `union_test.ei` (+1: declarada).
- [x] **Task 95.8.2 (DONE):** `.equals` sintetizado de membro escalar com `other` vindo de união. Normalização por descritor no `==`: lado fat cuja word-identidade é o descritor do membro escalar tem a célula carregada (loads só em célula provada, com diamonds+phi — a tentativa branchless com dummy lia doubles crus e regrediu, revertida). Vale para escalar×contrato, contrato×contrato e união×contrato escalares; `union-extract` agora espera lados thin para não destruir descritores. Cobertura: `union_anonymous_test.ei` (+3: scalar-equals, double-equals, custom-equals+is-passthrough), `contract_scalar_test.ei` (+2: cell-vs-raw, is-custom-sem-crash).
- [x] **Task 95.8.3 (DONE):** `.equals` de membro `Double` sem `throw` (usa a mesma regra; `gap2i` verde).
- [x] **Bônus (mesma sessão):** `is` com alvo `Custom` aceita OR com descritor de membro (união-passthrough agora responde; cobre `.equals` custom via `other is M`) + `is` sobre escalar cru pequeno não faz mais fault (`is_heap` guard; provado `0x5`).
- [ ] **Follow-up (ICE pré-existente, provado via stash):** `==` misto `Int?` × `Double` (`val d: Int? = 5; d == 2.5`) quebra a verificação (`icmp` com tipos distintos; antes `ptr × double`, agora `i64 × double` — mesma classe, só mudou a mensagem). O checker deixa passar; o emissor não promove int→double nesse caminho. Não tocado por este fix.
- [x] **Verify:** REDs escalares 10/10 + suíte 846/846 + `zig build test` + smoke `eiwac build`.

### Bugfixes recentes (pós-Phase 81)
- [x] **L8 — duplicate union descriptors at native link:** `{Int,Double,Bool,...}_descriptor`
  globals were created per LLVM module with strong linkage, so split-mode
  native builds failed with `ld: duplicate symbols` while JIT (single
  module) stayed green. Fix: `linkonce_odr` on the descriptor global
  (identical content everywhere; also keeps cross-module `is` address
  checks consistent). Proven by the previously-failing native build
  linking again. No sample-test RED possible (linker-level; JIT harness
  cannot express multi-object split).
- [x] **L7 — per-task exception-handler state:** shared stack + active
  globals corrupted concurrent tasks (SIGSEGV or `unhandled` in seconds).
  Fix: 3-word GC blocks per task with TLS "current"
  (`runtime/third_party/eiwa_exc/`); the scheduler moves the pointer on
  suspend/resume; the emitter routes through accessors. RED in
  `samples/tests/sched_exc_hammer_test.ei`.
  Note: `task(dispatcher)` ignores its argument — separate issue.
- [x] **L6 — native try/catch losing pre-throw stores:** `mem2reg` promoted
  locals to SSA and longjmp discarded the values (C rule). Fix in
  `core.zig`: `returns_twice` on `setjmp` + `noreturn` on `longjmp`, and
  `optnone`+`noinline` on functions containing `try`. RED in
  `samples/tests/leave_nested_native_test.ei`.
- [x] **`String.lowercase()`/`uppercase()` quebrados:** passavam `this.ptr`
  (Pointer) direto para `tolower(c: Int)`/`toupper(c: Int)` do `<ctype.h>`, que
  operam em **um char** e retornam `Int` — assertion fail em qualquer string.
  Fix em `src/std/core.ei`: aloca buffer via `gcMalloc` e converte byte a byte.
- [x] **Default params ignorados em extension functions:** o bloco "Fill in
  method default parameters" de `infer_call.zig` só buscava o método em
  `type_decl.methods`; extensões vivem em `extension_functions`, então o
  default nunca era injetado e o backend emitia a chamada com args faltantes.
  Fix: fallback para o registro de extensões com receiver compatível.
---

---

* [x] **Errors:** Semantic validations fail gracefully, emitting rich terminal errors.

---

### Phase 98: Servidores de vida longa — allocas em loops + crash handler (COMPLETED, 2026-10-20)

> **Sintoma:** serviços Eiwa de vida longa (`agena`, `eiwa-home`, `sexpot-webclient`)
> morriam a cada ~2,5 h com `exit 139` (SIGSEGV) **sem nenhuma mensagem** — sem
> relatório de crash, sem stack trace, sem entrada no ring do kernel.

> **Causa raiz (1) — `alloca` emitido dentro de loops:** o emissor criava o alloca da
> moldura de exceção (`exc_frame`), da variável do `catch`, das declarações locais, dos
> slots de `for` (`for_i`, índice, item, buffer do collect) e dos resultados de
> expressões `if`/`when`/`try` **no bloco corrente**. Um `alloca` em bloco não-entry
> aloca um slot novo a cada execução; em funções que contêm `setjmp` (qualquer `try`) o
> LLVM não promove esses slots para registradores (`returns_twice`), então o loop
> vazava ~230 B por iteração (medido: 54 kB/min no `agena`, 8 MiB em ~150 min) até
> estourar a stack da thread principal.
>
> **Correção:** helper `allocInEntryBlock()` em `statement.zig` (builder temporário
> posicionado antes da primeira instrução do bloco de entrada da função) aplicado a
> todos os allocas por-iteração de `statement.zig` e `expression.zig`. Um slot por
> invocação da função, endereço estável, sem mudança de semântica (capturas de lambda
> copiam o valor; `for`/`when`/`if` escrevem antes de ler).

> **Causa raiz (2) — `SA_ONSTACK` sem `sigaltstack`:** `eiwa_install_crash_handler`
> registrava o handler com `SA_ONSTACK` mas nunca instalava uma stack alternativa. Num
> SIGSEGV por stack esgotada o handler rodava na própria stack estourada e refaultava,
> matando o processo silenciosamente. **Correção:** `sigaltstack()` por thread
> (`_Thread_local`, 64 KiB) em `eiwa_crash.c`, instalado também pelos trampolines de
> `std.thread` e `std.coroutines` — agora o overflow imprime `runtime crash (SIGSEGV)`
> com trace em vez de morrer calado.

> **Validação:** `zig build test` + 916/916 `eiwac test` + 29/29 testes do app;
> repros de 3M–20M iterações com `ulimit -s 1024` (antes morriam com exit 132/139);
> app real com 6.000 requests + 5 min idle em stack de 1 MiB com uso estável
> (binário antigo: 2.784 kB em 39 min idle).

> **Follow-ups (DONE 2026-10-20, v0.0.94):**
> - [x] **T1 — `Threads.spawn` vaza 16 MiB de VA por spawn (DONE):** `spawn(block): Void`
>   fire-and-forget (detach no trampoline via `pthreadDetach(pthreadSelf())`) +
>   `spawnJoinable(block): Thread` explícito (caller MUST `join()`); testes migrados
>   (`threads/sync/atomic/db_pool/sched_worker_stack`) + novo `thread_spawn_test.ei`
>   (50x/200x detached sem join). 16 MiB mantidos (ver § abaixo) — VA de pool agora
>   limitada (`Ncores × 16 MiB`), detached é transitória e reclaimada no exit.
>   Stack-shrink 16→1-2 MiB **não aplicado**: `sched_worker_stack_test.ei`
>   (`deepStep(200000)`) prova que 512 KiB default já estourou em tráfego real;
>   exige medição de high-water antes de tunar.
> - [x] **T3 — default 16→8 MiB + stack configurável (DONE 2026-10-20):** medido
>   2/4 MiB crash exit 132, 8/12/16 MiB passam no `deepStep(200000)` (~30B/frame).
>   `WORKER_STACK_SIZE = 8388608` (Linux default, tamanho da fibra Crystal);
>   `spawnWithStack`/`spawnJoinableWithStack`/`spawnThreadWithStack` +
>   `stackAttrSized` em `std.thread`, `Dispatcher.stackSize` +
>   `Dispatchers.createWithStack` em `std.coroutines`; cobertura em
>   `thread_spawn_test.ei` (custom 8 MiB detached + joinable).
> - [x] **T2 — `pthread_attr_t` sem destroy (DONE):** `pthreadAttrDestroy` exposto no
>   `lib PosixThread/Win32Thread` + `ThreadOpsContract`/`NativeThread` e chamado após
>   `pthreadCreate` em `Threads.spawnThread` e `Dispatcher.ensureStarted`
>   (attrs são copiados pelo create; buffer de 128 B era leak por spawn/worker).

---

### Phase 100: `@Suspend` CPS através de métodos + follow-ups (branch `cps/suspend-transform`, PR #23)
> **Contexto:** antes, só chamadas escritas diretamente no corpo do `task` suspendiam; métodos que chamavam operações `@Suspend` (ex. `ServerConnection.readRequest` → `Socket.read` → `poll`) prendiam a worker até o watchdog (vide `coop_idle_conn_test`: 24 keep-alives idle matavam o probe). O compilador agora gera máquinas `__Suspend_*` com protocolo caller/callee, inferência transitiva (sem keyword no user-code) e devirt de implementador único.
- [x] **Hoist:** suspend em operandos, args, returns, condições de `if`, iteráveis de `for` e subjects de `when` (padrão `hoistAwaitsFromExpr`); `while`-cond via desugar para guard-loop; `for`-body via desugar `for→while` existente.
- [x] **`leave` nu** através de estados (alvo do loop threadado no builder); recursão direta/mútua (máquina em construção é referenciada, não reconstruída).
- [x] **Dispatch por contrato:** 1 implementador desvirtualiza em silêncio; 0/vários com receiver captura avisa e bloqueia; com receiver local dá `TypeError` posicionado (campos de máquina perdem vtable — issue #21).
- [x] **Perf/limpeza:** memo das checagens transitivas; removida a invocação do passo morto `detectSuspendFunctions`; helpers unificados; comentários aparados.
- [x] **Verify:** suíte completa verde (945, +7 arquivos de teste + 1 xfail); `coop_idle_conn_test` verde; CI de build verde nas 5 plataformas.
- [ ] **Fora de escopo (tracking):** issues #21 (vtable em campo de máquina) e #22 (`as` sintético no emitter); `when`-conds e `for`-valor seguem rejeitados; arquivo `coroutines.zig` morto.

### Phase 99: Delinear report de exceção não-tratada em função por módulo (FUTURE / BACKLOG)
> **Contexto:** o fix da issue #19 (`emitUnhandledReport` em `src/backend/llvm_emitter/statement.zig`)
> emite o bloco de report inline em cada site de `throw` (cadeia de selects + strings por vtable).
> Medido via chave A/B (2026-10-22): custo marginal de ~0.05s (~4%) no JIT de arquivo
> throw-denso, ~0 em workload stdlib-pesado — teto do ganho, sem efeito em runtime
> (o caminho executa 1x por crash). Não paga o churn agora; batch futuro com outras
> dedupes do emissor.
- [ ] **Task 99.1:** Gerar uma única `eiwa_report_unhandled(data, table)` por módulo (hook de
  fim-de-módulo, após todos os corpos — vtables criadas sob demanda via `coerceToContract`
  precisam existir antes da coleta) e emitir só um `call` por site.
- [ ] **Verify:** `Unhandled exception report` do CI verde + suíte completa verde; `eiwac build`
  smoke (split-mode: sem `duplicate symbol`).

### Phase 100: `init {}` como entry point (COMPLETED)
- [x] **Task 100.1:** Parser contextual (`init` + `{`, sem keyword dura) → `ASTNode.init_decl`; `init` segue válido como identificador.
- [x] **Task 100.2:** TypeChecker `validateEntryBlocks`: 1x `init` por arquivo, só entry file, `init + fun main` = `TypeError`, `fun main` = warning deprecado.
- [x] **Task 100.3:** Emissor LLVM inline `init` no `main` em ordem fonte; `collectCallees` + `coroutines_transform` (task/await + drain) como `test`.
- [x] **Verify:** `zig build` + `zig build test` verdes; suíte `eiwac test samples/tests/` 906 PASSED; `init` básico + `task` em `init` + warning `main` manuais.

### Phase 101: `init {}` em `type` e `object` (COMPLETED)
- [x] **Task 101.1:** Parser `init` no corpo de `type` e `object` → `init_blocks` (1 bloco, contextual).
- [x] **Task 101.2:** TypeChecker valida inits em class scope (`this` + fields); `return` e `task`/`await`/`sleep` = `TypeError`; monomorphize clona inits.
- [x] **Task 101.3:** Emissor executa inits de `type` no ctor após fields; inits de `object` no startup após member vars; `hasTaskOrAwait`/`containsAwait`/`containsTrueSuspend` cobrem `init_decl`.
- [x] **Verify:** `zig build` + `zig build test` verdes; manual single-init + genéricos + erros limpos + `object` qualificado.

### Phase 102: Valores tipados em `enum` (`enum E: T`) (COMPLETED)
- [x] **Task 102.1:** AST/parser: `enum_decl.value_type`, `EnumVariant.value`/posição, `:` + `parseType()` no cabeçalho, `= expr` por variante, erro de separador ausente.
- [x] **Task 102.2:** TypeChecker: valida `T` (escalares, `type` concreto, `contract`; rejeita union/genérico/nullable/função), exige `= expr` em enum tipado, rejeita `=` sem cabeçalho, valida compatibilidade, nomes duplicados (todo enum) e valores literais escalares duplicados (hash maps lineares), restringe inicializador a literais/construtor (rejeita chamadas de função/método e referências a object/global/variável/outro enum/`.value` de enum), expõe `.value` e `byValue` escalar com helper único em `type_system`.
- [x] **Task 102.3:** Emitter: campo `value` no struct de enum (fat pointer para contrato), inicializadores de valor no shim, instância em heap coletável + variant globals em `GC_add_roots` (helper único de root range), helper `{Enum}_byValue` para escalares, reachability de `enum_decl`, shape checks de enum exigem `_desc` e 3/4 campos canônicos.
- [x] **Task 102.4:** `std.http` migrado para `enum HttpStatus: Int`; `httpStatusCode`/`httpStatusFromCode` wrappers finos; `httpStatusReason` inalterado.
- [x] **Task 102.5:** Docs (`language_tour` §11.9, ADR 80, roadmap), MCP (`docs.ei`/`lessons_data.ei`, catálogo sincronizado em 35 lições), lição 34 da página, testes (`enum_value_test.ei` + 7 xfails + `http_status_test.ei`).
- [x] **Verify:** `zig build`, `zig build test`, suíte `eiwac test` e smoke AOT (`eiwac build`) verdes.

---

## ✅ Known Bugs — Coroutines (Todos Resolvidos)

### Bug 1: Lambda closures e `sync { ... }` dentro de `task {}` capturando/mutando variáveis (RESOLVIDO)
- **Status:** RESOLVIDO.
- **Causa Raiz:** No transform de corrotinas (`src/core/coroutines_transform.zig`):
  1. `collectFreeIdents` pulava `.lambda_expr => return,`, impedindo que variáveis livres usadas apenas dentro de lambdas no corpo da task fossem capturadas para a struct `__TaskBlockN`.
  2. `rewriteCapturedRefs` e `rewritePromotedRefs` pulavam `.lambda_expr => return,`, deixando identificadores dentro do lambda sem ligação com o receiver `this` da continuation.
  3. No `buildTaskBlockType`, as propriedades da struct gerada `__TaskBlockN` não tinham `.is_property = true`, impedindo a definição no `class_props` do checker de tipos.
  4. Variáveis implícitas de lambdas (`it` e `this`) precisam ser ignoradas na captura livre da task externa para não serem adicionadas indevidamente aos construtores das continuações.
- **Correção:** Suporte recursivo a `lambda_expr` em `collectFreeIdents`, `rewriteCapturedRefs` e `rewritePromotedRefs`, tratando `it`/`this` como locais do lambda e marcando campos de captura de continuações com `is_property = true`.
- **Validação:** Testes dedicados em `samples/tests/coroutine_lambda_capture_test.ei` cobrindo leitura, mutação via boxed captures e helpers com `sync`.

### Bug 2: `coop_await_test.ei` — "multiple tasks awaiting the same task are resumed FIFO" (RESOLVIDO)
- **Status:** RESOLVIDO.
- **Causa Raiz:** O teste compartilhava `CoopLog.log` mutada concorrentemente por múltiplas tasks (`shared`, `t1`, `t2`) sem sincronização de mutex nas escritas, gerando race conditions intermitentes. Com o Bug 1 corrigido, as mutações puderam ser protegidas com `sync { CoopLog.log = CoopLog.log + ... }`.
- **Validação:** 30 execuções consecutivas de `samples/tests/coop_await_test.ei` com 0 falhas e 100% de estabilidade.

---

## ✅ Coroutines — Correções recentes (validado)

- **Lost-wakeup do done state (fix):** o done state de `StackTask` escrevia `done=true` e drenava `waiters` **sem** o `task.mutex` que `awaitCoop` usa para registrar waiters. Um waiter anexado entre `done=true` e o drain ficava órfão → seu `await()` girava em busy-loop a 100% CPU (**bug de produção**, fritava um core). Corrigido sincronizando result+done+drain com `task.mutex` no transform (`buildResume`/`buildResumeStateMachine`). Foi o que eliminou o **freeze** do `eiwac test`.
- **Stale-label do estado de suspensão (fix):** o estado de suspensão gerado chamava `Scheduler.yield/sleep(this)` (que enfileira a continuation) e **depois** setava `this.label = <próximo>`. Na janela, um worker popava a continuation e relia o **label obsoleto**, re-executando o estado (e estados seguintes) — o flake do `try_catch_suspend_test.ei` ("second_ok" rodando 2x, ~2.5% sob carga). Corrigido setando o label **antes** de enfileirar. Guardrail: `coop_try_catch_repeated_test.ei`.
- **I/O não-bloqueante (`coop_io_test.ei`):** o teste assumia 10ms fixos para o servidor escutar — sob carga o `connect()` do cliente dava ECONNREFUSED (o servidor ainda não tinha feito `listen`), o servidor travava no `accept()` e o teste acabava em timeout. Fix: o cliente faz **retry no connect**. (Investiguei também races de EAGAIN no `Socket.read`/`eiwa_socket_write` e propus retries, mas **foram revertidos por desnecessários** — a suíte segue 100% verde só com o retry no connect.)


---

## 🛠️ Historic Bugfixes & Tools
* **Int/Double Numeric Promotion in Binary Ops (Aug 31, 2026):** `x * 2.0` with `x: Int` emitted `mul i64, double` (LLVM verification error) or returned `0` in method bodies — the emitter's `is_double` only inspected the **left** operand (`bin.left.resolved_type == .Double`), even though the type checker already resolves `Int op Double` to `.Double`. Now `is_double` is true when **either** operand is `Double` (guarded to both-numeric so custom-type operators like `Money * Int` still dispatch via `.times()`), and the `Int` operand is promoted with `SIToFP` before the float op/comparison. Regression tests added to `double_test.ei` (`Int * Double`, `Double * Int`, `+`/`-`/`/`, comparisons, `Int * Int` stays `Int`).
* **Phase 72 — ADR 31 LLVM Gaps (Aug 31, 2026):** All four gaps closed. (1) **Receiver-lambda field access:** `inferLambdaExpr` now sets `current_type_c_name` alongside `current_class_props`, so `name`/`count` inside `T.() -> Void` resolve fields with the correct owner type (was `PropertyNotFound`). (2) **Boxing of captured `var` by assignment inside receiver lambdas:** the capture walk in `inferAssignment` broke at any scope containing `this`; a new `Scope.is_receiver_boundary` flag marks receiver scopes so the walk crosses them (class-property targets are still excluded from boxing). (3) **Primitive→contract coercion inside receiver lambdas:** `this.show(42.0)` routed through the "static-method" path which only called `coerceArg` (fat pointer with null vtable → `eiwa_to_string(0x4045...)` segfault); the path now builds the real fat pointer via `coerceToContract`. (4) **Chained safe calls (`?.`):** builtins (`toString`/`toInt`/`toDouble`) on nullable/union receivers now emit via `emitUnionBuiltin` (null-check + variant unboxing + result re-boxing), and `T? ==/!= scalar` comparisons via `emitNullableScalarCompare` (null-checked, so `null != 0`). Regression suite `receiver_lambda_fields_test.ei` (10 tests); full suite 94/94 PASSED + `zig build test` green.
* **Primitive→Contract Coercion in Receiver Lambdas (Aug 30, 2026):** Coercing a primitive (`Int`/`Double`/`Bool`) to a contract (e.g. `Stringable`) inside a receiver lambda does not build the fat pointer `{data, vtable}` — the raw 64-bit value becomes `data`, so `toString()` dereferences the bit pattern (e.g. `42.0` → `0x4045000000000000`) and segfaults. `String` works (already a pointer). Blocks `McpCall.respond(value: Stringable)` on numeric args. Tracked as **Phase 72 / Task 72.4**.
* **Receiver-Lambda Field Access Gap (Aug 30, 2026):** ADR 31 (implicit `this`) was implemented in the CTranspiler but is incomplete in the LLVM backend: receiver lambdas (`T.() -> Void`) resolve sibling **methods** without `this.`, but **fields** (`request`, `arguments`, `server`) fail with `PropertyNotFound` — including nested receiver lambdas (Arest's `arest{}` → `routing{}` → `get("/"){}`). Examples (`example/arest`, `example/home`) are written in the idiomatic no-`this.` form and will compile once fixed. Also, chained safe calls (`a?.b()?.c()`) fail (`PropertyNotFound`/ICmp verify error); single `??`-style elvis and `!!` on present values work. Tracked as **Phase 72**.
* **Unified Process-Isolated Test Runner (Aug 13, 2026):** Refactored `eiwac test <directory>` in `src/main.zig` to use process-isolated child process spawning (`std.process.spawn`) across **both** C and LLVM backends. Eliminates fragile single-process synthetic module bundling (`import {}`), preventing segfaults/aborts in individual test files from halting execution of subsequent tests in the directory, and ensuring clean memory and GC state per test file.
* **LLVM `String.toString()` Stub Null-Hang (Aug 10, 2026):** `core_String_toString` era emitido como stub retornando `null` (sem corpo válido), propagando `null` pela serialização (`serdeFields` → `SerdeString` → `writeJsonValue` → `escapeJsonString` → `eiwa_str_replace(null)` → `strlen(null)` → loop). O `collections_test.ei` pendurava no teste 12. Intercepta `.toString()` sobre receiver `String` retornando `this` (identidade) antes do dispatch genérico no emissor LLVM; remove o bloco `replace` tardio que ficou morto (Phase 62). Também a partir daqui os logs de diagnóstico do emissor LLVM (`LLVM Debug:`/per-function/stub-fallback e o print do verificador `LLVMVerifyFunction`) ficam atrás da env `EIWA_LLVM_VERBOSE=1`, deixando builds normais limpos — mensagens de falha dura (JIT/Verify/Target) permanecem sempre visíveis.
* **Concurrency Module Extraction (July 26, 2026):** Moved all concurrency infrastructure (`lib Neco`, `Taskable`, `TaskableNeco`, `Task<T>`, `task()`) from `std.core` to the new `std.coroutines` module, keeping `Awaitable<T>` in core. Non-destructured imports now also re-export `generic_functions_ast` of local symbols (ADR 37).
* **Trailing Lambda with Explicit Type Args (July 26, 2026):** Parser accepted trailing lambda only after `(...)`; `task<Int> { }` now creates the `call_expr` with `type_args` directly when `{` follows `>`.
* **C Reserved Word Escaping (July 26, 2026):** User identifiers colliding with C keywords (`var bool = false`) broke the generated C. New `cIdent()` helper in the transpiler prefixes reserved names with `eiwa_` across var decls, identifiers, assignments, function params and lambda captures (ADR 38).
* **Closure Capture-by-Assignment Boxing (July 26, 2026):** Mutable vars captured **only by assignment** inside lambdas were never boxed (capture detection existed only in `inferIdentifier`), so mutations were invisible outside. Mirrored detection into `inferAssignment` — completes Phase 52 (ADR 39).
* **Sibling Calls to Skill/Forward Methods (July 26, 2026):** Method pre-registration in `class_scope` did not populate `functions_ast`, so unqualified calls to later-defined methods (e.g. skill-composed `exec`/`join`) failed without `this.`. Pre-registration now also inserts into `functions_ast` (ADR 36a).
* **Kotlin-Style Scope Functions (July 26, 2026):** `let`/`run`/`also`/`apply`/`takeIf`/`takeUnless` now work on every type via universal auto-injection of `Scope<T>` (moved to `std.core`, T bound to Self), `with(x) { }` became a top-level function, generic method inference now handles type params in function-return position (via `Unknown` return placeholder), and monomorphized methods support `this` (receiver as first C param) (ADR 40).
* **C Transpiler `.if_expr` (July 9, 2026):** Fixed C transpiler to emit statements for `if/else` instead of C ternary operators `?:` when in Statement mode, resolving compilation issues with complex blocks (e.g., `return`).
* **Runtime Stream (July 9, 2026):** Updated `eiwa run` command to output `stdout` in real-time (unbuffered) using `child.spawn()` with stream inheritance (`.Inherit`), allowing long-running loops to execute correctly without blocking the TTY.
* **Method Resolution Name Mangling (July 9, 2026):** Resolved a compiler bug where primitive method resolution failed on `Int`, `Bool`, etc., because the type checker searched for the raw type names in `classes_ast` instead of using the mangled name `system_Int`.
* **Modular Standard Library Architecture (July 21, 2026):** Refactored the monolithic `src/std/core.ei` into clean specialist modules (`std.core`, `std.io`, `std.system`, `std.exceptions`), renamed `Printable` to `Echoable`, and centralized implicit import constants in `infer_decl.zig` (ADR 30).
* **Implicit `this` Member Syntax (July 21, 2026):** Made `this.` optional for reading/writing properties and calling sibling methods inside `type` declarations and receiver lambdas (`T.() -> Void`), adding pre-registration of class method signatures in `class_scope`, parameter shadowing resolution, and property assignment emission in CTranspiler (ADR 31).
* **Template & Multiline Token Positions (Sep 17, 2026):** Interpolations (`${expr}`/`$ident`) were re-parsed by a zero-based sub-parser, so every diagnostic inside a template pointed at file 1:6; multiline tokens stamped END-line. Now `Lexer.initAt`/`Parser.initAt` carry the real offset (newline-aware) and `makeToken` stamps START always (single-line output bit-identical).
