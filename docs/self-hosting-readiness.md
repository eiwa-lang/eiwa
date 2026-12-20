# Self-Hosting Readiness

Status: **Stage 0 (Zig compiler) — de-risking mostly done on macOS; `selfhost/` has LLVM wrapper slices + lexer/AST/parser + typechecker starter; not ready for full Stage 1 (Linux Slice 0 pending, full typechecker/lowering, CLI flags/passes and Linux validation pending).**
Snapshot: 2026-12-19. Owner: compiler team. Companion skills: `eiwa-self-hosting`, `eiwa-llvm-c-api`.

This doc records what is verified today, what blocks self-hosting, and the next concrete step. It is a living doc: update it when a gap closes or the stage label changes (same PR as the stage bump).

## Verdict

The language surface is ready enough to *write* a compiler in Eiwa (enums, closed unions with exhaustive `when`, contracts/skills, generics, closures, FFI with struct views, exceptions, `use`, collections, fs/io/process). **Slice 0 (2026-12-17) proved the LLVM C API is callable from Eiwa on macOS**: strings, out-parameters, arrays of `LLVMTypeRef`, verification errors and linking all work. Bitwise operators shipped (ADR 82, closing G1). Determinism (G4) verified on 12 feature samples: cold `--release` builds produce byte-identical cached objects and identical IR. Scale (G3) measured on a synthetic 40,603-line, 40-module project: cold default build median 0.84s, peak RSS ~430 MB. The cross-module generic-type link bug found during G3 (G8) is fixed and guarded. Still open before Stage 1: Linux verification, diagnostics API deferred until the first self-hosted consumer (ADR 83), and extending the golden corpus to the real CLI/LSP graph.

So: the macOS de-risking gates are largely green and `selfhost/` has experimental starter slices (LLVM C API wrappers + lexer/AST/parser + sema starter); verify Slice 0 on Linux and close the still-open Stage 1 gates before replacing the Zig compiler. The diagnostics API lands with the first real self-hosted consumer, and the slice ladder still needs AST lowering and golden parity.

| Gate | State | Confidence |
|---|---|---|
| Lexical/syntactic/semantic stability | OK | high |
| Module/package/import behaviour | OK (`cli/src/main.ei` in Eiwa, `eiwa.yaml`; package-aware root-relative imports, ADR 85) | high |
| Type system + generics | OK (monomorphization in `type_checker/`) | high |
| Diagnostics + source locations | Zig engine only (ADR 49); Eiwa API deferred to first self-hosted consumer (ADR 83) | low |
| Stdlib primitives for a compiler | OK: bitwise operators `& \| ^ ~ << >>` on `Int` (ADR 82) | high |
| Deterministic output | 12 feature samples: cold `--release` objects + IR byte-identical (2026-12-17); debug/cross pending | high |
| Test coverage | 1129 native tests pass on 2026-12-19 (all green; httpbin reachable — offline runs fail the 2 `http_test.ei` network tests) | high |
| Documented LLVM boundary | ADR 46/48 + `eiwa-llvm-c-api` skill; Slice 0 green on macOS | high |
| Reproducible Stage 0 build | `build.zig` + pinned LLVM 21 | high |
| Stage-bump procedure | Documented in `eiwa-self-hosting` | high |
| Scale (a compiler-sized Eiwa program) | Measured on synthetic 40,603-line / 40-module project (2026-12-17) | medium |
| Compile-time throughput at that scale | Cold default build median 0.84s (0.83–0.86), RSS ~430 MB; release 1.53s / 488 MB | medium |

## Evidence (reproduce before trusting this doc)

