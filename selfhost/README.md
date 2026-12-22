# Selfhost — Compilador Eiwa em Eiwa (Guia e Glossário)

Este diretório contém o pacote `selfhost/`, onde o compilador Eiwa está sendo
reescrito na própria linguagem Eiwa para chegar ao **Stage 1** (compilador
hospedado em si mesmo). Hoje o compilador oficial ainda é o Zig (`eiwac`); o
selfhost concluiu o **readiness do Stage 0** (gates verdes em macOS e Linux,
2026-12-22) e está em desenvolvimento incremental rumo ao Stage 1, com slices
experimentais que já lexam, parseiam, checam tipos, baixam para IR e emitem
IR LLVM.

> Estado atual: `lexer`, `parser`, `checker` primitivo, `ir` starter, codegen
> LLVM com paridade nos goldens `arith`, `control_flow`, `when_enum`,
> `type_methods`, `contract_dispatch` (contratos/vtables/fat pointers),
> `union_anon` (uniões anônimas/descritores/`is`/`as`) e `string_ops`
> (String literals/templates/`.length`),
> wrappers de backend/link/JIT e driver mínimo (`selfhost <entrada.ei> [saída.ll]`).

## O que é self-hosting?

**Self-hosting** (auto-hospedagem) é quando um compilador consegue compilar o
próprio código-fonte. A transição é feita em estágios para evitar “big bang”:

| Termo | Significado |
|---|---|
| **Stage 0** | O compilador confiável atual, escrito em Zig (`eiwac`). Gera os binários que compilam o selfhost. |
| **Stage 1** | A primeira versão do compilador escrita em Eiwa, compilada pelo Stage 0. |
| **Stage 2** | O Stage 1 compilando o próprio código-fonte em Eiwa. Se o resultado for reproduzível e passar nos mesmos testes/goldens, o bootstrap fecha. |
| **Bootstrap** | O processo de usar um estágio para construir o próximo e verificar que os artefatos concordam. |
| **Ready / readiness** | O conjunto de provas e gates que precisa estar verde antes de promover o selfhost a compilador principal (ex.: Slice 0 no Linux, determinismo, goldens, corpus real de CLI/LSP). |
| **Slice** | Um incremento pequeno e verificável do port (ex.: “chamadas de função no IR” ou “lexer cobre todos os tokens”). |
| **Stub** | Símbolo mínimo gerado para satisfazer o linker quando uma função ainda não foi portada. |

## Pipeline do compilador

```
fonte .ei
   │
   ▼
[1] lexer        selfhost/src/frontend/lexer.ei     fonte -> List<Token>
   │
   ▼
[2] parser       selfhost/src/frontend/parser.ei    tokens -> Program (AST)
   │             + parser/{core,expression,statement,declaration}.ei
   ▼
[3] sema         selfhost/src/sema/checker.ei       valida tipos/escopos/retorno
   │
   ▼
[4] lower        selfhost/src/ir/lower.ei           AST -> IrModule
   │
   ▼
[5] codegen      selfhost/src/backend/llvm_codegen.ei  IrModule -> LLVM IR
   │             + llvm_codegen/{binary,calls,context,declarations,emitter,strings}.ei
   │             (verifica módulo, roda mem2reg)
   ▼
IR textual (.ll)  ──►  futuro: objeto/binário (link.ei + target machine)
```

O **driver** (`selfhost/src/driver/driver.ei`) apenas orquestra essas fases; a
CLI fina (`selfhost/src/main.ei`) faz parsing de argumentos e delega ao driver.
Erros do selfhost carregam `line`/`col`/`hint`/`severity` no `CompilerError`
(`selfhost/src/support/diagnostics.ei`) e são renderizados em stderr pelo
`std.diagnostics` (cores/`NO_COLOR`/TTY, trecho com gutter/caret, `help:` e ICE).

### O que cada parte faz

