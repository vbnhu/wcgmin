# wcgmin Bug Fixes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans (inline; repo
> read in full, every fix MATLAB-verified directly). Checkbox tracking.

**Goal:** Fix all verified wcgmin bugs, port the wcunc fixes into the duplicated
branch-and-bound files, guarded by a fast unit suite; validate against the 2023 report.

**Tech Stack:** MATLAB R2022b; RCT (systune/hinfstruct/mussv/LMI Lab). No external deps.

### Task 1: Test scaffold with red baseline
- [ ] `test_units.m` with the 6 tests from spec §Tests; run; record red/green; commit.

### Task 2: Port wcunc fixes into the branch-and-bound copies
- [ ] `wclowc.m` second `elseif nargin==4` → `nargin==5`; `onepiter.m` catch narrowed
      (id `wcgmin:onepiterFailed`), byte-aligned with wcunc's fixed versions otherwise.
      Test 3 green. Commit.

### Task 3: wcgminOptions restoration + hygiene
- [ ] Restore `DScalingOrder=[]`, `MaxDScalingOrder=5`, `DScalingBackoff=1e-2` (+ help);
      `wcgmin:unknownOption`/`wcgmin:oddOptionArgs`; typo. Test 1 green. Commit.

### Task 4: provide_example + run_wcgmin_tests portability
- [ ] Loader path via `fileparts(mfilename('fullpath'))`; test-runner `fileparts` and
      `:`-free timestamps. Test 2 green. Commit.

### Task 5: analyse/synthesise control-flow fixes
- [ ] `wcgmin.m` + `wcgmin_common_D.m`: `g_anal_lb=0`, `g_anal_ub=inf`, `wcunc=unc_nom`
      when the initial analysis is skipped; `eval_term_cond` output renamed.
- [ ] `wcgmin_dyn.m`: `iter_cnt` passed to `synthesise`; `exist('g_syn')` → 
      `iter_cnt <= 1`; catch printout includes `er_anal.stack(1)` location.
- [ ] `stabmax.m`: gate the stray `fprintf('\n')`; drop dead `print_sol_check`;
      `wcgmin_dyn_anal.m` typo. Tests 4, 6 green. Commit.

### Task 6: pick_freq_grid robustness
- [ ] Filter non-finite; empty-set fallback `logspace(-2, 2, n_points)`; safe peak
      indexing. Test 5 green; full suite green. Commit.

### Task 7: README + validation + delivery
- [ ] README requirements/tests; full `run_wcgmin_tests` in background; compare with the
      2023 report; review notes; push `r2022b-fixes`. No MR.
