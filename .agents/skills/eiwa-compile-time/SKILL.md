---
name: eiwa-compile-time
description: Optimize Eiwa compiler build time, user-program compilation latency, incremental compilation, throughput, and peak memory.
---

# Eiwa Compile-Time Engineering

Current highest-priority skill. Optimize how quickly Eiwa compiles, without silently degrading correctness or generated-code quality.

## Eiwa repo anchors (facts, not guesses)

Stage 0 tree (Zig). Paths are hints: if one is gone, follow the symbol (`eiwa-self-hosting` §Anchor policy).

- Phase owners: lexer `src/frontend/lexer.zig`; parser `src/frontend/parser/{core,declaration,expression,statement}.zig`; type checker `src/core/type_checker/`; emitter `src/backend/llvm_emitter/{core,expression,statement}.zig`; driver/cache `src/main.zig`.
- Cost centers: `LLVMEmitter.emitModule` (IR build), `emitObjectFile` (verify → `optimizeModule` → `LLVMTargetMachineEmitToFile`), `linkObjects` (`cc`), `computeProgramCacheKey`.
- Modes that already exist: `mem2reg` at `LLVMCodeGenLevelNone` for dev, `default<O3>` with `--release`; override with `EIWA_OPT_PIPELINE`, dump IR with `EIWA_DUMP_IR` / `EIWA_DUMP_IR_PRE`, `EIWA_LLVM_VERBOSE=1` for emitter diagnostics.
- Caches: `~/.eiwa/cache/bin` (whole program; key = closure sources + the `eiwac` binary itself + target/flags + monomorphization pool signature) and `~/.eiwa/cache/objects` (deps/entry split). `EIWA_CACHE_DIR` overrides; `--no-cache` forces the single-module path.
- Benchmark harness already exists: `scripts/bench-compile.sh [trials] [project-dir ...]` (cold/edit/warm/check + peak RSS). Baseline and record format: `docs/perf-plan-incremental-cache.md`. Active backlog: `compiler-speed.md`.
- Commands: `zig build` (ReleaseSafe), `zig build -Doptimize=Debug`, `zig build test`, `./bin/eiwac test`, `./bin/eiwac check`.
- Process: `AGENTS.md` §Mandatory Performance Workflow. Design history: ADR 46 (LLVM/JIT), 58 (binary cache + deps/entry split), 78 (per-module units).


## Measure separately

Track at least:
- clean compiler build time;
- warm compiler build time;
- clean user-project compile time;
- no-op rebuild time;
- one-file edit rebuild time;
- dependency-change rebuild time;
- compile throughput across multiple modules;
- peak RSS and allocation volume;
- time per compiler phase;
- LLVM optimization and code-generation time.

Use representative small, medium, and large projects. Record hardware, OS, LLVM version/build, target triple, optimization level, cache state, and concurrency.

## Go-inspired principles

- Keep phase boundaries simple and data structures compact.
- Avoid unnecessary whole-program work for local changes.
- Make dependency edges explicit.
- Minimize expensive abstraction layers in hot compiler paths.
- Favor fast diagnostics and predictable behavior.
- Parallelize independent work only when contention and determinism are understood.
- Keep the common compile path short; expensive analysis should be justified by optimization benefit.

Do not assume Go's compiler implementation is optimal for Eiwa; use its compilation-loop priorities as design inspiration.

## Rust-inspired incremental model

Consider a query-based architecture:
- pure query: same inputs and compiler configuration produce the same result;
- explicit dependency graph;
- stable query keys and fingerprints;
- cache only expensive, reusable results;
- invalidate dependent queries precisely;
- avoid cache serialization/loading costs exceeding recomputation costs.

Potential query units: module parse, symbol index, type checking, interface extraction, generic instantiation, lowering, LLVM module generation. Choose granularity empirically; overly fine queries can add overhead.

## Profiling protocol

1. Capture end-to-end wall time.
2. Capture phase timings.
3. Profile CPU and allocation hot spots.
4. Inspect lock contention and parallel scaling.
5. Compare cold and warm cache runs.
6. Repeat enough times to report median and spread.
7. Verify benchmark stability before accepting small gains.

## Compile-time anti-patterns

- Re-parsing unchanged modules.
- Re-type-checking unaffected declarations.
- Rebuilding large intermediate structures repeatedly.
- Excessive string allocation in lexer/parser/diagnostics.
- Hashing or serialization on every tiny operation without evidence.
- Global locks around independent module work.
- Unbounded parallelism that increases memory pressure.
- Premature caching of cheap computations.
- Generic monomorphization explosion.
- Running expensive LLVM passes at debug/fast-development settings without need.

## Optimization modes

Distinct profiles already exist; prefer them before inventing new ones:
- `check`: parse/typecheck/diagnostics only (no LLVM) — `eiwac check`;
- `dev`: JIT for scripts, AOT binary cache for projects, `mem2reg` only;
- `release`: `default<O3>` (`--release`);
- `incremental`: binary cache hit (~0.01-0.03s) or deps-object reuse;
- `profile`: phase/trace/IR dumps (see env vars above).

Do not pin suite sizes or test counts in criteria — the suite grows; name the command instead.

## Acceptance criteria

A compile-time optimization is accepted only if:
- correctness tests pass;
- clean and incremental scenarios are measured;
- peak memory is measured;
- generated-code quality is checked if LLVM IR/backend behavior changed;
- the gain is repeatable and larger than measurement noise.