- **Frontend (`src/frontend/`)**: transforma texto em estruturas de sintaxe.
  - `lexer.ei`: bytes → `TokenKind`/`Token` com `lexeme`, `line` e `col`.
  - `ast.ei`: define valores de AST (`Expr`, `Stmt`, `Program`, `FunDecl`,
    `WhenArm`, `CatchClause`, etc.) e construtores; não contém algoritmos.
  - `parser/`: consome tokens recursivamente e devolve `Program`. `core.ei`
    mantém o cursor/helpers; `expression.ei` cuida de literais, pós-fixos e
    precedência; `statement.ei` de blocos, controle de fluxo, `when`, `try` e
    slots de valor; `declaration.ei` de `import`/`init`/`test`/`fun`.
- **Sema (`src/sema/`)**: também chamado de **typechecker**. Percorre o AST e
  valida regras que o parser não consegue verificar (tipos de operandos,
  escopos, `val` imutável, `return` compatível, retorno garantido, braços de
  `when`, aridade/tipos de chamadas). Erros lançam `CompilerError` com posição.
  Módulos: `types.ei` (tipos/escopos/assinaturas), `context.ei` (`Checker` e
  tabela de símbolos), `flow.ei` (retorno garantido), `infer.ei` (inferência
  recursiva de expressões/statements) e `checker.ei` (entrada `check` e
  checagem de funções/programa).
- **IR (`src/ir/`)**: uma representação intermediária **própria do compilador**
  (sem tipos do LLVM). `module.ei` define os valores (`IrModule`, `IrFunction`,
  `IrExpr`, `IrStmt`, `IrWhenArm`); `lower.ei` converte o AST na IR, resolve
  variáveis locais/parâmetros, escopos, chamadas e validações que dependem de
  tipos/aridade.
- **Backend (`src/backend/`)**: traduz a IR para a API C do LLVM.
  - `llvm_native.ei` é a única FFI crua (`@Header`/`@Alias` + `lib`).
  - `llvm.ei` + `llvm/{support,attrs,output,target}.ei` embrulham a API C com o facade `Llvm` e ciclo de vida explícito
    (`create`/`dispose`).
  - `llvm_codegen.ei` (entrada + `llvm_codegen/{binary,calls,context,declarations,emitter,strings}.ei`) consome a IR, emite funções/basic blocks/instruções,
    roda `mem2reg`, verifica e imprime o IR LLVM.
  - `link.ei` é o único módulo que inicia processos (driver de link).
- **Driver/CLI (`src/driver/`, `src/main.ei`)**: leitura de arquivo, checagem
  semântica, ordenação do pipeline e escrita do `.ll`; no futuro, flags de
  cache/target, saída objeto e passes.

## Estrutura de pastas e dependências

```
selfhost/
├── eiwa.yaml                 # metadados do pacote Eiwa
├── README.md                 # este guia
├── src/
│   ├── main.ei               # CLI fina (args -> Driver)
│   ├── support/ascii.ei      # primitivas sem dependência de outras camadas
│   ├── frontend/             # token, lexer, ast, parser.ei + parser/*
│   ├── sema/                 # types, context, flow, infer + checker.ei (entry)
│   ├── ir/                   # module.ei + lower.ei (AST -> IR)
│   ├── backend/              # llvm_native, llvm, llvm_codegen, link
│   └── driver/driver.ei      # orquestração das fases + I/O
└── test/                     # espelha as camadas: frontend/, sema/, ir/, backend/, driver/
```

Regra de dependência: `support` ← `frontend` ← `sema` ← `ir` ← `backend`;
`driver`/`main` podem importar qualquer fase. Nunca importar para cima ou
introduzir ciclos; `backend` não importa `frontend`/`sema`. Módulos puros
(`frontend`, `sema`, `ir`) não leem arquivos, não fazem spawn e não escrevem
em stdout/stderr — isso fica no driver/link. Leia `AGENTS.md` para o conjunto
completo de regras (um módulo por conceito, split em ~400–500 linhas, imports
package-root `".frontend.lexer"`, etc.).

## Glossário

### Compilação e representações

