# r2022b-fixes branch — review notes for the author

Szia Bálint — this branch fixes the bugs found while auditing wcgmin (same treatment as
the wcunc r2022b-compat and usysfit r2022b-gss branches) and repairs the hidden
dependency on wcunc. Small commits; the ones to think hardest about are the vendored
helper functions and the local getWorstCasePerturbation, because they change the
analysis behaviour (for the better, but they make the old test reports incomparable —
see the last section).

1. **The complex-block power iteration never ran in this repository.** `onepiter` calls
   `oblk2ds`/`munochk`/`s4vecp` (and `munochk` needs `osbal`) — none of them existed
   here; they live in wcunc's `wcgainlbgrid` folder. The bare `catch` in `onepiter`
   swallowed the `UndefinedFunction` error and returned zero perturbations, so for
   all-complex uncertainty the "worst-case lower bound" was silently the nominal gain.
   The four helpers are now vendored from wcunc's fixed branch, and the two files that
   were byte-identical to wcunc's pre-fix copies carry the same fixes as there
   (`wclowc`: unreachable duplicated `nargin==4` default branch; `onepiter`: narrowed
   catch, warning id `wcgmin:onepiterFailed`).
2. **`wcgainlb` fed WCGBNB-format `{L,R}` cells to the RCT-internal
   `LFTBlockWrapper.getWorstCasePerturbation`**, which fails on nonzero cell data in
   R2022b ("Undefined function 'conj' for cell"). This only surfaced once the power
   iteration produced real data (point 1) — the zeros from the dead iteration took a
   benign path. The parfor `'conj'` worker errors that killed 5 examples in the 2023
   report were the same failure relayed from the workers. Fixed by porting the local
   implementation from wcunc's `wcgainlbgrid.m` (verified there against built-in
   `wcgain`).
3. **`wcgminOptions` lost three properties in be29fdc** (2018): `DScalingOrder`,
   `MaxDScalingOrder`, `DScalingBackoff` — `fit_D_mu` and through it `stabmax` have
   been broken ever since. Restored with the historical defaults ([], 5, 1e-2). Error
   identifiers (`wcgmin:unknownOption`, `wcgmin:oddOptionArgs`), odd-argument rejection
   and the "oprion" typo fixed.
4. **`provide_example` loaded from the nonexistent `'wcgmin_/examples/'` path** — the
   test runner was broken on any fresh clone. It also relied on `load` poofing `ny`/`nu`
   into the workspace. Both fixed; `run_wcgmin_tests` now builds paths with `fileparts`
   and writes `:`-free report filenames (Windows-illegal).
5. **Control-flow crashes**: `UseInitK=false` crashed (`analyse` left its outputs
   unassigned); `synthesise`'s catch referenced an undefined `iter_cnt`, so a synthesis
   failure died with a secondary error — this is the area of your "untested
   experimental" HEAD commit; the `exist('g_syn')` recovery condition tested a variable
   that never exists in that scope. The failure path now always falls back to identity
   scales with the failing location printed. **Open design point for you:** a real
   `stabmax`-based recovery needs `analyse` to return `Kt` — as written, the recovered
   controller was always discarded.
6. **`pick_freq_grid` emitted NaN/empty frequency grids** on degenerate analysis output
   (`mean(log10([]))`, non-finite peaks, index overflow) — the cause of the 6
   `Control:ltiobject:frdProperties1` example deaths in the 2023 report. Now falls back
   to a generic grid and selects peaks only from finite positive candidates.
7. Smaller: `eval_term_cond` no longer names its output `ans`; display gating in
   `stabmax`; dead `print_sol_check` (referenced an undefined `opt`) removed;
   "soulution" typo.
8. New `test_units.m`: 6 fast tests (< ~4 min) covering the options, the loader, the
   ported/vendored branch-and-bound files, `UseInitK=false`, the frequency-grid
   invariants, and an end-to-end smoke run of example 1.

## Full 31-example run on R2022b (test_report_2026-08-07_22-32-46.txt) vs 2023 report

- **Hard failures: 11 → 0.** All 31 examples run to completion; all six 2023
  `frdProperties1` deaths and all five parfor `'conj'` deaths are gone.
- Where both runs completed, gains mostly agree (e.g. 4: 2.4356 both; 21: 2.1263 both;
  11: 45.55 both) with some heuristic scatter in both directions (2: 7.80 → 1.78
  better; 17: 11.0 → 14.3 worse).
- Eight examples now finish with an **Inf certified gain** (3, 6, 12, 14, 19, 20, 23,
  27). **The finite 2023 numbers for 6/12/14/23/27 are not a valid reference**: they
  were produced with the silently degenerate lower-bound analysis (points 1-2), which
  affected the worst-case samples, the RNG stream consumed by every random-restart
  heuristic, and the termination decisions. An Inf final means the outer
  branch-and-bound analysis cannot certify a finite upper bound (cap 1e5) for the
  controller it found — whether that reflects a genuinely non-robust design, a
  too-small branch-and-bound budget (`maxcount = 10`), or a controller that the now
  honest analysis correctly rejects, is an algorithmic question that needs your
  judgement.
