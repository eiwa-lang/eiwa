---
name: eiwa-benchmarking
description: Build trustworthy compile-time and runtime benchmarks, profiling workflows, and performance regression gates for Eiwa.
---

# Eiwa Benchmark Engineering

A benchmark is an experiment, not a demo. Ensure the measurement answers one question.

## Tooling and record (already established)

- Compile-speed harness: `scripts/bench-compile.sh [trials] [project-dir ...]`. It uses a throwaway `EIWA_CACHE_DIR` per scenario, copies sources to a temp dir (never edits a tracked file), and reports cold/edit/warm/check as median[min-max] plus peak RSS. Extend it instead of writing a parallel harness.
- Reference workloads: `cli/`, the synthetic 1000-type project, and the real apps at `~/Projects/avenun/{avenun-web-ei,avenun-api-ei}` (passed as args). Their pinned baseline lives in `docs/perf-plan-incremental-cache.md` §Baseline 2026-12-12.
- Record format (name, purpose, revision, command, environment, cache state, trials, median/spread, baseline/candidate, correctness, interpretation) is applied there — reuse it for new entries.
- Correctness gate before accepting any perf number: `scripts/guardrails.sh` (Zig tests, full native suite, JIT-vs-AOT parity, deterministic deps object).
- Process: `AGENTS.md` §Mandatory Performance Workflow. Do not pin suite sizes or test counts (the suite grows); name the command (`./bin/eiwac test`).


## Benchmark categories

### Compiler
- compiler build;
- clean compile;
- no-op incremental compile;
- single-module edit;
- dependency edit;
- large project compile;
- parallel compile scaling;
- peak memory and allocations;
- phase and LLVM pass timings.

### Generated programs
- startup;
- throughput;
- latency distribution;
- allocation rate;
- memory footprint;
- binary size;
- representative application workloads.

## Method

1. State the hypothesis and expected effect.
2. Select a representative workload and baseline.
3. Pin compiler revision, LLVM revision, target, flags, machine, OS, and cache state.
4. Warm up where appropriate; distinguish cold from warm.
5. Run repeated trials and report median plus dispersion (e.g. p90 or standard deviation).
6. Avoid concurrent noise and thermal/power confounders.
7. Keep raw results and scripts versioned.
8. Run correctness tests alongside performance tests.
9. Compare against a baseline and define a regression threshold based on observed noise.
10. Re-run suspicious or surprising results.

## Statistical discipline

Do not report a single fastest run. Avoid claiming improvements smaller than measurement noise. Use paired runs when practical. Report absolute values as well as percentage change.

## Required benchmark record

- benchmark name and purpose;
- source/workload revision;
- command line;
- environment;
- warm/cold cache;
- number of trials;
- median and spread;
- baseline and candidate;
- correctness status;
- interpretation and limitations.

## Anti-patterns

- comparing different optimization levels;
- changing LLVM version and source code simultaneously;
- benchmarking only toy programs;
- omitting cache state;
- measuring compiler startup as total compile time without saying so;
- accepting a speedup while ignoring memory or binary-size regression.