| Termo | Explicação simples |
|---|---|
| **Token** | Menor unidade significativa do código (identificador, número, `+`, `if`, `when`), com texto (`lexeme`) e posição. |
| **AST** | *Abstract Syntax Tree*: árvore que representa a estrutura do programa (`Program` → funções → statements → expressões). |
| **Parser** | Algoritmo que consome tokens e constrói a AST. Aqui é *recursive descent*. |
| **Expressão vs statement** | Expressão produz um valor (`a + b`, `when (x) { ... }`); statement executa uma ação (`val`, `if`, `while`, `return`). Em Eiwa, valores de `when`/`for` podem aparecer em slots de valor. |
| **Sema** | *Semantic analysis* / typechecking: verifica se o programa faz sentido além da sintaxe (tipos, escopos, retorno, imutabilidade). |
| **Inferência de tipo** | Descobrir o tipo de uma expressão sem anotação explícita (ex.: `1 + 2` é `Int`; `1 + 2.0` promove para `Double`). |
| **Escopo (scope)** | Região onde um nome de variável/função é visível; blocos e braços criam escopos que somem ao sair. |
| **Assinatura (signature)** | Nome + tipos dos parâmetros + tipo de retorno de uma função; permite validar chamadas antes do corpo. |
| **IR** | *Intermediate Representation*: representação entre AST e linguagem de máquina. A IR do selfhost (`IrModule`/`IrFunction`/`IrExpr`/`IrStmt`) é própria e independente do LLVM. |
| **Lowering** | Ato de transformar uma representação de nível mais alto (AST) em outra mais baixa (IR) — “baixar” o nível. |
| **Codegen** | Geração de código final (aqui, IR do LLVM) a partir da IR do compilador. |
| **Mangling** | Codificar tipos no nome do símbolo (ex.: `add(a: Int, b: Int)` → `add_Int_Int`) para evitar colisões e permitir sobrecarga/instanciação. |
| **Golden IR** | Arquivo `.ll` de referência gerado pelo Stage 0 que o selfhost deve reproduzir textualmente (`samples/golden_ir/`). Teste de **paridade** compara o IR normalizado contra esse golden. |

### LLVM e geração de código

| Termo | Explicação simples |
|---|---|
| **LLVM** | Infraestrutura de compilação usada como backend; o selfhost só fala com ela pela C API (`libLLVM`). |
| **Context / Module / Builder** | No LLVM: `Context` guarda estado global de tipos/símbolos; `Module` é um arquivo de IR com funções/globais; `Builder` posiciona onde as instruções são inseridas. Todos precisam ser liberados (`dispose`). |
| **Basic block** | Sequência reta de instruções LLVM sem desvios no meio; termina com uma instrução terminadora (`ret`, `br`, `condbr`, `unreachable`). |
| **CFG** | *Control Flow Graph*: grafo de basic blocks ligados pelos saltos; representa `if`, `while`, `when`. |
| **Terminator** | Instrução que fecha um basic block (`br`, `condbr`, `ret`, `switch`, `unreachable`). Bloco sem terminator é IR inválido. |
| **Alloca / load / store** | Alocar espaço na pilha (`alloca`) e ler/escrever valores nele. É como o codegen modela variáveis locais mutáveis antes da otimização. |
| **Entry block** | Primeiro basic block de uma função; nossas allocas de variáveis locais e resultados de `when` são inseridas ali. |
| **Mem2reg** | Passe LLVM que promove `alloca`/`load`/`store` simples para registradores SSA com `phi`. É o que faz o golden `control_flow.ll` ter `phi` em vez de `load`/`store`. |
| **SSA** | *Static Single Assignment*: cada valor é definido uma vez e recebe nome (`%x`); em pontos de junção usa-se `phi` para escolher o valor certo por predecessor. |
| **Phi** | Instrução que escolhe um valor conforme o bloco de onde veio o salto (ex.: `%when_res.0 = phi i64 [ 3, %when.body ], [ 2, %when.body1 ]`). |
| **Verifier** | Checagem do LLVM que garante que o módulo é IR válido (tipos, terminadores, dominância); `Llvm.verify(mod)` retorna mensagem de erro ou `null`. |
| **Pass / pipeline** | Transformação do módulo (ex.: `mem2reg`, `default<O3>`). O selfhost usa `mem2reg` no dev pipeline. |
| **Target triple / target machine** | Descrição da arquitetura/alvo (ex.: `arm64-apple-darwin`) e objeto que gera assembly/objeto para ele. |
| **Object file / link** | Arquivo `.o` com código de máquina; o linker junta objetos/bibliotecas num executável. |
| **JIT / MCJIT / AOT** | *Just-in-time* (compila e executa em memória, via MCJIT) vs *Ahead-of-time* (gera binário nativo antes de rodar). |
| **ABI** | *Application Binary Interface*: convenções de chamada/layout entre código compilado e bibliotecas externas (ex.: tipo `Int` vira `i64`). |
| **FFI** | *Foreign Function Interface*: chamar código C a partir de Eiwa usando `@Header`, `@Alias`, `@Link`, `@Source`. |

