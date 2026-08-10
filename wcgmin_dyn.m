function [K_final, g_final, info_wcg] = wcgmin_dyn(sys, Kt, opt)
    if nargin < 3
        opt = wcgminOptions;
    end
    % NOTE: no rng(opt.rngSeed) here. wcgmin/wcgmin_common_D seed once at
    % the start; re-seeding on every call reset the random stream to the
    % same state in every outer round, so systune's random restarts
    % explored identical points and the iteration cycled deterministically
    % in the same local optimum (observed on benchmark example 19).
    if isa(sys, 'ss')
        [Kt, g_final] = hinfstruct(sys, Kt, opt.hinfstructOptions);
        K_final = Kt;
        info_wcg = struct;
        return;
    end
    g_sqrt = tunableGain('g_sqrt', sqrt(1));
    g_prev = nan;
    stall_cnt = 0;
    iter_cnt = 1;
    info_wcg = [];
    while true
        [Dr_frd, Dc_frd, Dr_ss, Dc_ss, g_fit, g_grid, sens] = analyse(sys, Kt, iter_cnt, opt);
        info_wcg = save_info(Kt, Dr_frd, Dc_frd, Dr_ss, Dc_ss, g_grid, sens, info_wcg);
        if strcmp(opt.Display, 'iter') || strcmp(opt.Display, 'fitting')
            fprintf('%d. ', iter_cnt);
            fprintf('wcg. anal.: %.4f (%.4f)\t', g_fit, g_grid);
        end
        % terminate only after two consecutive iterations without
        % improvement relative to the previous iteration: a single bad
        % synthesis step must not end the iteration, and a descending
        % trajectory (systune warm-starting its way out of a poor local
        % optimum over several rounds) must be allowed to continue even
        % while it is still above the best gain seen so far. The final
        % controller is the minimum over all iterations either way.
        if isfinite(g_grid) && g_grid >= (1 - opt.IterTerminateTol) * g_prev
            stall_cnt = stall_cnt + 1;
        elseif isinf(g_grid) && isequal(g_prev, inf)
            % two failed analyses in a row also count as stagnation
            stall_cnt = stall_cnt + 1;
        elseif isfinite(g_grid)
            stall_cnt = 0;
        end
        g_prev = g_grid;
        if stall_cnt >= 2 || iter_cnt > opt.MaxIterDyn
            g_final = min([info_wcg.gain]);
            min_ind = max(find([info_wcg.gain] == g_final));
            K_final = info_wcg(min_ind).K;
            if strcmp(opt.Display, 'iter') || strcmp(opt.Display, 'fitting')
                fprintf('\n');
            end
            if min_ind ~= length(info_wcg) &&...
                (strcmp(opt.Display, 'iter') || strcmp(opt.Display, 'fitting'))
                fprintf('final: %d. wcg. anal: %.4f\n', min_ind, g_final);
            end
            break;
        end 
        Kt_prev = Kt;
        [Kt, g_syn] = synthesise(sys, Kt, Dr_ss, Dc_ss, g_sqrt, g_fit, iter_cnt, opt);
        if g_syn > g_grid
            % the synthesis step made the gain worse than the analysed
            % value of the current controller. High-order fitted D-scales
            % can pose a badly conditioned problem to systune; retry once
            % with identity scales (the plain worst-case gain problem)
            % and keep the better of the two attempts. The worse-than-
            % analysed result is still accepted (never reverted): systune
            % warm-starts from it and often descends over the following
            % rounds, and the final min-selection protects the outcome.
            if strcmp(opt.Display, 'iter') || strcmp(opt.Display, 'fitting')
                fprintf('wcg. syn.: %.4f (worse than analysis, retrying with identity scales)\n', g_syn);
            end
            Dr_eye = ss(eye(size(Dr_ss, 1)));
            Dc_eye = ss(eye(size(Dc_ss, 1)));
            [Kt_retry, g_retry] = synthesise(sys, Kt_prev, Dr_eye, Dc_eye, ...
                g_sqrt, g_grid, iter_cnt, opt);
            if g_retry < g_syn
                Kt = Kt_retry;
                g_syn = g_retry;
            end
            if strcmp(opt.Display, 'iter') || strcmp(opt.Display, 'fitting')
                fprintf('wcg. syn.: %.4f\n', g_syn);
            end
        elseif strcmp(opt.Display, 'iter') || strcmp(opt.Display, 'fitting')
                fprintf('wcg. syn.: %.4f\n', g_syn);
        end
        iter_cnt = iter_cnt + 1;
    end