```bash
./bin/eiwac test                                   # ALL 1129 passed (httpbin reachable), 2026-12-19
(cd selfhost && ../bin/eiwac test)                # selfhost package tests (66 tests, package-local imports)
./bin/eiwac test samples/tests/fixtures/package_root/test/package_root_test.ei  # nested package root-relative imports (ADR 85)
./bin/eiwac test selfhost/test/backend/llvm_test.ei         # self-hosted Llvm wrapper (slice 2, 3 tests)
./bin/eiwac test selfhost/test/backend/llvm_cfg_test.ei     # self-hosted CFG wrappers (slice 3, 3 tests)
./bin/eiwac test selfhost/test/backend/llvm_struct_test.ei  # self-hosted struct/vtable wrappers (slice 4, 3 tests)
./bin/eiwac test selfhost/test/backend/llvm_attrs_atomics_test.ei  # attrs + atomics (slice 5, 4 tests)
./bin/eiwac test selfhost/test/backend/llvm_target_test.ei  # target machine + object/asm emission (slice 6, 1 test)
./bin/eiwac test selfhost/test/backend/llvm_passes_test.ei  # mem2reg + invalid pipeline (slice 7, 1 test)
./bin/eiwac test selfhost/test/backend/llvm_jit_test.ei     # MCJIT execute + addresses (slice 8, 1 test)
./bin/eiwac test selfhost/test/backend/link_test.ei         # link driver end-to-end (slice 6, 1 test)
./bin/eiwac test selfhost/test/backend/llvm_calls_test.ei   # function calls + array types (2 tests)
./bin/eiwac test selfhost/test/backend/llvm_exceptions_test.ei  # exception frame shape + setjmp/longjmp decls (1 test)
./bin/eiwac test selfhost/test/frontend/lexer_test.ei        # Eiwa lexer (5 tests)
./bin/eiwac test selfhost/test/frontend/parser_test.ei       # Eiwa AST/parser (19 tests)
./bin/eiwac test selfhost/test/sema/checker_test.ei          # Eiwa typechecker starter (9 tests)
./bin/eiwac test selfhost/test/ir/lower_test.ei             # Eiwa AST -> IR lowering (5 tests)
./bin/eiwac test selfhost/test/backend/llvm_codegen_test.ei # IR -> LLVM codegen, arith/control_flow golden parity (6 tests)
./bin/eiwac test selfhost/test/driver/driver_test.ei        # Eiwa driver parse->lower->codegen + file I/O (2 tests)
./bin/eiwac test samples/tests/as_reversed_test.ei        # List/MutableList asReversed view + reverse for (5 tests)
./bin/eiwac test samples/tests/embed_leave_local_test.ei   # @Embed valued leave with block locals regression (3 tests)
./bin/eiwac build -o bin/eiwa cli/src/main.ei      # real CLI artifact (0.55-0.83s, ~220 MB RSS cold)
mkdir -p lsp/bin && ./bin/eiwac build -o lsp/bin/eiwa-lsp lsp/src/main.ei  # LSP (0.80-1.03s, ~270 MB)
sh scripts/ir-golden.sh                            # 10 golden IR cases (ADR 84)
find src -name '*.zig' -exec cat {} + | wc -l      # 41509 Zig lines; emitter subtree ~14.7k
find src/std -name '*.ei' -exec cat {} + | wc -l   # 7800 Eiwa lines (stdlib)
find lsp   -name '*.ei' -exec cat {} + | wc -l     # 3781 (language server, Eiwa)
find cli   -name '*.ei' -exec cat {} + | wc -l     # 1697 (developer CLI, Eiwa)
./bin/eiwac test samples/tests/bitwise_ops_test.ei # bitwise G1 coverage (ADR 82)
ls samples/tests/*_test.ei | wc -l                 # 239 files -> 1037 test blocks
```

## Gaps (ranked)

### G1 — Bitwise operators. **Resolved (ADR 82, 2026-12-17).**
`&`, `|`, `^`, `~`, `<<`, `>>` work on `Int` only (`Double` is a `TypeError`); `>>` is arithmetic (sign-preserving); `List<List<Int>>` still parses (`>>` is recognized from two `>` tokens in expressions). Tests: `samples/tests/bitwise_ops_test.ei` and `bitwise_double_xfail_test.ei`. Pending: logical right shift (`>>>`) and custom-type overloading, neither needed for the compiler port.

### G2 — LLVM C API from Eiwa is unproven. **Resolved on macOS by Slice 0 (2026-12-17); Linux pending.**
The C API surface was exercised only from Zig (`src/backend/llvm_emitter/c_bindings.zig`, LLVM 21). Slice 0 proved from Eiwa: `String` parameters pass C strings; out-parameters work with `Memory.alloc<IntVar>` + `as Pointer`; arrays of `LLVMTypeRef` work via `gcMalloc(8)` + `storeInt64(ty as Int)`; `@Int32` works per position (function = return, parameter = that param; ADR 81); `LLVMVerifyModule` error strings are readable and freed with `LLVMDisposeMessage`; linking works with `-L<llvm>/lib -lLLVM-21`; the C compile phase now filters link-only CLI flags (`-L`/`-l`/`-Wl,`, 2026-12-17) so no clang "unused during compilation" warnings are printed while the link still receives them (`--help` and tour §16.2 document the split; guardrails check 8 fails on the warning). Still unproven: Linux link flags, `LLVMBool` return values in the negative range, callbacks.
Known traps (found by Slice 0): `LLVMVerifierFailureAction` must be `2` (`LLVMReturnStatusAction`) — `0` is `LLVMAbortProcessAction` and aborts the whole process even inside the JIT host. `@Int32` used to apply to **all** `Int` parameters of a function, making `LLVMConstInt(Ty, unsigned long long, LLVMBool)` unrepresentable — fixed by ADR 81 (per-position `@Int32`).

