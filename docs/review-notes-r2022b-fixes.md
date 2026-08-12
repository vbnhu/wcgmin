# r2022b-fixes branch — review notes for the author

Szia Bálint — this branch fixes the bugs found while auditing wcgmin (same treatment as
the wcunc r2022b-compat and usysfit r2022b-gss branches), repairs the hidden dependency
on wcunc, and — at Bálint Vanek's request — makes the algorithm actually solve the
Aguiar/Apkarian/Noll benchmark examples it silently failed on. The commits are small and
ordered; the second half of the branch contains algorithm-level changes you should
review as a co-author, not just as a maintainer.

## Repository/plumbing fixes (commits 1–8)

1. **The complex-block power iteration never ran in this repository.** `onepiter` calls
   `oblk2ds`/`munochk`/`s4vecp` (+ `osbal`), which only exist in wcunc; the bare catch
   swallowed the `UndefinedFunction` error and returned zero perturbations, so for
   all-complex uncertainty the "worst-case lower bound" was silently the nominal gain.
   Helpers vendored from wcunc's fixed branch; the byte-identical `wclowc`/`onepiter`
   copies carry the same fixes as wcunc's r2022b-compat.
2. **`wcgainlb` fed `{L,R}` cells to the RCT-internal `getWorstCasePerturbation`**,
   which fails on nonzero cell data in R2022b ("conj on a cell") — the source of the
   parfor `'conj'` example deaths. Fixed with wcunc's local implementation.
3. `wcgminOptions` lost `DScalingOrder`/`MaxDScalingOrder`/`DScalingBackoff` in be29fdc
   (2018), breaking `fit_D_mu`/`stabmax` ever since; restored with historical defaults.
   Error identifiers, odd-argument rejection, typo.
4. `provide_example` loaded from the nonexistent `'wcgmin_/'` path and relied on `load`
   poofing `ny`/`nu`; `run_wcgmin_tests` had POSIX-only paths and `:` in filenames.
5. `UseInitK=false` crashed; `synthesise`'s catch referenced an undefined `iter_cnt`;
   the `exist('g_syn')` recovery branch was dead code (and when resurrected, left its
   outputs unassigned — removed; a working stabmax recovery needs `analyse` to return
   `Kt`). `pick_freq_grid` NaN/empty grids fixed (the `frdProperties1` deaths).
6. Smaller: `ans` as output name, display gating, dead `print_sol_check`, typos.

## Algorithm-level fixes (commits 9–13) — please review these closely

The Apkarian benchmark examples with dynamic uncertainty only ever converged by
accident: the first inner analysis crashed on older MATLAB, which forced identity
D-scales and an `Inf` baseline that gave the loop free iterations. On R2022b the
analysis succeeds and five distinct defects surfaced:

7. **Eager inner termination** — the loop quit after a single non-improving iteration.
   Now: stagnation patience of two consecutive non-improving iterations, measured
   against the previous iteration so a descending trajectory resets the counter.
8. **`systune`'s hard goal was silently ignored** — on a hard-goal violation
   (`gHard > 1`) the meaningless soft value was reported as the achieved gain, so the
   loop cycled on controllers whose non-robustness the analysis could not see. All
   synthesis paths (and `check_smu`) now report `inf` when `gHard > 1`.
9. **Grid-mu was trusted on internally unstable loops** — `wcgmin_dyn_anal` now errors
   into the recovery instead (frequency-gridded `mussv` reports benign values there).
10. **Synthesis steps are never reverted (accept-and-crawl)** — rejecting a worsening
    step livelocks (systune deterministically reproduces the same optimum from the same
    warm start); the 2023 runs converged on hard examples precisely by accepting bad
    intermediate controllers and letting the warm start crawl down. On a
    worse-than-analysis step, one retry with identity scales is made and the better of
    the two attempts is accepted; the final controller is the min over all iterations.
11. **`wcgmin_dyn` re-seeded `rng` on every call**, so every outer round replayed
    systune's random restarts from the identical stream state. Seeding now happens only
    once, in the entry points.
12. **Duplicate worst-case samples trigger a random controller restart** (free
    parameters only, preserving companion parametrization) instead of growing the
    scenario set with repeats.

## Benchmark comparison (final full run, test_report_2026-08-10_23-09-42.txt)

Reference: Aguiar/Apkarian/Noll, "Structured robust control against mixed uncertainty"
(IEEE TCST) — the repo's `examples/Results with examples 1-30.pdf` gives their certified
gains on these exact .mat files; all plants are scaled so ~1.0 is the achievable
optimum (their inner relaxation).