### Tipos e conceitos da linguagem Eiwa

| Termo | Explicação simples |
|---|---|
| **`type`** | Único tipo com estado/identidade em Eiwa; não há herança (`class`/`open`/`abstract`/`override` são proibidos). |
| **`contract`** | Interface pura (só assinaturas), usada para polimorfismo e smart casts. |
| **`skill`** | Trait/mixin reutilizável com corpos de método, sem estado. |
| **`object`** | Singleton estático ligado a um tipo (`Tipo object { ... }`), usado para constantes/helpers. |
| **`enum` / `union`** | `enum` é um conjunto fechado de variantes; `union` é união fechada com despacho exaustivo via `when`. |
| **Generics** | Tipos/funções parametrizadas (`List<T>`, `wrap<T>`) resolvidas por monomorfização. |
| **Nullable / smart cast** | `T?` pode ser `null`; após checar `x != null` ou `when (x) { null -> ... else -> ... }`, o compilador estreita o tipo para `T` em `val`s imutáveis. |
| **`val` vs `var`** | `val` é imutável; `var` pode ser reatribuído. O checker rejeita atribuição a `val`. |
| **`when`** | Controle de fluxo/valor com braços `condição -> expr` ou `-> { bloco }`, múltiplas condições separadas por vírgula, sujeito opcional (`when { ... }`) e `else` obrigatório quando produz valor. |
| **`@Embed`** | Inline no typechecker para funções de controle (ex.: `repeat`, `loop`): o corpo do bloco é embutido no chamador, permitindo `leave`/`leave v` como `break`/valor. |
| **`leave`** | Sai do laço/`@Embed` mais interno (não existe `continue`; use `if`/`else`). |
| **Stackless coroutine** | Implementação de `task {}`/`await` sem pilha separada: o compilador gera uma máquina de estados (`Continuation`) e o `Scheduler` Eiwa alterna execuções. |

### Runtime, GC e representação

| Termo | Explicação simples |
|---|---|
| **GC / Boehm GC** | Coletor de lixo conservativo usado pelo runtime; alocações do compilador devem passar pelos allocators gerenciados (`GC_malloc`-first). |
| **Fat pointer** | Valor de contrato `{ data, vtable }`: ponteiro para o objeto + tabela de funções do contrato. |
| **Vtable / descriptor** | Tabela de ponteiros para métodos de um `(tipo, contrato)`; descritores de `union` servem como identidade para `is`/`when`/serde. |
| **Slice 0** | Prova de que a C API do LLVM é chamável a partir de código Eiwa (strings, out-params, arrays de refs, link); hoje verde no macOS, Linux pendente. |

### Desenvolvimento, testes e revisão

| Termo | Explicação simples |
|---|---|
| **TDD / RED → GREEN** | Escrever o teste que falha primeiro (RED), implementar o mínimo para passar (GREEN) e então refatorar. |
| **Fixture** | Entrada fixa usada por teste (ex.: `.ei`/`.c` ao lado do teste, golden `.ll` em `samples/golden_ir/`). |
| **Probe** | Script temporário pequeno usado para investigar comportamento do Stage 0 ou de uma fase sem virar teste permanente. |
| **Paridade textual** | Comparar o IR gerado pelo selfhost com o golden do Stage 0 caractere a caractere (após a extração das funções `Golden*`). |
| **Slice ladder** | Lista de fatias do backend/port (em `docs/self-hosting-readiness.md`) com critérios de aceite por fatia. |

## Como buildar e testar

