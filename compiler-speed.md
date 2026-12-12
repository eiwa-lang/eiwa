# Compiler speed: Go-like edit loop

## Goal
Cut the Eiwa project edit loop from 2.0s to ≤0.6s (and cold build 3.2s → ≤1.5s)
on `avenun-web-ei` (17.6k lines / 59 files), matching Go's build model:
per-module caching + parallel module compilation.

Baseline, profile, and design detail: `docs/perf-plan-incremental-cache.md`
("Baseline 2026-12-12", "A4 implementation plan", "A6").

## Tasks
- [ ] 1. Re-run baseline as a regression gate: `scripts/bench-compile.sh 3 <project>` → Verify: numbers within ±0.05s of the recorded baseline.
- [ ] 2. A4.0 thread-safety: make `expression.last_failed_lookup`, `global_*_ast_ptr` and `union_descriptor_names` + lambda counter `threadlocal`; per-emitter arena; `LLVMInitialize*` behind `std.once` → Verify: `zig build test`, full `./bin/eiwac test` suite green (count grows — don't pin it).
- [ ] 3. Ship deps‖entry parallel emission on top of A4.0 (two threads, one object each, same link) → Verify: bench cold −30%+, `hello`/`arrays_and_loops` output identical JIT vs AOT.
- [ ] 4. A4.1 N-way sequential: partition the entry unit per source module, emit each, link N objects; fix ownership/collisions per the A3.10 checklist → Verify: full `./bin/eiwac test` suite green + bench edit not regressed.
- [ ] 5. A4.2 parallel unit emission on `min(cores, units)` threads → Verify: bench edit drops toward max(unit); repeated runs stable.
- [ ] 6. A4.3 per-unit object cache: key = module source ‖ declaration-surface digest (bodies blanked) ‖ compiler ‖ target ‖ flags; root unit also keys on pool signature → Verify: edit one body re-emits one object; signature edit re-emits all.
- [ ] 7. A4.4 determinism + memory: two builds of the same sources produce the same object hashes; peak RSS not above baseline → Verify: `rss` column in bench, hash compare.
- [ ] 8. A6 spike (one candidate per commit, keep only >noise): instruction names behind `EIWA_DUMP_IR`, `isLibFunction` early exit/hash, `bufPrint` for method names, vtable name index, string pool, optional `LLVMVerifyModule` skip → Verify: bench edit −5%+ per accepted candidate.

## Done When
- [ ] `avenun-web-ei` edit median ≤0.6s and cold ≤1.5s on the reference machine.
- [ ] Full `eiwac test` suite green (not a fixed count), `zig build test`, JIT-vs-AOT parity, deterministic objects.
- [ ] Peak RSS ≤ baseline (704MB); no binary-size regression if LLVM output changed.

## Notes
- Order matters: 2 → 3 unlocks the thread work; 8 is independent but touches the
  same hot files, so land it between 3 and 4 to avoid merge churn.
- Fallback: keep the deps+entry split reachable by an env flag while N-way is
  validated (no `--no-cache` for users).
- Measure every change over ≥3 trials; anything under ±0.05s is noise.