| ex | ref | 2023 | final | | ex | ref | 2023 | final |
|----|------|--------|--------|-|----|------|--------|--------|
| 1 | 1.003 | 1.02 | 1.03 | | 17 | n/a | 11.0 | 14.3 |
| 2 | 1.000 | 7.80 | 18.9* | | 18 | 0.992 | 5.78 | 5.78 |
| 3 | 0.978 | fail | 8.88* | | 19 | 1.000 | fail | Inf** |
| 4 | 1.000 | 2.44 | 2.44 | | 20 | 1.210 | fail | 13.5** |
| 5 | 0.991 | 1.33 | 1.25 | | 21 | 1.005 | 2.13 | 2.13 |
| 6 | 1.000 | 1.09 | 1.09 | | 22 | 0.976 | fail | **0.086** |
| 7 | 1.026 | 1.36 | 1.35 | | 23 | 1.079 | 57.5 | 3.56 |
| 8 | 1.000 | 1.00 | 1.00 | | 24 | 0.997 | 11.0 | 12.0 |
| 9 | 0.998 | 6.36 | 5.10 | | 25 | 0.999 | fail | 31.4 |
| 10 | 1.000 | 0.78 | **0.78** | | 26 | 1.000 | 4.17 | 4.17 |
| 11 | 1.000 | 45.5 | 45.5 | | 27 | 0.997 | 1.57 | 1.38 |
| 12 | 0.998 | 4.32 | **0.50** | | 28 | 1.001 | fail | 1.01 |
| 13 | 0.993 | 0.99 | 1.00 | | 29 | 1.020 | fail | 1.25 |
| 14 | 1.000 | 1.00 | 1.00 | | 30 | 1.085 | fail | 1.35 |
| 15 | 1.000 | fail | 137.9* | | 31 | n/a | fail | 1.58 |
| 16 | 1.230 | fail | 1.64 | | | | | |

- **Reliability: 30/31 finite, 0 hard errors** (2023: 20/31 finite, 11 hard errors).
- Bold entries beat the published optimum. Nine examples are at/near it (within 15%).
- (*) Run-to-run scatter is large: standalone runs of the same code reached 1.78 on
  example 2, **0.92 on example 3** (better than the reference), and 5.24/1.46 on 23/27.
  The randomized restarts make runs non-repeating; more `RandomStart`/`MaxIter` budget
  buys consistency. A per-example quality gate against the reference column would make
  this measurable in CI.
- (**) Examples 19/20 defeat the D-K-alternation class itself: every random restart
  converges to the same gain floor with valid vertex samples, and the reference's own
  outer relaxation (their Table 4) fails on exactly these two (10.19 and 20.0/18.5) —
  only their inner method (joint scenario+multiplier optimization) solves them. That is
  the research direction if these two matter.

New `test_units.m` (6 fast tests, < ~4 min) covers the options, the loader, the ported
branch-and-bound files, `UseInitK=false`, frequency-grid invariants, and an end-to-end
smoke run.

## Four-generation overview (all 31 examples)

Columns: Aguiar/Apkarian/Noll certified inner-relaxation optimum; the January 2019
(ACC-submission era) report; the February 2023 report; the final run of this branch
(test_report_2026-08-10_23-09-42). Bold = best wcgmin generation for that example.

| ex | Apkarian | 2019 | 2023 | current |
|----|----------|--------|--------|---------|
| 1  | 1.003 | 1.022 | 1.022 | 1.029 |
| 2  | 1.000 | 1.888 | 7.799 | 18.870 (1) |
| 3  | 0.978 | 0.713 | fail  | 8.877 (1) |
| 4  | 1.000 | 2.436 | 2.436 | 2.436 |
| 5  | 0.991 | 1.339 | 1.332 | **1.254** |
| 6  | 1.000 | 1.093 | 1.092 | **1.090** |
| 7  | 1.026 | 1.356 | 1.357 | **1.351** |
| 8  | 1.000 | 0.998 | 0.998 | 0.998 |
| 9  | 0.998 | 3.774 | 6.360 | 5.102 |
| 10 | 1.000 | 0.781 | 0.779 | 0.779 |
| 11 | 1.000 | 45.546 | 45.546 | 45.546 (2) |
| 12 | 0.998 | 0.504 | 4.321 | **0.504** |
| 13 | 0.993 | 0.995 | 0.994 | 0.995 |
| 14 | 1.000 | 1.003 | 1.003 | 1.003 |
| 15 | 1.000 | Inf   | fail  | 137.9 (2) |
| 16 | 1.230 | 4.781 | fail  | **1.642** |
| 17 | n/a   | 11.496 | 11.029 | 14.324 (2) |
| 18 | 0.992 | 5.765 | 5.778 | 5.780 (2) |
| 19 | 1.000 | Inf   | fail  | Inf (3) |
| 20 | 1.210 | 20.336 | fail | **13.529** (3) |
| 21 | 1.005 | 2.126 | 2.126 | 2.126 |
| 22 | 0.976 | 0.097 | fail  | **0.086** |
| 23 | 1.079 | 85.246 | 57.457 | **3.560** |
| 24 | 0.997 | 7.268 | 11.037 | 12.030 (2) |
| 25 | 0.999 | 29.697 | fail | 31.408 (2) |
| 26 | 1.000 | 4.171 | 4.172 | 4.171 (2) |
| 27 | 0.997 | 1.505 | 1.567 | **1.375** |
| 28 | 1.001 | 1.017 | fail  | **1.005** |
| 29 | 1.020 | 1.260 | fail  | **1.250** |
| 30 | 1.085 | 1.354 | fail  | **1.351** |
| 31 | n/a   | 1.579 | fail  | 1.579 |

(1) Heuristic scatter: standalone runs of the identical current code reached 1.783
(ex 2) and 0.923 (ex 3, better than the reference); the suite drew worse random
trajectories. More RandomStart/MaxIter budget buys consistency.
(2) Never good in any wcgmin generation (11 is 45.5 in every run): pre-existing
method-level targets, distinct from the fixes on this branch.
(3) D-K-class limitation, see above.

Two observations for the record: the code had regressed between 2019 and 2023
(examples 2, 9, 12, 23, 24 degraded and eight examples stopped running entirely);
and the 2019/2023 numbers were produced with the silently degraded analysis chain
(unless wcunc happened to be on the path), so the current column is the only one
whose certification is verified end to end.
