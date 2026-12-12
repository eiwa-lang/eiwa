---
name: eiwa-self-hosting
description: Plan and execute a safe staged transition to an Eiwa compiler implemented in Eiwa, including bootstrap and reproducible builds.
---

# Eiwa Self-Hosting and Bootstrap Engineering

Long-term goal: the Eiwa compiler is implemented in Eiwa. Do not jeopardize the current compiler or current compile-time performance to reach the milestone prematurely.

Project state, ranked gaps and the current de-risking step live in `docs/self-hosting-readiness.md` — read it first, and update it when a gate closes or the stage label changes.

## Current state (verify, don't assume)

- The compiler passes (lexer, parser, type checker, LLVM emitter, driver) are Zig; `eiwac` is the compiler binary.
- Already written in Eiwa: the developer CLI (`cli/src/main.ei`), the LSP (`lsp/src/*.ei`), the standard library (`src/std/`) and the coroutine scheduler (`src/std/coroutines.ei`).
- The only backend is LLVM through the LLVM C API (ADR 48); a self-hosted compiler reaches it via the same `lib`/`@Header`/`@Alias` FFI the stdlib already uses for libc, Boehm GC and curl. **C API mechanics, lifetimes, determinism and the port slice order live in `.agents/skills/eiwa-llvm-c-api/SKILL.md` — load it with this skill.**
- Determinism is load-bearing: cache keys (ADR 58/78) and bootstrap equivalence depend on it. Any nondeterminism in emission must be explained before Stage 1/Stage 2 comparison is meaningful.
- Phase history lives in `docs/roadmap.md`; treat it as history, not a promise — verify the code.
- Process: `AGENTS.md` §Mandatory Performance Workflow; ADRs in `docs/decisions.md` are normative.

## Anchor policy across stages

The file paths in this skill and in `eiwa-compile-time` / `eiwa-llvm-backend` describe the **Stage 0 (Zig) tree**. They are wrong by definition once a pass lands in Eiwa, so:

- Anchor on what survives porting: **symbol names** (`emitModule`, `emitObjectFile`, `linkObjects`, `unitOwns`, `getHeapAllocFn`), **CLI surface** (`eiwac check|build|test`), **env vars** (`EIWA_*`), **ADRs**. Paths are hints, never contracts.
- The single map is `docs/architecture.md`. A self-hosted tree updates that file, not five skills.
- Never cite a path without checking it exists (`git ls-files <path>`, or grep the symbol). If the path is gone, follow the symbol.
- **Stage bump** (one PR, checklist): update `docs/architecture.md`, the anchors in the `eiwa-*` skills, the ADR status in `docs/decisions.md`, and the Stage 0/1 label in this section.



## Readiness gates

Before substantial self-hosted implementation, establish:
- stable lexical, syntactic, and semantic specifications;
- module/package/import behavior;
- stable type system and generic rules;
- diagnostics and source-location infrastructure;
- standard library primitives required by compiler implementation;
- deterministic compiler output;
- broad parser/typechecker/codegen test suites;
- golden tests and end-to-end fixtures;
- a documented LLVM integration boundary;
- a reproducible build process;
- a **stage-bump procedure**: one PR that updates `docs/architecture.md`, the `eiwa-*` skill anchors, the ADR status in `docs/decisions.md` and the Stage 0/1 label (so no doc keeps describing the old tree).

## Staged bootstrap model

- **Stage 0:** trusted existing compiler/toolchain that can build the initial Eiwa compiler.
- **Stage 1:** compiler written in Eiwa, built by Stage 0.
- **Stage 2:** Stage 1 compiler rebuilds its own source.
- Compare Stage 1 and Stage 2 outputs or normalized behavior. Explain expected nondeterminism if byte-identical artifacts are not yet feasible.
- Repeat the bootstrap chain on clean environments and supported targets.

The exact Stage 0 implementation language is a temporary bootstrap detail, not a permanent language dependency.

## Migration strategy

Prefer vertical slices:
1. implement a small Eiwa program that can run under the current compiler;
2. add parser/AST or utility modules;
3. add semantic components;
4. add IR-building abstractions;
5. compile a minimal subset of Eiwa with the Eiwa-written compiler;
6. expand language coverage;
7. establish Stage 1/Stage 2 equivalence;
8. move release builds to the self-hosted compiler only after reliability gates pass.

## Architecture for self-hosting

Keep compiler subsystems modular and testable:
- source management and diagnostics;
- lexer/parser;
- AST or compact syntax representation;
- symbol/module graph;
- type checking and semantic analysis;
- intermediate representation;
- LLVM IR emission;
- optimization configuration;
- target and linker integration.

Avoid making the self-hosted compiler depend on undocumented behavior of the Stage 0 implementation.

## Reproducibility and trust

- pin compiler and LLVM versions;
- record build inputs;
- verify generated artifacts;
- run tests with both Stage 0 and Stage 1;
- compare diagnostics and runtime behavior;
- protect against accidental compiler miscompilation;
- maintain a known-good bootstrap binary/source path.

## Success criteria

Self-hosting is complete only when the Eiwa compiler can build itself from source through a documented, repeatable bootstrap process, with correctness and reproducibility checks—not merely when some compiler components are written in Eiwa.
