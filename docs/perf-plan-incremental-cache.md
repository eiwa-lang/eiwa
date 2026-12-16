# Plan: Incremental Cache & Fast `eiwa run` (Go-like)

> **Living document** — tracks implementation status so work can be resumed
> in a later session. Update the Status table and "Current focus" when
> stopping/continuing.

## Goal

`eiwa run` / `eiwa build` warm ≈ Go: **~0.01s when unchanged** (cache hit),
**link-floor (~0.2-0.3s) when only the entry module changed** (Phase A2+).

## Engineering skills & workflow

Work on this plan follows the compiler engineering strategy in
[AGENTS.md](../AGENTS.md) and the specialist skills in `.agents/skills/`:

- `eiwa-compile-time` — phase-level metrics, query granularity, acceptance
  criteria (parse / symbols / typecheck / interface extraction / lowering /
  LLVM module are the candidate query units for A4).
- `eiwa-benchmarking` — hypothesis first, pinned environment, median + spread,
  raw results versioned; gains smaller than noise are not accepted.
- `eiwa-llvm-backend` — load when touching IR construction, the pass pipeline
  or lowering (A6, `EIWA_OPT_PIPELINE`, verify/codegen split).
- `eiwa-orchestrator` — sequencing across A4/A6/A5.

Metrics kept distinct: `zig build` compiler time (tracked separately, not in
this harness), clean project compile, incremental compile, peak RSS, LLVM
opt/codegen time, generated binary size. No performance change may bypass
language semantics or accepted ADRs; if an ADR blocks a major win, propose a
new ADR instead of silently working around it.

## Guardrails (run before and after every A4/A6 change)

`scripts/guardrails.sh [--skip-build] [--skip-native]` — full run ~3 min:

- `zig build` + `zig build test` (24 Zig unit tests);
- full native suite (`eiwac test`): **1037 tests**, 9 expected XFAIL (~2.5 min);
- JIT vs AOT parity on 11 runnable samples (stdout + stderr + exit code);
- determinism: two cold caches produce **byte-identical** deps object files.

Baseline 2026-12-12 on `perf/compiler-speed`: `ALL 1037 TESTS PASSED`, 11/11
parity, deps object identical. The final binary is *not* byte-identical across
cold caches (linker UUID) — the object bytes are the determinism gate; revisit
at the self-hosting reproducibility gate (ADR 78).

---

## Status Tracker

