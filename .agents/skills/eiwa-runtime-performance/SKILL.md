---
name: eiwa-runtime-performance
description: Design efficient Eiwa runtime representations and generated programs using Rust-like control and Kotlin-like value ergonomics.
---

# Eiwa Runtime Performance Engineering

This skill focuses on the performance of programs compiled by Eiwa, distinct from compiler execution speed.

## Eiwa repo anchors

- The runtime is mostly Eiwa code under `src/std/` (`core.ei`, `collections.ei`, `string.ei`, `coroutines.ei`, `thread.ei`, `atomic.ei`) plus C helpers in `src/runtime/`; allocations go through Boehm (`getHeapAllocFn`, `prefer_gc_alloc`; `EIWA_GC_ATOMIC=0` disables atomic unscanned payloads).
- Representation rules are normative in ADR 47 (contract dispatch = `{data, vtable}` fat pointer), ADR 20/39 (closures = `{fn, env}`, mutable captures boxed), ADR 28/73 (boxing only at union/erasure boundaries), ADR 59 (string templates allocate one buffer, O(L) copies), ADR 63 (`Map` iteration is an O(n) zero-alloc live view), ADR 48/51/56 (stackless coroutines, thread-pool dispatchers, cooperative I/O waiters).
- `type` instances are GC-managed heap objects (ADR 25: the only declaration with state and identity); primitives are value-in-pointer only at union/erasure boundaries. `equals`/`hashCode` are synthesized structurally (ADR 29), so don't assume reference identity in comparisons.
- Measure with real Eiwa programs: `samples/benchmarks/` and the apps under `~/Projects/avenun/`. For generated-binary size/latency, compare `eiwac build --release` before/after.


## Design principles

- Prefer value semantics when they simplify reasoning and enable efficient representation.
- Make object identity explicit where it matters; do not impose identity overhead on pure values unnecessarily.
- Keep common data layouts compact and predictable.
- Minimize allocations and pointer chasing in hot paths.
- Favor contiguous storage and cache locality.
- Avoid hidden copies and implicit boxing.
- Make dispatch costs visible; enable devirtualization where semantics permit.
- Use escape/lifetime analysis only when the compiler can prove safe transformations.
- Provide efficient strings, slices, arrays, maps, and option/result representations.
- Make bounds checks removable when range analysis proves safety.
- Treat atomics, synchronization, and memory ordering as explicit semantic contracts.

## Rust-inspired ideas (not automatic requirements)

Ownership and borrowing can enable predictable lifetimes and reduce runtime overhead, but they impose language complexity. Evaluate whether Eiwa needs static ownership, region/lifetime inference, uniqueness, or a simpler model. Never promise Rust-like safety without equivalent guarantees.

Zero-cost abstraction means abstraction overhead is absent after compilation when semantics permit—not that every abstraction is free in all contexts.

Monomorphization may improve runtime speed but can increase compile time and binary size. Compare it with dictionary passing, type erasure, or hybrid specialization.

## Kotlin-inspired ideas

Value classes and inline functions show how ergonomic abstractions can avoid wrappers or call overhead in favorable contexts. But boxing may reappear at generic, nullable, or interface boundaries. Eiwa should define representation rules explicitly and test boundary cases.

## Measurement

Use microbenchmarks and end-to-end workloads. Measure throughput, latency distributions, allocations, peak memory, cache behavior where available, binary size, and startup time. Avoid optimizing synthetic loops at the expense of realistic applications.

## Safety

No optimization may violate aliasing, ownership, lifetime, overflow, exception, concurrency, or observable evaluation-order semantics.
