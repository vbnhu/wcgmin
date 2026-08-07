# wcgmin
This is the MATLAB code of a method for structured robust control design for systems with a mixture of parametric and dynamic uncertainty. The algorithm minimizes the worst-case gain of the uncertain system by alternating between an analysis step and a synthesis step. Samples of the parametric uncertainty are computed during the analysis steps thus yielding an array of uncertain systems containing only dynamic uncertainty. The controller is then synthesized on this array of uncertain models. This synthesis step itself involves an alternation between constructing a D-scale for each of the uncertain systems and tuning a single controller for the entire collection of scaled plants. The controller tuning is performed using structured control design techniques.

For a detailed description see Chapter 3 of the PhD thesis thesis_Balint_Patartics.pdf.

## Requirements
- MATLAB — this branch is developed and tested on **R2022b**
- Control System Toolbox and Robust Control Toolbox (systune, hinfstruct, mussv,
  LMI Lab; the branch-and-bound folder also relies on the RCT-internal functions
  `blk2idx`, `rctutil.mkBlkData` and `ulftdata`)
- Parallel Computing Toolbox (only with `UseParallel = true` and for the test runner)

The `wcgain with branch and bound` folder shares its power-iteration core with the
[wcunc](https://git.sztaki.hu/vanek/wcunc) toolbox; the helper functions are vendored
here so the repository is self-contained.

## Tests
- `test_units.m` — fast unit tests (< ~4 min, no parallel pool)
- `run_wcgmin_tests.m` — full 31-example synthesis suite (many hours, uses a parpool);
  reports land in `test_reports/`