```bash
# compilador Stage 0 (Zig)
zig build

# suíte nativa completa (inclui o pacote selfhost)
./bin/eiwac test

# suíte do pacote selfhost
(cd selfhost && ../bin/eiwac test)

# testes específicos de uma camada
./bin/eiwac test selfhost/test/frontend/parser_test.ei
./bin/eiwac test selfhost/test/sema/checker_test.ei
./bin/eiwac test selfhost/test/ir/lower_test.ei
./bin/eiwac test selfhost/test/backend/llvm_codegen_test.ei
./bin/eiwac test selfhost/test/driver/driver_test.ei

# paridade dos goldens (Stage 0)
sh scripts/ir-golden.sh
```

Mudanças em `src/std/*.ei` precisam de `zig build` para atualizar o `bin/eiwac`
embutido. O driver mínimo pode ser construído e executado assim (no macOS com
LLVM 21 instalado via Homebrew):

```bash
./bin/eiwac build -o /tmp/selfhost -L/opt/homebrew/opt/llvm@21/lib -lLLVM-21 selfhost/src/main.ei
/tmp/selfhost entrada.ei saida.ll   # uso: selfhost <input.ei> [output.ll]
```

Limitações atuais do driver: só emite `.ll` textual para o subconjunto que
passa no checker/lowering atuais (`Int`/enum/`type`/`contract`, funções do
mesmo módulo, `if`, `while`, `when`, chamadas diretas e virtuais); ainda não
gera objeto/executável, não carrega
imports/`init`/`test` e não seleciona passes/target.

## Limitações e próximos passos (resumo)

- **Frontend:** faltam declarações (`skill`, `object`, `union`, `lib`,
  anotações), generics/nullable/tipos compostos,
  lambdas/trailing blocks, `try`/`throw`
  fora de slots e `when` aninhado em expressão arbitrária.
- **Sema:** tipos primitivos + tipos `enum`, `type` nomeados, `contract` e
  uniões anônimas `A | B` (declarações, campos, construtores, métodos,
  implementação/conformidade de contratos, `Enum.Variant`, `when` sobre enum,
  exaustividade de união, `is`/`as`; enums tipados `: T` ainda são rejeitados
  porque o parser não lê `= valor` nas variantes); rejeita
  arrays/map/for/try/index/imports; falta fluxo de exceções, generics e módulos.
- **IR/backend:** funções com retorno/parâmetros `Int`/`Double`/String/Bool/enum/tipo
  nomeado/contrato/união, subset de operadores (inclui `*` e `/`, comparações,
  `&&`/`||`/`!`, promoção `Int`→`Double`), literais e templates de String
  (partes String, Int, Bool e Double), `.length`, concatenação
  `String + String/Int/Bool/Double`, igualdade `String == != String` e `when` com sujeito String, declarações
  `enum`/`type`/`contract`, construtores, campos/métodos, variantes em `when`,
  vtables constantes e despacho virtual com fat pointer `{ ptr, ptr }`, uniões
  anônimas `A | B` com descritores Wyhash e `is`/`as` (inicialização de runtime
  das variantes ainda não é emitida), `leave` bare em `while`; faltam
  `for`/`leave` com valor, `try`/`throw`, std calls,
  concatenação/interpolação de objetos/tipos nomeados, globais,
  declarações `union` nomeadas, switch e paridade do selfhost com os goldens
  restantes (`generic_fn`, `lambda_closure`, `exception`, `graph_cli`,
  `graph_lsp`), além de `arith`/`control_flow`/`when_enum`/`type_methods`/
  `contract_dispatch`/`union_anon`/`string_ops`.
- **Driver/readiness:** CLI completa, saída objeto, passes, validação Linux
  do Slice 0 e determinismo debug/cross; corpus golden real de CLI/LSP já
  existe em `samples/golden_ir/graph_*.ll`.

## Onde ler mais

- `AGENTS.md` — regras de layout, camadas, estilo Eiwa e regras críticas.
- `docs/architecture.md` — arquitetura do compilador Stage 0 e slices selfhost.
- `docs/self-hosting-readiness.md` — evidências, gates e slice ladder.
- `docs/decisions.md` — ADRs (contratos, unions, determinismo, selfhosting etc.).
- `docs/language_tour.md` — sintaxe e semântica completa da linguagem.
- `samples/golden_ir/` — casos e IR de referência do Stage 0.
- `scripts/ir-golden.sh` — verificador de paridade dos goldens.