### G3 — Scale. **Measured on a 40,603-line synthetic project (2026-12-17); corpus is limited.**
Generator: 40 modules × ~1000 lines (generic function `wrap<T>`, enum, type, chained `step_k` functions with `while`/`%`/string literals) plus a `main` calling one exported function per module. Cold-build results (`EIWA_CACHE_DIR` fresh, `--release` off): real 0.84 / 0.86 / 0.83 s (median 0.84s, spread 0.83–0.86), user ~0.84s, peak RSS 429.9 / 428.0 / 430.7 MB (≈411 MiB). `--release`: 1.53s, 488 MB. Output binary ran and printed the expected `153150`. Limits: bodies are arithmetic/while heavy — no collections, contracts/skills, unions, or generics beyond `wrap<T>`; not the real CLI/LSP codebases. Re-measure on the real CLI+LSP+stdlib graph before Stage 1.
The generator initially exposed G8 (generic type in a module): fixed 2026-12-17. Re-run with the generic template back in every module (40,203 lines): 0.90s, 458 MB, output `176386`.
Real Eiwa artifacts (cold cache, default build, 2026-12-18): developer CLI `cli/src/main.ei` (E + stdlib) 0.55 / 0.76 / 0.83 s (median 0.76), peak RSS 218–223 MB; language server `lsp/src/main.ei` 0.80 / 0.97 / 1.03 s (median 0.97), peak RSS 268–274 MB. Together `cli/src` + `lsp/src` are 3,800 lines. Both built and ran (`bin/eiwa --help`; `lsp/test/e2e_test.ei` passes), and cold-cache object hashes were identical across two builds for each. This closes the "re-measure on real graph" note; the synthetic 40k number remains the scale projection.

### G4 — Determinism. **Verified on a 12-sample corpus (2026-12-17); debug/cross targets pending.**
Two cold-cache `--release` builds of each sample (`arrays_and_loops`, `enum_sample`, `exception_sample`, `map_sample`, `generic_methods_sample`, `lambda_sample`, `body_fields_sample`, `init_sample`, `composition`, `companion_sample`, `money_sample`, `when_sample`) with separate `EIWA_CACHE_DIR` and `EIWA_DUMP_IR` produced identical cached objects (sha256 of every object) and identical IR content. `scripts/guardrails.sh` keeps the hello deps-object check. Remaining: debug-mode builds (`mem2reg`) and cross targets; dump file names include the temp PID (diagnostic artifact only, content is deterministic).

### G5 — Diagnostics API for Eiwa code. **Deferred until the first self-hosted consumer (2026-12-17).**
An initial `src/std/diagnostics.ei` was written and removed before commit: no consumer besides its own test, incomplete versus the Zig engine (no source snippet/gutter/caret, no colors/`NO_COLOR`/TTY, no ICE, wrote to stdout instead of stderr) and it froze the API shape too early. ADR 83 records the decision and the parity requirements; implement it with the self-hosted lexer/parser when real diagnostics exist.

### G6 — IR/golden conformance harness. **Initial corpus done (ADR 84, 2026-12-17), in guardrails.**
`samples/golden_ir/` has 10 tiny cases prefixed `Golden` (arith, control_flow, when_enum, type_methods, string_ops, union_anon, contract_dispatch, generic_fn, lambda_closure, exception) with extracted `.ll` goldens (625 lines, 28.5 KB). `sh scripts/ir-golden.sh` rebuilds and diffs the user-declared symbols (generated helper methods and vtables excluded; anchored symbol-name match; fails if extraction is empty); `--update` regenerates; `scripts/guardrails.sh` runs it as check 7. Limits: textual diff, anonymous lambda bodies excluded, dev pipeline only (`--no-cache`, non-release). Extend with real CLI/LSP cases before Stage 1 comparison.

