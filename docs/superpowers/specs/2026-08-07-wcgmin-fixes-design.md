# wcgmin bug fixes + cross-toolbox alignment — design

Date: 2026-08-07
Target MATLAB: R2022b (verified on macOS). Same treatment as the wcunc (r2022b-compat)
and usysfit (r2022b-gss) branches: fix confirmed bugs, keep the architecture, deliver on
branch `r2022b-fixes` for the author's review. Explicit user request: update
cross-project dependencies to the fixed versions.

## Cross-project dependency (verified byte-for-byte)

`wcgain with branch and bound/wclowc.m` and `.../onepiter.m` are identical to the
PRE-fix wcunc copies (`wcgainlbgrid/`); `wcslft.m` and `oneloopi.m` match the versions
left unchanged there. Action: port the wcunc fixes —
- `wclowc.m`: unreachable duplicated `elseif nargin==4` → `nargin==5`;
- `onepiter.m`: bare `catch` narrowed (rethrow `MATLAB:UndefinedFunction`, warn
  otherwise; warning id `wcgmin:onepiterFailed` in this repo).
The deeper duplication (wcgmin's `wcgainlb`/`wcgainWithBNB` vs wcunc's `wcgainlbgrid`)
is architectural and out of scope; noted in the review notes.

## Verified findings (probe on R2022b + 2023 test report analysis)

1. **`provide_example` loads from a hard-coded `'wcgmin_/examples/'` path** that does not
   exist in the repo — the loader and therefore `run_wcgmin_tests` fail on any fresh
   clone (verified). Likely also the cause of the 5 `parfor:UndefinedFunctionOnWorker`
   example failures in the 2023 report.
2. **`wcgminOptions` lost three properties** in commit be29fdc: `DScalingOrder = []`,
   `MaxDScalingOrder = 5`, `DScalingBackoff = 1e-2` (defaults recovered from d9af072).
   `fit_D_mu` (and through it `stabmax`) reference them and have been broken since
   (verified: "Unrecognized ... field 'DScalingOrder'"). Also: error without identifier,
   "Unknown oprion" typo, odd argument count silently ignored.
3. **`UseInitK=false` crashes** — `analyse` leaves `g_anal_ub`/`g_anal_lb`/`wcunc`
   unassigned when the initial analysis is skipped (verified). Fix: bounds default to
   `[0, inf]`, `wcunc = unc_nom`, in both `wcgmin.m` and `wcgmin_common_D.m`.
4. **`wcgmin_dyn.m` `synthesise` catch references undefined `iter_cnt`** — any synthesis
   failure dies with a secondary "Unrecognized variable" error instead of the intended
   fallback (this is the area of the author's "untested experimental" HEAD commit). Fix:
   pass `iter_cnt` in; keep the intended semantics (rethrow when `iter_cnt > 2`).
5. **Dead recovery branch in `wcgmin_dyn.m` `analyse`**: `if ~exist('g_syn')` tests a
   variable that never exists in that scope, so the `stabmax` recovery is unreachable.
   Fix: condition on `iter_cnt <= 1` (the intent: identity scales on the first attempt).
   The recovery branch's `Kt` update is also lost (`Kt` is not an output of `analyse`);
   left as-is, noted for the author.
6. **`pick_freq_grid` produces NaN/Inf/empty frequency vectors** in edge cases
   (`mean(log10(freq))` of an empty set, non-finite peak frequencies, peak index
   overflow) — the direct cause of the 6 `Control:ltiobject:frdProperties1` example
   deaths in the 2023 report. Fix: filter non-finite values, fall back to
   `logspace(-2, 2, n_points)` when the set is empty, index peaks safely.
7. **Analysis failures are swallowed silently-ish**: the catch prints only the message;
   the 2023 report's recurring "Operands to && ..." failure originates inside MathWorks
   routines fed Inf/NaN closed-loop data — unlocatable from the report. Fix: include the
   failing function and line (`er_anal.stack(1)`) in the printout.
8. Smaller: `eval_term_cond` uses `ans` as output variable name (both files);
   `stabmax.m` prints an unconditional `\n` ignoring `Display='off'` and carries a dead
   `print_sol_check` referencing an undefined `opt` (removed); "soulution" typo in
   `wcgmin_dyn_anal.m`; `run_wcgmin_tests` splits paths on `'/'` and puts `:` in report
   filenames (illegal on Windows).

Cleared: `mussv_wrapper`'s version switch is correct for R2022b; the skewed-mu LMI files
use LMI Lab (`mincx`) — no external dependency; no `getName`/`even`-style API breaks.
`wcgmin` example 1 runs end-to-end on R2022b (32 s with `RandomStart=1`, g = 1.39).

## Tests (`test_units.m`, same runner pattern, < ~4 min)

1. Options: `wcgmin:unknownOption` / `wcgmin:oddOptionArgs` identifiers; restored
   `DScalingOrder`/`MaxDScalingOrder`/`DScalingBackoff` defaults ([], 5, 1e-2).
2. `provide_example('collected', 1)` loads from the repo regardless of cwd.
3. Ported files are byte-identical to the wcunc fixed versions modulo the warning-id
   line (checked via file reads), and `onepiter` degenerate call returns sane outputs.
4. `UseInitK=false` with `MaxIter=0` terminates without crash (analysis skipped).
5. `pick_freq_grid` returns a finite, non-empty, sorted vector on example 1's closed
   loop; honours `FrequencyVector` passthrough.
6. Smoke: `wcgmin` on example 1, tight budget (`MaxIter=2`, `MaxIterDyn=2`,
   `RandomStart=1`), returns finite g below 2.

## Validation

Full `run_wcgmin_tests` (31 examples) once on R2022b in the background; compare pass/
error pattern against `test_reports/test_report_02-Feb-2023_*.txt` — expectation: the 6
`frdProperties1` and (running the suite serially or with the path fix) the 5 parfor
example deaths are resolved or fail for genuine algorithmic reasons with clear messages;
no previously-converging example regresses badly. gains are heuristic (systune random
restarts) so only gross regressions are flagged.

## Delivery

Branch `r2022b-fixes` pushed with review notes (`docs/review-notes-r2022b-fixes.md`).
No merge request; the author reviews first.
