---
name: eiwa-language-design
description: Design Eiwa language features and abstractions for expressive semantics, fast compilation, efficient LLVM output, and eventual self-hosting.
---

# Eiwa Language Design for the Best of Both Worlds

The normative sources are `docs/decisions.md` (ADRs) and `docs/language_tour.md` (syntax). Read the relevant ADR before proposing a change; never infer Eiwa semantics from another language's examples.

Relevant ADRs: 25 (composition: `type`/`contract`/`skill`/`object`, no inheritance), 26 (import visibility), 28 and 72/73 (unions, closed and structural), 33/66 (`enum`), 53/64/65/67/69/71/76/77 (control flow: no `return` in lambdas, `leave`, `for`/`if`/`try` as values, `@Embed`, `init {}`), 62 and 75 (serde `@Alias`, user annotations).

Evaluate every proposed feature across four dimensions:
1. user ergonomics and clarity;
2. frontend/compiler implementation cost;
3. generated runtime cost;
4. impact on self-hosting and tooling.

## Feature review checklist

For every feature, document:
- syntax and grammar complexity;
- name resolution and type-checking complexity;
- inference/search complexity and worst-case behavior;
- diagnostic quality;
- generic/code specialization implications;
- runtime representation;
- LLVM lowering strategy;
- binary-size implications;
- incremental invalidation behavior;
- implementation feasibility in Eiwa itself.

## Design inspirations

### From Rust
- algebraic data types and exhaustive pattern matching;
- explicit mutability and ownership concepts where useful;
- predictable value layouts;
- trait/contract constraints and static dispatch;
- careful specialization and monomorphization policy.

### From Kotlin
- expressive APIs and readable type modeling;
- value-oriented wrappers;
- extension-like ergonomics if they do not create hidden costs;
- inline abstractions where their semantics are clear.

### From Go
- simple syntax and low-friction tooling;
- fast compilation as a first-class language property;
- straightforward module/package model;
- readable concurrency and build behavior.

## Avoid

- implicit compiler work with unpredictable worst-case complexity;
- inference rules that cause exponential search;
- implicit boxing or allocation in common paths;
- uncontrolled generic specialization;
- language features that require expensive global analysis without compelling value;
- syntax sugar that makes diagnostics or self-hosted parsing needlessly complex.

## Eiwa-specific caution

Read `docs/decisions.md` and the actual definitions in `src/std/core.ei` / `src/core/type_system.zig` before recommending changes to `type`, `object`, `contract`, `skill`, `enum`, generics, modules, or the memory model. Do not invent repository structure or current semantics.

## Decision record

For significant language changes, provide alternatives, semantic consequences, compile-time costs, runtime costs, migration impact, and a minimal prototype/benchmark plan.