### G7 — Documentation drift. **Resolved (2026-12-18).**
`AGENTS.md` pointed at deleted paths (`src/core/types.zig`, `src/frontend/parser.zig`, `tests/`, `src/core/coroutines.zig`); fixed 2026-12-12. `docs/architecture.md` was re-verified against the tree and corrected: coroutine pass files (`coroutines_transform.zig` + `coroutine_{syntax,engine,captures,ctx}.zig`, no `coroutines.zig`), `--no-cache` single-module path, MCJIT (`LLVMCreateExecutionEngineForModule`) instead of "OrcJIT", emitter submodules, the multi-unit split (root entry unit + per-project-module `units/<hash>.o`, deps grouped ≤8 as `objects/<key>.dN.o`, parallel workers, ownership rules) and the remaining ADR 78 items.

### G8 — Cross-module generic type duplicate symbol. **Fixed (2026-12-17).**
Root cause: a generic template (`type Holder<T>`) declares its constructor symbol in every unit; the entry root unit's stub pass excluded only dep-owned names from stubbing and did not know the generic template constructor belonged to a sibling entry module. The root emitted a `stub` definition for `_m000_Holder` while the sibling unit emitted the real constructor body, so the linker saw two definitions.
Fix (`src/backend/llvm_emitter/core.zig`, ownership sets): the template constructor name is now recorded in `owned_names`/`foreign_names` before the `is_template` skip, using the same ownership rule as non-generic types; template methods keep their previous behavior (stubbed only where missing). Guard: `scripts/guardrails.sh` builds and runs `samples/tests/fixtures/generic_module/main.ei` (generic type in `helper.ei`, expects `43`). Verified repros `g8` (Holder used by main), `g8b` (no generic), `g8c` (generic declared, not used) all link and run.

## What already works (do not rebuild)

- Struct views over raw memory (`Pointer as Type`, 8-byte `_desc` header), C function pointers (`funPointer`), out-parameter slots (`Memory.alloc<T>`), varargs, `@Int32` sign handling, `@Alias`/`@Header`/`@Link`/`@Source`.
- Closed `union` + exhaustive `when`, `enum`, smart casting, operator overloading via `contract`.
- Resource discipline with `use { ... }` (needed for every LLVM handle).
- `List`/`Map`/`Set`, string building, JSON/YAML, fs/io/process, exceptions, coroutines and a working scheduler.
- `samples/tests` harness that already gates the compiler: keep it green during any port.

## Next step — Slice 0: LLVM FFI smoke test (DONE 2026-12-17, macOS)

Result: `samples/selfhost_llvm_smoke.ei` passes `run` (JIT) and `build` (link with `-L/opt/homebrew/opt/llvm@21/lib -lLLVM-21`). It emits `define i32 @f() { ret i32 0 }`, `declare i32 @g(i32)` (array of `LLVMTypeRef`), verifies clean, and exercises the verifier failure path (error written to the out-param, read back, disposed).
Remaining for this slice: repeat on Linux (apt `llvm-21-dev` link flags — no Docker daemon is available in this workspace to verify) and `@Link` cannot discover libLLVM from pkg-config. The `eiwac build -L/-l` clang warnings are fixed (compile phase drops link-only flags; verified 0 warnings on the smoke build).

```kotlin
@Header("<llvm-c/Core.h>")
lib NativeLLVM {
    ... // see samples/selfhost_llvm_smoke.ei
}
```

Acceptance met on macOS: `run` writes `.ll` with `define i32 @f()` and `declare i32 @g(i32)`; `build` links and runs; error out-param is read and disposed with `LLVMDisposeMessage`.
Traps found: `LLVMVerifierFailureAction` must be `2` (`LLVMReturnStatusAction`) — `0` = `LLVMAbortProcessAction` aborts the process; `eiwac run` (JIT) resolves LLVM symbols because the `eiwac` host already links libLLVM, but a `build` binary needs explicit `-L/-l`. The `@Int32`-on-all-`Int`-params trap was fixed by ADR 81 (per-position annotation).
If a future unknown fails: array of `LLVMTypeRef` or out-params unsupported → add a tiny C wrapper (the `src/runtime/third_party/` pattern); string conversion missing → add it to `std/core.ei`; bitwise needed → close G1 first.

## Frontend starter — lexer em Eiwa (2026-12-18)