| ID | Task | Status | Branch | Notes |
|----|------|--------|--------|-------|
| B | ReleaseSafe default + token-indexed reachability | ✅ done | `perf/emitter-hotpaths` | 4x on build |
| A0 | Full-program binary cache in `eiwac` + `run --aot` (build-if-stale + exec) | ✅ done | `perf/incremental-cache` | hit = ~0.01-0.02s |
| A1 | Cache infra: sha256 key (closure sources + eiwac binary + flags), `~/.eiwa/cache/bin`, `EIWA_CACHE_DIR`, `--no-cache` | ✅ done | `perf/incremental-cache` | |
| A2 | Split `emitNativeBinary` into `emitObjectFile(module) → .o` + `linkObjects([.o]) → bin` | ✅ done | `perf/incremental-cache` (736b03b) | temp object unique per pid |
| A3 | Two-unit split emission: deps unit (std + `--module-path` deps, cached object) × entry unit (project code, always emitted) | ✅ **done** | `perf/incremental-cache` (0ad2430) | see sub-tasks below |
| A4 | N-way per-module object cache (granular relink + parallel emission) | 🟨 in progress | `perf/compiler-speed` | promoted: baseline below shows the entry unit re-emitting 17.6k lines per edit; plan in "A4 implementation plan" |
| A5 | (optional) Serialized type-check cache for std/deps modules; export-data-based invalidation (comment-only changes don't rebuild dependents) | ⬜ pending | | measure first |
| A6 | IR-build micro-optimizations (emitter hotpaths, Zig-side) | 🟨 planned | `perf/compiler-speed` | ~50% of the edit loop is `emitModule`; see "A6" |

**Current focus:** A4 — N-way per-module emission, parallelized and cached per
module, plus the thread-safety/per-unit-allocator prerequisite (A4.0). A6
(Zig-side IR-build micro-opt) is a time-boxed spike on top of the same
benchmark; it is independent code, so it can land before or after A4.1.


### A3 sub-tasks

| # | Sub-task | Status |
|---|----------|--------|
| A3.1 | Emitter unit-ownership fields (`unit_modules`, `unit_is_entry`) + `unitOwns` | ✅ |
| A3.2 | Prologue gates: GC ctor entry-only; exception globals entry-defined/others-extern; helpers `internal` linkage | ✅ |
| A3.3 | `declareEnum`/`declareType`/Pass 1d: define own, declare extern others | ✅ |
| A3.4 | Reachability skip in split; body loops filtered by ownership + owned/foreign name sets | ✅ |
| A3.5 | Vtable pass: own defines, others extern-declared (whole-program vtable set visible in every unit for `when is` checks); `isRealVtable` accepts extern constant decls | ✅ |
| A3.6 | Stub pass: only stub own symbols (entry also stubs leftover synthetics) | ✅ |
| A3.7 | Epilogue gates: `emitArgvSupport`/`emitEntryShim` entry-only | ✅ |
| A3.8 | `main.zig` orchestration: module partition (`isDepModulePath`), deps object at `~/.eiwa/cache/objects/<hash>.o`, two-emitter flow + `linkObjects` | ✅ |
| A3.9 | `zig build` + fix compile errors | ✅ |
| A3.10 | **Link-collision fixes** (bugs encontrados ao validar): | ✅ |
| | ① use-after-free no pool loop (`owned_names.put(fname)` com `defer free`) | ✅ |
| | ② helpers `.N` renomeados ainda externos → sweep internaliza `base.N` | ✅ |
| | ③ `lambda_anon_N` colide entre units (contador global) → `internal` | ✅ |
| | ④ `main` duplicado: Pass 3 hybrid-main roda no deps unit → gated por ownership | ✅ |
| | ⑤ stub pass stubbava símbolos dos deps (`coroutines_StackTask`, métodos derivados `log_Logger_error_...`) → set `dep_owned_fns` | ✅ |
| | ⑥ dedupe `seen_types` (clones monomorfizados espalhados por módulos) | ✅ |
| | ⑦ types genéricos base (`List`, `StackTask`) — ctor de template também dep-owned | ✅ |
| | ⑧ **deps.o instável**: `is List<T>` no `equals` genérico referencia vtables de TODAS as instâncias do pool → **pool signature** (nomes ordenados de `classes_ast`) no hash do deps.o | ✅ |
| A3.11 | Functional test: `home` HTTP 200 ✅, `hello` HTML ✅, JIT-vs-AOT MATCH (`hello`, `arrays_and_loops`) ✅, `make build` ✅, `eiwa build app.ei` standalone ✅ | ✅ |
| A3.12 | **Guardrail**: `zig build test` ✅; `eiwac test` **95/95 PASSED** (56.47s) após correção ⑧ | ✅ |
| A3.13 | Benchmark entry-change rebuild = 0,27s ✅; **commit A3 = `0ad2430`** | ✅ |

### Resume checklist (next session)

1. `git checkout perf/compiler-speed && zig build`
2. Working tree **clean** (baseline, `scripts/bench-compile.sh`, `compiler-speed.md`, ADR 78 and the skills committed on `perf/compiler-speed`).
3. Guardrail: `scripts/guardrails.sh` green.
4. Continue from **A4.0** (thread-safety + per-unit arena, below).

---

## Benchmarks (project `example/home`, Apple Silicon)

| Scenario | Before (Debug eiwac, no cache) | After B | After A0/A1 | **After A3 (split)** |
|----------|-------------------------------|---------|-------------|----------------------|
| `eiwa build` (sources unchanged) | 2.78s | 0.65s | **0.02s** | **0.01-0.02s** (binary cache hit) |
| `eiwac build` direct (unchanged) | 2.59s | 0.65s | **0.01s** | **0.01s** |
| `eiwa run` → server responding | ~2.8s + JIT start | — | ≤0.1s to exec | **≤0.1s** (HTTP 200 verified) |
| `eiwa build` (**entry source changed**) | 2.78s | 0.65s | 0.52-0.65s | **0.27s** (deps.o reusado, entry re-emitido) |
| `eiwac test` (95-test guardrail) | 100.76s | 56.59s | 56.59s | **56.47s** (JIT path untouched) |

Warm-breakdown after A3 (what A5 still attacks): frontend+typecheck ~0.15s,
coroutines ~0.05s, entry `emitModule` + LLVM codegen ~0.05s, `cc` link ~0.1s.

### Baseline 2026-12-12 (benchmark record)

Follows the `.agents/skills/eiwa-benchmarking` record format; metrics tracked
per `.agents/skills/eiwa-compile-time`.

- **Purpose:** locate the gap to Go's edit loop and size A4/A6.
- **Command:** `scripts/bench-compile.sh 3 <project>` (throwaway `EIWA_CACHE_DIR`
  per scenario; sources copied to a temp dir — no tracked file is edited).
- **Environment:** macOS 26.5 / Apple Silicon (arm64), Zig 0.16.0, LLVM 21
  (Homebrew), `eiwac` ReleaseSafe, host CPU tuning on, `cc` = Apple clang 21.
- **Cache state:** `cold` = empty cache dir; `edit` = one line appended to the
  entry module; `warm` = identical rebuild (binary cache hit); `check` =
  type-check only.
- **Trials:** 3 per scenario; median `[min-max]`; peak RSS from `/usr/bin/time -l`
  (the RSS probe originally ran without `EIWA_CACHE_DIR`, i.e. against the
  default cache — the values below are the corrected cold measurements).
- **Revision:** `perf/compiler-speed`, baseline `a3703e1` + benchmark harness.

| Target | cold | edit | warm | `check` | RSS (cold) |
|--------|------|------|------|---------|-----------|
| hello (2 lines) | 0.65[0.64-0.66] | 0.16[0.16-0.17] | 0.01 | 0.03 | 173MB |
| `cli/` (1.3k lines) | 0.72[0.71-0.74] | 0.23[0.23-0.25] | 0.01 | 0.04 | 187MB |
| synthetic 1000 types (~10k lines, 1 file) | 1.40[1.37-1.42] | 0.87[0.87-0.91] | 0.01 | 0.07 | 378MB |
| **`avenun-web-ei`** (17.6k lines, 59 files + 4 git deps) | **3.24[3.22-3.35]** | **2.03[2.01-2.04]** | 0.03 | 0.41 | **838MB** |
| **`avenun-api-ei`** | **2.82[2.80-2.84]** | **1.64[1.61-1.66]** | 0.03 | 0.39 | 692MB |

Go reference for a 17k-line / ~60-file program: cold ~0.5-1.0s (stdlib
precompiled and cached), edit-one-package ~0.3-0.6s (only that package +
dependents + link). So the **edit loop is 3-6x off**, and it grows with the
project because every edit re-emits *all* project code in one entry unit.
Peak RSS is also a regression risk to watch (A4 per-unit arenas should cut it).

Phase profile of one `avenun-web-ei` edit build (sampled, ~2.0s total):

| Phase | Share | Where |
|-------|-------|-------|
| frontend + typecheck | ~19% | `core_validate`, `infer*` |
| IR build (Zig emitter) | ~30% | `emitModule` → `emitFunctionBody` / `expression.emitExpression` |
| LLVM machine codegen | ~40% | `LLVMTargetMachineEmitToFile` (O0) |
| verify / mem2reg / link | ~11% | `LLVMVerifyModule`, `mem2reg`, `cc` |

Consequences:
- `check` (0.41s) excludes only ~80% of the loop → typecheck is *not* the
  bottleneck (A5 stays deferred).
- Nothing Zig-side can beat LLVM codegen: the win must come from **not
  recompiling unchanged modules** (A4 cache) and from **emitting modules in
  parallel** (A4 threads). A6 only shaves the 30% IR slice.

**Hypothesis (A4):** partitioning the entry unit per source module and caching
each object (invalidated by a declaration-surface digest) reduces the avenun
edit loop from ~2.0s to ≤0.6s, because only the edited module and any module
whose declaration surface changed are re-emitted, and independent modules are
emitted in parallel.

**Acceptance criteria (both A4 and A6):**
- `scripts/guardrails.sh` passes (Zig tests, full native suite, JIT-vs-AOT
  parity, deterministic deps object).
- cold **and** edit medians measured over ≥3 trials; gain must exceed the
  observed spread (currently ±0.05s on avenun).
- peak RSS not regressed; binary size unchanged if IR/backend changed.
- deterministic output: two builds of the same sources produce the same deps
  object hash.


---

## A4 — N-way per-module (revisited twice)

Original conclusion (small projects): 2-units already default, N-way "marginal".
**Superseded by the 2026-12-12 baseline**: on a real project
(`avenun-web-ei`, 17.6k lines / 59 files) the edit loop is 2.03s, and every
edit re-emits *all* project modules into the entry unit. That is why the loop
grows with the project while Go's stays flat. A4 (N-way) is back on.

### A4 implementation plan (branch `perf/compiler-speed`)

Design:

1. **Unit = one source module** (one AST root in `registry.ordered_modules`).
   The root module (the entry file's module) also owns `main`/`init`,
   `llvm.global_ctors`, argv/exception runtime globals — exactly the gates A3
   already implemented for the current entry unit (`unit_is_entry`).
2. **Ownership**: a unit defines its own functions/types/methods/vtables and
   declares everything else extern. Monomorphized pool types (`classes_ast`)
   stay owned by the root unit (A3 decision E unchanged); other units declare
   them extern.
3. **Parallel emission**: N emitters, one per unit, on
   `min(cpu_count, N)` threads; then one `cc` link of N objects.
   Wall time ≈ max(unit) instead of sum(unit). Unit IR build + codegen is
   ~24ms/module on avenun → ~0.4s wall instead of ~1.4s.
4. **Per-unit object cache**: `~/.eiwa/cache/objects/<program-sig>/<unit>.o`.
   `unit_hash = H(module source ‖ declaration-surface digest ‖ compiler ‖
   target ‖ flags)`, where the declaration-surface digest serializes every
   module's top-level names/types/signatures **with function and `init` bodies
   blanked**. Body-only edits then invalidate only that module; signature
   edits conservatively invalidate all units (Go pre-1.20 behaviour, fine).
   The root unit also keys on the monomorphization pool signature (A3.10-⑧).
5. **Link step unchanged**: one `cc` call with N objects (link floor ~0.1s).

Prerequisites / staging (each step independently testable):

| Step | Work | Guardrail |
|------|------|-----------|
| A4.0 | ✅ **done** — emitter state `threadlocal` (`verbose`, `last_failed_lookup`, `global_*_ast_ptr`, lambda counter, `union_descriptor_names`, `loop_stack`, `try_stack`), one-time LLVM init (atomic guard; Zig 0.16 has no `std.Thread.Mutex`), per-thread arena for the deps unit, deps‖entry emitted concurrently. | bench + guardrails |
| A4.1 | Partition entry into N units, emit **sequentially**, link N objects. No cache yet. This is where symbol-collision bugs surface — reuse the A3.10 checklist (`lambda_anon_N`, helper `.N` renames, derived std methods, `seen_types` clones, vtables) and force per-unit `internal` linkage for generated symbols. | full `eiwac test` suite, JIT-vs-AOT parity, bench |
| A4.2 | Emit units in parallel (worker pool). | same + race-sensitive samples |
| A4.3 | Per-unit object cache + declaration-surface digest; keep the existing whole-program binary cache as the outer layer (unchanged: a warm program still costs ~0.01s). | bench: edit loop should drop to unit time + link (~0.2s) |
| A4.4 | Root unit owns pool determinism check: pool edit invalidates root only. | determinism test (build twice, compare deps hash) |

Expected: avenun edit **2.03s → ~0.4-0.5s**, cold **3.24s → ~1.2-1.5s**
(typecheck 0.41s + parallel units + link). That is Go territory.

#### A4.0 result (2026-12-12)

Interleaved A/B on `avenun-web-ei` (same machine window, 3 cold builds each,
fresh cache): old 3.15 / 3.88 / 3.69s vs new 2.33 / 3.09 / 3.32s — paired
gains −0.37 to −0.82s, i.e. **~−20%** in cold builds. Peak RSS 838 -> 902MB
(**+8%**): both units are alive during codegen.

- The win is `min(deps, entry)`, so it only exists when the entry unit is big.
  Small projects are gated (entry < 128 KiB ⇒ sequential) and keep the old
  time and peak exactly (hello 0.64s/174MB, cli 0.70s/194MB). Without the gate
  they would pay peak for ~0 gain.
- `edit` is unchanged by construction (deps cache hit ⇒ no worker).
- Benchmark noise on this machine is high (±15%); the paired A/B is the
  evidence, not absolute numbers. The `rss` column in the harness used to
  probe with the default cache (wrong); it now uses the scenario cache.

### A6 — IR-build micro-optimizations (time-boxed, independent)

The Zig emitter is ~30% of the edit loop. None of these change codegen
output; each is merged only if it wins >5% on the benchmark.

| # | Candidate | Why |
|---|-----------|-----|
| A6.1 | Instruction name strings (`LLVMBuild*(..., "name")`) → `""` unless `EIWA_DUMP_IR*` is set | LLVM interns a name per instruction; IR dumps are debug-only |
| A6.2 | `isLibFunction` linear scan per emitted function → early return when `libs`/`lib_declarations` are empty, else a `StringHashMap` | called once per function body |
| A6.3 | `"{s}_{s}"` method names via `std.fmt.allocPrint` → `bufPrint` on a stack buffer, dupe only when stored | one heap alloc per method |
| A6.4 | `findVtableGlobal` linear scan over vtables per dispatch → name-keyed index built in the vtable pass | O(vtables) per call site |
| A6.5 | `recordSymbolName` / `fname` dupes → pool strings in one arena | allocation churn |
| A6.6 | Skip `LLVMVerifyModule` outside debug builds (`EIWA_VERIFY=1` to force) | measured 3-7%; safety trade-off — decide last |

Measurement protocol: `scripts/bench-compile.sh 2 <project>` before/after,
plus the full `eiwac test` suite; one candidate per commit.

### A5 — Cache de typecheck (medido, ADIADO)

Previously measured on `example/home` (entry source changed):

| Fase | Tempo | % |
|------|-------|---|
| parse + load | 12ms | 4% |
| typecheck (passes 2a-3) | 49ms | 18% |
| emit + link (entry emit + LLVM codegen + `cc` link) | 211ms | 78% |
| **Total** | **~272ms** | |

**Conclusão (mantida):** typecheck é ~19% do loop (0.41s de 2.03s no avenun).
A5 só economiza isso, com risco alto (serializar AST + symbols). Fica atrás de
A4/A6.


---

## Architecture decisions (validated in design review)

### A. Duplicate symbols under per-module emission — three-way split

| Category | Examples | Solution |
|----------|----------|----------|
| Shared **mutable** runtime state | `eiwa_exception_stack`, `eiwa_active_exception`, `eiwa_argc`/`eiwa_argv` | ~~`eiwa_runtime.o`~~ → **implemented as: owned by the entry unit** (it owns `main`); other units reference them as extern declarations. Same single-definition guarantee, one less object to version. |
| Pure helpers/intrinsics | `eiwa_to_string`, `eiwa_str_replace`, `GC_MALLOC`/`GC_REALLOC` wrappers | **`internal` linkage** per object — private copies, stripped by linker, zero collision risk. |
| `llvm.global_ctors` (GC init) | `__eiwa_gc_init_ctor` | Emitted **only in the entry unit** (owns `main`). |

> **A3 scope note:** implemented as **two units** (deps+std × project) — the
> mechanisms are identical to N-way; two units capture ~90% of the win (deps
> dominate emitted code and rarely change) with far less link surface. See A4
> for the N-way reconsideration.

### B. Transitive invalidation

Cache key covers **sources of the whole import closure** + eiwac binary
(embeds stdlib via `std_modules`) + target triple + flags + `EIWA_BASELINE_CPU`.
Transitive dep changes invalidate by construction. Known coarseness: any
byte change in a dep rebuilds dependents (Go pre-1.20 behavior); refining to
export-data hashing is A5.

### C. JIT (MCJIT) — retained for now, not for `eiwa run`

- `eiwa run` (projects): AOT cache path (build-if-stale + spawn). **Done (A0).**
- `eiwac test`: still JIT — it is the correctness guardrail; migrating it to AOT
  is a separate decision after A3 proves the native path.
- `eiwac run file.ei` (standalone scripts): still JIT (fast for tiny files,
  no project context).

### D. Vtables under `-dead_strip` / `--gc-sections`

~~Register vtable globals in `llvm.used`~~ → **implemented as: whole-program
vtable protocol.** `when (x) is Contract` checks iterate every `_vtable`
global in the module, so each unit pre-declares the *complete* vtable set:
the owning unit defines it (`constant`, with initializer), other units
declare it extern (`constant`, no initializer — accepted as real by
`isRealVtable`). No dead-strip attributes needed because all vtables stay
referenced.

### E. Monomorphized generics & coroutine trampolines

~~`linkonce_odr`~~ → **implemented as: root-unit ownership.** Pool types
(`classes_ast`) are defined only by the entry/root unit; other units reference
them extern. No duplicates → no ODR merging needed. ADR 78 keeps this for
N-way (root module owns the pool), so `linkonce_odr` stays unnecessary.

### Linker strategy

Keep system `cc` driver. `lld`/`mold` detection is low priority (macOS `ld`
link floor measured ~0.1s); revisit only if Linux benchmarks show otherwise.

---

## Known limitations / follow-ups

- Benchmark harness: `scripts/bench-compile.sh [trials] [project-dir ...]`
  (throwaway cache per scenario; reports cold/edit/warm/check). Run it before
  and after every A4/A6 change. `avenun-web-ei` and `avenun-api-ei` are the
  two real projects currently used as reference.
- `argv[0]` seen by the program under `run --aot` is the cached binary path,
  not the entry file basename (JIT shows the basename). Cosmetic; revisit if
  it bites.
- `temp_llvm.o` name is now unique per pid (A2) — concurrent `eiwac` builds
  in the same directory no longer collide.
- Two samples had rotted and are now fixed and in the parity list:
  `composition.ei` (its local `Serializable`/`serialize(): String` collided
  with std.serde's contract, and `object Logger` with std.log's `Logger`) and
  `companion_sample.ei` (`type File` collided with the implicitly visible
  `fs_File`). Both collisions are compiler diagnostics today; see the two
  shadowing gaps in the notes of the samples commit.