end

function [Dr_frd, Dc_frd, Dr_ss, Dc_ss, g_fit, g_grid, sens] = analyse(sys, Kt, iter_cnt, opt)
    [M, blk_str, ~, ~, nz, nw] = components(sys, Kt);
    K = getValue(Kt);
    cl = lft(M, K);
    try
			if opt.UseParallel
				parfor k = 1:nmodels(cl)
            [Dr_frd{k}, Dc_frd{k}, g_grid(k), sens{k}, smu] =...
							wcgmin_dyn_anal(cl(:, :, k), blk_str, opt);                
            [Dr_ss(:, :, k), Dc_ss(:, :, k), g_fit(k)] =...
							compute_D_skewed_mu(cl(:, :, k), blk_str, g_grid(k), opt);
				end
			else
        for k = 1:nmodels(cl)
            [Dr_frd{k}, Dc_frd{k}, g_grid(k), sens{k}, smu] =...
							wcgmin_dyn_anal(cl(:, :, k), blk_str, opt);                
            [Dr_ss(:, :, k), Dc_ss(:, :, k), g_fit(k)] =...
							compute_D_skewed_mu(cl(:, :, k), blk_str, g_grid(k), opt);
				end
			end
    catch er_anal
        if strcmp(opt.Display, 'iter') || strcmp(opt.Display, 'fitting')
            loc = '';
            if ~isempty(er_anal.stack)
                loc = sprintf(' (in %s, line %d)', er_anal.stack(1).name, er_anal.stack(1).line);
            end
            fprintf('analysis attempt failed: %s%s\n', er_anal.message, loc);
        end
%         if iter_cnt > 2
%             rethrow(er_anal);
%         end
        % fall back to identity scales and an unknown gain so that the
        % iteration can continue with the next synthesis step. (An earlier
        % recovery idea ran stabmax here, but it left every output of this
        % function unassigned and its stabilised controller was discarded
        % because analyse does not return Kt; a working recovery needs a
        % restructuring - see the review notes.)
        Dr_ss = repmat(eye(nz), 1, 1, nmodels(M));
        Dc_ss = repmat(eye(nw), 1, 1, nmodels(M));
        Dr_frd = Dr_ss;
        Dc_frd = Dc_ss;
        g_fit = inf;
        g_grid = g_fit;
        sens = [];
    end
    g_grid = max(g_grid(:));
    g_fit = max(g_fit(:));
end

function [Kt, g_syn] = synthesise(sys, Kt, Dr_ss, Dc_ss, g_sqrt, g_fit, iter_cnt, opt)
    M = components(sys, Kt);
    if isfinite(g_fit)
       g_init = g_fit;
    else
       g_init = 1;
    end
    g_sqrt = setValue(g_sqrt, sqrt(g_init));     
    try
       [Kt, g_syn] = wcgmin_dyn_syn(M, Kt, Dr_ss, Dc_ss, g_sqrt, opt.systuneOptions);
    catch er_syn
        if strcmp(opt.Display, 'iter') || strcmp(opt.Display, 'fitting')
            fprintf(['sysnthesys attempt failed: ', er_syn.message, '\n']);
        end
        if iter_cnt > 2
            rethrow(er_syn);
        end            
        g_syn = inf;
        [K, m] = stabmax(sys, Kt, opt);
        if m < 1
            error('The stability margin is %.4f < 1, worst-case gain minimisation is impossible.', m);
        end            
    end
%     Kt = setValue(Kt, K);    
end