Layout do pacote: `selfhost/src/support/` (primitivos compartilhados, `ascii.ei`), `selfhost/src/frontend/` (`token.ei` com `TokenKind`/`Token`, `lexer.ei`, `ast.ei`, `parser.ei` + `parser/{core,expression,statement,declaration}.ei`), `selfhost/src/sema/` (`types.ei`, `context.ei`, `flow.ei`, `infer.ei`, `checker.ei` entrada/split em módulos acyclic), `selfhost/src/ir/` (`module.ei` valores de IR, `lower.ei` AST -> IR), `selfhost/src/backend/` (`llvm_native.ei`, `llvm.ei`, `llvm_codegen.ei`, `link.ei`) e `selfhost/src/driver/` (`driver.ei`, com `selfhost/src/main.ei` fino); testes espelham as camadas em `selfhost/test/frontend/`, `selfhost/test/sema/`, `selfhost/test/ir/`, `selfhost/test/backend/` e `selfhost/test/driver/`. Imports de `selfhost/src` usam a raiz do pacote (`".support.ascii"`, `".frontend.lexer"`); testes em `selfhost/test` usam `".src.frontend.lexer"` / `".src.backend.llvm"` e rodam dentro do pacote com `cd selfhost && ../bin/eiwac test` (a suíte da raiz também cobre via resolução package-aware; ADR 85).

