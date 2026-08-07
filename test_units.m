function test_units(name)
	% TEST_UNITS Fast unit tests for wcgmin (< ~4 min, no parallel pool).
	%
	% Usage:
	%   test_units          run all tests
	%   test_units('test_options')   run one test
	tests = {@test_options, @test_provide_example, @test_bnb_port, ...
		@test_useinitk, @test_pick_freq_grid, @test_smoke_example1};
	if nargin > 0
		tests = tests(cellfun(@(t)(strcmp(func2str(t), name)), tests));
		if isempty(tests)
			error('test_units:unknownTest', 'No test named %s.', name);
		end
	end
	root = fileparts(which(mfilename));
	addpath(root, fullfile(root, 'skewed-mu'), ...
		fullfile(root, 'wcgain with branch and bound'));
	n_pass = 0;
	for kk = 1 : numel(tests)
		tname = func2str(tests{kk});
		try
			tests{kk}();
			fprintf('PASS %s\n', tname);
			n_pass = n_pass + 1;
		catch er
			fprintf('FAIL %s: %s\n', tname, er.message);
		end
	end
	fprintf('%d/%d unit tests passed.\n', n_pass, numel(tests));
	if n_pass < numel(tests)
		error('test_units:failed', 'Unit tests failed.');
	end
end

function [sys, nxK] = load_example1()
	% build example 1 directly from the data file (independent of the
	% provide_example loader, which has its own test)
	root = fileparts(which(mfilename));
	d = load(fullfile(root, 'examples', 'example1.mat'));
	Delta = [];
	Nr = 0;
	Nd = 0;
	for i = 1 : size(d.blk, 1)
		blki = d.blk(i, :);
		if blki(1) < 0
			Nr = Nr + 1;
			Delta = blkdiag(Delta, ureal(['delta_real_' int2str(Nr)], 0) * eye(abs(blki(1))));
		else
			Nd = Nd + 1;
			Delta = blkdiag(Delta, ultidyn(['delta_dyn_' int2str(Nd)], blki));
		end
	end
	sys = lft(Delta, d.P);
	nxK = 2;
end

function test_options()
	% Error identifiers, odd-argument rejection, and the DScaling*
	% properties (dropped by accident in be29fdc, breaking fit_D_mu and
	% stabmax) restored with their historical defaults.
	er = [];
	try
		wcgminOptions('NoSuchOption', 5);
	catch er
	end
	assert(~isempty(er) && strcmp(er.identifier, 'wcgmin:unknownOption'), ...
		'expected wcgmin:unknownOption, got %s', local_errid(er));
	er = [];
	try
		wcgminOptions('Display');
	catch er
	end
	assert(~isempty(er) && strcmp(er.identifier, 'wcgmin:oddOptionArgs'), ...
		'expected wcgmin:oddOptionArgs, got %s', local_errid(er));
	opt = wcgminOptions;
	assert(isempty(opt.DScalingOrder), 'DScalingOrder default must be []');
	assert(opt.MaxDScalingOrder == 5, 'MaxDScalingOrder default must be 5');
	assert(opt.DScalingBackoff == 1e-2, 'DScalingBackoff default must be 1e-2');
end

function test_provide_example()
	% The loader must find the examples folder relative to its own
	% location (it used to reference a nonexistent 'wcgmin_/' path).
	[sys, ny, nu, nxK] = provide_example('collected', 1);
	assert(isa(sys, 'uss'), 'expected uss, got %s', class(sys));
	assert(ny >= 1 && nu >= 1 && nxK >= 1, 'implausible dimensions');
end

function test_bnb_port()
	% The branch-and-bound copies must carry the wcunc fixes: reachable
	% aMXGAIN default in wclowc, narrowed catch in onepiter.
	root = fileparts(which(mfilename));
	wcl = fileread(fullfile(root, 'wcgain with branch and bound', 'wclowc.m'));
	assert(contains(wcl, 'elseif nargin==5'), ...
		'wclowc still has the unreachable duplicated nargin==4 branch');
	onp = fileread(fullfile(root, 'wcgain with branch and bound', 'onepiter.m'));
	assert(contains(onp, 'MATLAB:UndefinedFunction') && ...
		contains(onp, 'wcgmin:onepiterFailed'), ...
		'onepiter still swallows programming errors in a bare catch');
	% the documented degenerate case must return sane outputs
	RNG = RandStream('mt19937ar');
	ws = warning('off', 'wcgmin:onepiterFailed');
	cleaner = onCleanup(@()(warning(ws)));
	[lvec, rvec, gamma, alpha] = onepiter([-0.2, 0; -1, 0], [1, 1], 1, 1, RNG);
	assert(iscell(lvec) && iscell(rvec) && isfinite(alpha) && isfinite(gamma), ...
		'onepiter degenerate case returned implausible outputs');
end

function test_useinitk()
	% Skipping the initial analysis must not crash (g_anal_* used to be
	% unassigned in analyse when cnt==0 and UseInitK=false).
	sys = load_example1();
	Kt = tunableSS('K', 2, 1, 1, 'companion');
	opt = wcgminOptions('Display', 'off', 'UseInitK', false, 'MaxIter', 0);
	[K, g, info] = wcgmin(sys, Kt, opt);
	assert(isa(K, 'ss') || isa(K, 'tf') || isa(K, 'genss') || isnumeric(K), ...
		'no controller returned');
	assert(isstruct(info) || isempty(info) || isobject(info), 'no info returned');
end

function test_pick_freq_grid()
	% The frequency grid must always be finite, non-empty and sorted
	% (NaN/Inf grids caused the frdProperties1 example deaths in the 2023
	% report), and an explicit FrequencyVector must pass through.
	sys = load_example1();
	Kt = tunableSS('K', 2, 1, 1, 'companion');
	[M, blk_str] = components(sys, Kt);
	cl_ss = lft(M, getValue(Kt));
	opt = wcgminOptions('Display', 'off');
	freq = pick_freq_grid(cl_ss, blk_str, opt);
	assert(~isempty(freq) && all(isfinite(freq)) && all(freq > 0), ...
		'frequency grid contains nonpositive/nonfinite values or is empty');
	assert(issorted(freq), 'frequency grid is not sorted');
	opt = wcgminOptions('Display', 'off', 'FrequencyVector', [1; 10; 100]);
	freq = pick_freq_grid(cl_ss, blk_str, opt);
	assert(isequal(freq, [1; 10; 100]), 'FrequencyVector not passed through');
end

function test_smoke_example1()
	% End-to-end smoke on example 1 with a tight budget.
	[sys, nxK] = load_example1();
	Kt = tunableSS('K', nxK, 1, 1, 'companion');
	opt = wcgminOptions('Display', 'off', 'UseParallel', false, ...
		'MaxIter', 2, 'MaxIterDyn', 2);
	opt.systuneOptions.RandomStart = 1;
	opt.hinfstructOptions.RandomStart = 1;
	rng(0);
	[~, g] = wcgmin(sys, Kt, opt);
	assert(isfinite(g) && g < 2, 'implausible worst-case gain %.4f', g);
end

function id = local_errid(er)
	if isempty(er)
		id = '(no error)';
	else
		id = sprintf('%s: %s', er.identifier, er.message);
	end
end