`selfhost/src/frontend/lexer.ei`: primeiro slice do frontend (`Lexer`, `lex`; `TokenKind`/`Token` em `selfhost/src/frontend/token.ei`). Agora cobre o conjunto completo de keywords e símbolos do lexer Stage 0 (incluindo `!is`, brackets, `?`/`?.`/`?:`, `!!`, bitwise/shift/logical, `->`, bool literal), comentários `//`, literais int/double/string com escapes e interpolação `${...}` (chaves aninhadas/strings internas como um único `StringLiteral`), usando constantes nomeadas `Ascii` em `selfhost/src/support/ascii.ei` para bytes; erros (string não terminada, caractere desconhecido) lançam `Exception` com posição. Testes em `selfhost/test/frontend/lexer_test.ei` (5 blocos: posições/tokens, todos os keywords, todos os símbolos, interpolação, comentários/doubles/erros). AST/parser starter em `selfhost/src/frontend/ast.ei` (`Expr`/`ExprKind` com literais int/double/string/bool, `Identifier`, `ArrayLiteral` (`elements`), `MapLiteral` (`elements`), `Member`, `Index`, `Unary`, `Binary`, `Call` (`receiver`/`index`/`args`), `For`, `Try`/`Throw`/`When` em posição de valor; `Stmt`/`StmtKind` com `Expression`, `ValDecl`, `VarDecl`, `Assign`, `Return`, `If`, `While`, `For` (`indexName`/`itemName`/iterable/body), `Try` (`catches: List<CatchClause>`), `Throw`, `When`, `Leave`, `Block`; `CatchClause` (`name`/`typeNames`/`statements`), `WhenArm` (`conditions`/`isElse`/`expr`/`statements`), `EnumDecl` (`name`/`variants`/`valueType`) e `Program.enums`; `ImportDecl`, `TestDecl`, `InitDecl`, `Param`, `FunBody`, `FunDecl`, `Program`) e `selfhost/src/frontend/parser.ei` (entrada `parse`, com `parser/{core,expression,statement,declaration}.ei`; `import { ... } from "..."`, blocos `init { ... }` e `test "..." { ... }`, `fun name(params): Type` com corpo `= expr` ou bloco `{ ... }`, `enum Name [: Type] { V1, V2 }` (vírgula final aceita; valores `= expr` rejeitados explicitamente), `val`/`var` com tipo opcional, atribuição, `return`/`leave` com limite de linha e valor opcional, `if`/`else if`/`else`, `while`, `for (iterable) { ... }` com header opcional `item ->` / `index, item: Type ->` (tipos consumidos, não armazenados; também em posição de valor em `val`/`var`, atribuição e `return` como `ExprKind.For`), literais de array `[a, b]` / `[]` e mapas `[k of v]` (operador infix `of` entre comparação e igualdade), `try { ... } catch (e: A | B) { ... }` / `catch (e) { ... }` / `catch { ... }` e `throw expr` (também `try` em posição de valor em `val`/`var`, atribuição e `return`/`leave`, e `throw` como valor de `return`/`leave`), `when` (statement, inicializador/atribuição, `return`/`leave`, corpo de função `= when`, arms de expressão/bloco, múltiplas condições por vírgula, `else`, incluindo sem sujeito), chamadas e pós-fixos encadeados (`receiver.member`, `receiver.method(args)`, `receiver[index]`), expressões com unário `-`/`!`/`~`, `* / %`, `+ -`, shifts `<<`/`>>`, bitwise `&`/`^`/`|`, comparações, `== !=`, `&&`, `||`, parênteses; nós AST com `line`/`col`; erros posicionados), com `selfhost/test/frontend/parser_test.ei` (19 blocos). Typechecker starter em `selfhost/src/sema/` (split em `types.ei`/`context.ei`/`flow.ei`/`infer.ei`, com `checker.ei` como entrada e checagem de funções/programa): `ValueType` (`ValueKind` + nome, com `intType`/`boolType`/`doubleType`/`stringType`/`voidType`/`enumType`, `builtinType` e `isNumeric`; suporta tipos enum nomeados), `Variable`, `Scope`, `FunctionSig`, `Checker`; declara assinaturas de todas as funções em `MutableMap` antes dos corpos (chamadas para frente), infere literais/identificadores/chamadas (checando aridade e tipos dos argumentos), operadores unários/binários (promoção `Int`/`Double` → `Double`, `String` + escalar → `String`, comparação, igualdade, lógicos, bitwise/shift), `val`/`var` com tipo opcional e imutabilidade de `val`, escopos de bloco, `if`/`while` Bool, `when` (statement/valor, braços de expressão/bloco com último expr, `else` obrigatório em valor, condições Bool sem sujeito ou mesmo tipo do sujeito, união numérica das armas), `return` compatível com o tipo da função, fluxo de retorno garantido conservador (`Return`/bloco/`if` com `else`/`when` com `else` e todos os braços retornando; loops não contam), `leave` só dentro de loop e blocos `init`/`test`; imports, array/map literals, for loops, try/throw e member/index/method calls (fora `Enum.Variant`) são rejeitados explicitamente enquanto o carregamento de módulos e a resolução de tipos/membros estão pendentes; erros posicionados via `Exception`. Testes em `selfhost/test/sema/checker_test.ei` (9 blocos). Lowering IR starter: `selfhost/src/ir/module.ei` (`IrModule`/`IrFunction`/`IrExpr`/`IrStmt`/`IrWhenArm`, `IrType.IntType`, operadores `+ - % & | ^ << >> ~ == <`, `IrExprKind.Call`/`When`, `IrStmtKind.Expression`/`When` e mangling compartilhado `irMangledFunctionName`) e `selfhost/src/ir/lower.ei` (AST -> IR para funções `Int` com `val`/`var`, atribuição, expressão descartada, `if`/`else`, `while`, `when` statement/valor com `else` obrigatório em valor, condição Bool em `when` sem sujeito, braço de bloco terminando em expressão, `return`, corpo de expressão e chamadas diretas de funções do mesmo módulo com assinaturas em `MutableMap`, mangling, checagem de aridade e método/std calls rejeitadas; escopos de locais/params; rejeita imports/init/test blocks e formas ainda não suportadas com `Exception` posicionada); `selfhost/src/backend/llvm_codegen.ei` consome IR e emite módulo LLVM verificado via wrappers `Llvm` (pré-declaração de todas as funções, mangling `nome_ParamTypes`, bloco `entry`, allocas de locais/sujeito/resultado de `when` em entry block, `load`/`store`, `add`/`sub`/`srem`/`and`/`or`/`xor`/`shl`/`ashr`/`not`, `icmp` eq/slt, `br`/`condbr`, blocos `when.merge`/`when.body`/`when.next` com sujeito avaliado uma vez e `or i1` para múltiplas condições, `call` via `LLVMBuildCall2`, fallback `ret` para blocos sem terminator, `ret`), roda o passe `mem2reg` e imprime o IR. Paridade textual com os goldens `GoldenAdd`/`GoldenBits`/`GoldenNot` de `samples/golden_ir/arith.ll` e `GoldenSumTo` de `samples/golden_ir/control_flow.ll`. Testes em `selfhost/test/ir/lower_test.ei` (5 blocos, incluindo resolução/mangling/aridade de chamadas, forward/recursivas/zero-args e `when` statement/valor) e `selfhost/test/backend/llvm_codegen_test.ei` (6 blocos: paridade arith com contagem exata de `define`, paridade de control flow com phis/blocos/`mem2reg`, chamadas same-module `call i64 @add_Int_Int`/forward/recursiva/zero-args, `when` com blocos/phi/sujeito avaliado uma vez, máscara de shift em runtime `%shlmask = and i64 %n, 63` e descarte de handles LLVM quando a emissão lança). Pendente: gramática completa (tipos/contracts/unions, interpolação, `when` aninhado em expressões arbitrárias e padrões `is`/`!is`), tipos de array/map/for e try/throw (statements e formas de valor) no checker, `enum` no IR/lowering (declarado e checado no sema, rejeitado no lowering), typechecker completo (contratos/generics/null safety/imports/flow completo), lowering do resto do AST (method/std calls, `for`/`leave`, `try`/`throw`, globais/strings, outros tipos/operadores), expansão do driver (flags, saída objeto, passes) e pipeline de passes. Driver mínimo em `selfhost/src/driver/driver.ei` (`compileSource` roda `check` do sema antes do lowering; `compileFile` usa `File.readOrNull` para distinguir falha de leitura; `emitToFile` rejeita saída igual à entrada via realpath antes de escrever; `resolveCliArgs` valida uso `selfhost <input.ei> [output.ll]`) e `selfhost/src/main.ei` fino; testes em `selfhost/test/driver/driver_test.ei` (2 blocos: chamadas, `val` duplicado, round-trip de arquivo, entrada ausente, proteção da entrada, args/usage); como o driver roda o checker starter, fontes com arrays/map/for/try/member continuam rejeitadas pelo checker até os slices de sema (fontes com `when` e `enum` passam o checker, mas `enum` ainda é rejeitado no lowering); binário nativo precisa dos mesmos flags LLVM (`-L$(llvm-config --libdir) -lLLVM-21`).

## Slice ladder (after Slice 0; one PR each)

1. Context/module/builder/int/ptr/function types; emit one function (§done by Slice 0).
2. Globals, string constants, allocas/loads/stores with opaque-pointer discipline (§starter 2026-12-18: package `selfhost/` with `selfhost/src/backend/llvm_native.ei` (raw `NativeLLVM` lib block) and `selfhost/src/backend/llvm.ei` (`Llvm` wrappers for context/module/builder, int types, globals, string constants, `alloca`/`load`/`store`/`add`/`ret`, `verify` returning `String?` error, `printToString` copying+disposing, `printToFile` returning `String?`); `selfhost/test/backend/llvm_test.ei` covers IR text, verifier error path and printToFile — IR lowering starter + `arith`/`control_flow` golden parity + same-module calls + `when` lowering landed in `selfhost/src/ir/` + `selfhost/src/backend/llvm_codegen.ei`; lowering of method/std calls/types/remaining statements still pending).
3. Control flow: blocks, `br`/`condbr`/`switch`, `phi` (§starter 2026-12-18: `selfhost/src/backend/llvm_native.ei` + `llvm.ei` bindings/wrappers for `int1`, `LLVMBuildICmp` with typed `enum IntPredicate: Int` (C codes via `.value`), `LLVMBuildBr`/`CondBr`, `LLVMBuildPhi`+`LLVMAddIncoming`, `LLVMBuildSwitch`+`LLVMAddCase`; `selfhost/test/backend/llvm_cfg_test.ei` covers conditional branch + phi, switch and all 10 predicate opcodes — `if`/`while` lowering via entry-block allocas + `mem2reg` and `control_flow` golden parity landed in `selfhost/src/ir/lower.ei` + `llvm_codegen.ei`; `switch`/`for`/`leave` lowering still pending).
4. Structs/unions/vtables (ADR 47/73) — the hard one; needs named recursive structs (§starter 2026-12-18: `selfhost/src/backend/llvm_native.ei` + `llvm.ei` wrappers for `LLVMPointerTypeInContext`, anonymous/named structs, `LLVMStructSetBody`, `LLVMConstNull`/`LLVMConstStructInContext`, `LLVMBuildStructGEP2`, `LLVMBuildExtractValue`/`InsertValue`; `selfhost/test/backend/llvm_struct_test.ei` covers recursive `Node`, struct value ops and a constant-struct vtable global — AST lowering of type/union/vtable layouts and golden parity still to come).
5. Attributes, atomics, exception frames (§starter 2026-12-18: attributes via `attributeReturnIndex`/`attributeFunctionIndex`, `enumAttributeKind`, `enumAttribute` (throws on kind 0 / unknown name), `stringAttribute`, `addAttributeAtIndex`, `addParamAttribute` (maps param index to C index+1), `addFunctionAttribute`; atomics via typed `enum AtomicOrdering: Int` and `enum AtomicRMWOp: Int` (codes via `.value`), `buildAtomicRMW`, `buildAtomicCmpXchg`; `selfhost/test/backend/llvm_attrs_atomics_test.ei` covers param/return/function enum/string attrs, unknown-attr rejection, all ordering/RMW enum values, 11 integer RMW IR ops and cmpxchg — exception-frame starter: `voidType` wrapper + `selfhost/test/backend/llvm_exceptions_test.ei` covers `EiwaExceptionFrame { [N x i64], ptr }` layout, `_setjmp`/`_longjmp` declarations and `returns_twice`/`noreturn` attrs; actual try/catch lowering into setjmp/longjmp control flow still pending).
6. Target machine, object emission, link driver (§starter 2026-12-18: `initializeTargets` (AArch64/X86 per-target init symbols), `defaultTargetTriple`, `hostCPUName`/`hostCPUFeatures`, `targetFromTriple` (throws with copied LLVM error), `createTargetMachine` (`CodeGenOptLevel`/`RelocMode`/`CodeModel` enums), `createTargetDataLayout`/`copyStringRepOfTargetData`, `setTarget`/`setDataLayout`, `emitToFile` (`CodeGenFileType` ASSEMBLY/OBJECT, returns `String?` error), dispose target machine/data; `selfhost/test/backend/llvm_target_test.ei` emits `.o` and `.s` and checks the write-error path; link driver starter in `selfhost/src/backend/link.ei`: `Link.driver()` (`EIWA_CC` or `cc`) and `Link.linkObjects(objects, output, flags)` spawn+wait returning the exit code; `selfhost/test/backend/link_test.ei` links an emitted `main` object into a runnable binary and checks exit `42` — fallback `zig cc` and cross-target flags still pending).
7. Pass pipeline (`LLVMRunPasses`) + IR dumps (§starter 2026-12-18: `Llvm.runPasses(mod, pipeline, tm)` creates/disposes `LLVMPassBuilderOptions`, returns `String?` from `LLVMGetErrorMessage` copied+disposed via `LLVMDisposeErrorMessage`; `printToString`/`printToFile` cover dumps; `selfhost/test/backend/llvm_passes_test.ei` runs `mem2reg` and asserts alloca removed + verifies, and checks invalid-pipeline error — dev/release pipeline selection (`mem2reg` vs `default<O3>`, `EIWA_OPT_PIPELINE`) still belongs to the future driver).
8. JIT (§starter 2026-12-18: `linkInMCJIT`, `createExecutionEngine(mod)` (takes module ownership, throws `Exception` with copied error), `functionAddress`, `globalValueAddress`, `addGlobalMapping`, `disposeExecutionEngine`; `selfhost/test/backend/llvm_jit_test.ei` creates MCJIT, resolves `add`/`g`, executes `add(20, 22) == 42` through a C trampoline and disposes engine+context — GC-root registration/global mapping policy and driver integration still pending).

Each slice gates on: verifier-clean module, normalized `.ll` equal to Stage 0 on the fixture set, `./bin/eiwac test` still green, and no regression in clean-compile time.

## Definition of "ready to start Stage 1"

All of:
- G1 resolved (bitwise operators shipped, ADR 82).
- Slice 0 green on macOS and Linux.
- G4 measured: two identical builds produce identical objects, or the difference is explained and documented (12 samples green; extend corpus before Stage 1).
- G3 measured: 40k-line project compiled; wall time and peak RSS recorded here (synthetic done 2026-12-17; re-measure on the real CLI+LSP+stdlib graph before Stage 1).
- G5 decided: deferred to the first self-hosted consumer; parity requirements recorded (ADR 83).
- G6 started: initial `.ll` golden corpus committed (done: `samples/golden_ir` + `scripts/ir-golden.sh`, ADR 84, guardrails check 7; extend corpus before Stage 1).
- `docs/architecture.md` module map verified (done 2026-12-18); stage-bump checklist updated in the same PR.

## Non-goals

- Porting passes before Slice 0 passes.
- Replacing the Zig CLI, LSP or stdlib as part of the port.
- Custom LLVM passes (no stable C API) or shelling out to `llc`/`clang` (ADR 46/48).
- Byte-identical binaries across LLVM patch versions; only within a pinned toolchain.
- Promising release builds from the self-hosted compiler before Stage 1/Stage 2 agree on the corpus.

## Slice 0 log

| Date | Platform | Link flags | Arrays of refs | Out-params | Strings | Result |
|---|---|---|---|---|---|---|
| 2026-12-17 | macOS arm64, LLVM 21.1.8 (Homebrew) | `eiwac build -L/opt/homebrew/opt/llvm@21/lib -lLLVM-21` (flags reach the linker; compile-phase warnings fixed 2026-12-17 → 0) | OK: `Standard.gcMalloc(8)` + `storeInt64(i32 as Int)` → `declare i32 @g(i32)` | OK: `Memory.alloc<IntVar>`, `verifyModule` writes error, read via `as Pointer`, `LLVMDisposeMessage` | OK: `String` parameters pass `char*` | PASS; `run` (JIT) and `build` (native) green |