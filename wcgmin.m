function [K_final, g_final, info] = wcgmin(sys, Kt, opt)
    % WCGMIN Structured robust controller design for worst-case gain optimisation.
    %
    % [K, wcg] = WCGMIN(sys, Kt) synthesises a controller K for the
    % open-loop uncertain plant sys which minimises the worst-case gain of
    % the closed loop. Kt is the tunable controller, sys is the uncertain
    % state-space model, the closed loop is lft(sys, Kt). K is the
    % controller obtained from the optimisation and wcg is the upper bound
    % on the closed-loop performance. These variables are related by:
    %       clu = lft(sys, K);
    %       g = wcgain(clu);
    %       wcg = g.UpperBound;
    %
    % [K, wcg] = WCGMIN(sys, Kt, opt) specifies options for the
    % optimisation. Use wcgminOptions to create opt.
    %
    % [K, wcg, info] = WCGMIN(sys, Kt, ...) returns an info structure
    % containing information about the algorithm execution. For the i-th
    % iteration, the info structure contains the following fields:
    %               K: Controller at the i-th iteration, ss object.
    %            gain: Worst-case gain upper bound for the closed-loop system.
    %         unc_set: Uncertainty set which is used to get samples at the i-th
    %                  iteration.
    %     info_sample: Info structure regarding the iterations on the
    %                  samples.
    %
    % See also wcgminOptions, wcgain, robstab, systune, hinfstruct, dksyn
    if nargin < 3
        opt = wcgminOptions;
		end
		if strcmp(opt.CommonDScale, 'on')
			[K_final, g_final, info] = wcgmin_common_D(sys, Kt, opt);
			return;
		end
    rng(opt.rngSeed);
    [unc_names, dyn_unc_names, unc_nom] = get_unc(sys);
    cnt = 0;
    g_anal_ub_prev = inf;
    g_syn = nan;
    info = [];
    info_samples = [];
    unc_set = opt.UncSet;
    while true
        if cnt > 1
            g_anal_ub_prev = g_anal_ub;
        end        
        [Kt, g_anal_ub, g_anal_lb, wcunc] = analyse(sys, Kt, unc_set, unc_names, dyn_unc_names,...
            unc_nom, cnt, opt);
        print_msg(cnt, g_syn, g_anal_lb, g_anal_ub, opt);
        info = save_wcgmin_info(getValue(Kt), info_samples, g_anal_ub, unc_set, info);
        if eval_term_cond(g_syn, g_anal_lb, g_anal_ub, g_anal_ub_prev, cnt, wcunc, opt)
            g_final = min([info.gain]);
            min_ind = max(find([info.gain] == g_final));
            K_final = info(min_ind).K;
            if min_ind ~= length(info) && ~strcmp(opt.Display, 'off')
                fprintf('final: %d. wcg. anal: %.4f\n', min_ind - 1, g_final);
                info(end + 1) = info(min_ind);
            end            
            break;
        end    

        % a duplicate worst-case sample means the scenario set has
        % stopped growing: the current controller is a strong local
        % optimum that keeps reproducing the same critical point.
        % Restart the synthesis from a random controller instead of
        % appending the same scenario again.
        if is_duplicate_sample(unc_set, wcunc)
            % randomize only the free parameters so that any block
            % parametrization (companion, full, ...) is preserved
            try
                for fld = {'a', 'b', 'c', 'd'}
                    blkpar = Kt.(fld{1});
                    blkpar.Value(blkpar.Free) = randn(nnz(blkpar.Free), 1);
                    Kt.(fld{1}) = blkpar;
                end
            catch
                % unknown block type: keep the controller as is
            end
            if ~strcmp(opt.Display, 'off')
                fprintf('duplicate worst-case sample; restarting from a random controller\n');
            end
        else
            unc_set = [unc_set; wcunc];
        end
        plant_arr = usubs(sys, unc_set);
        [Kt, g_syn, info_samples] = wcgmin_dyn(plant_arr, Kt, opt);
        cnt = cnt + 1;    
    end
end

function [Kt, g_anal_ub, g_anal_lb, wcunc] = analyse(sys, Kt, unc_set, unc_names, dyn_unc_names, unc_nom, cnt, opt)
    g_inf = 1e5;
    % defaults for when the initial analysis is skipped (cnt == 0 and
    % UseInitK == false): unknown bounds, nominal uncertainty sample
    g_anal_lb = 0;
    g_anal_ub = inf;
    wcunc = unc_nom;
    if cnt > 0 || opt.UseInitK
        K = getValue(Kt);
        cl_unc = lft(sys, K);
				if opt.UseParallel
					[wcg, wcunc] = wcgainWithBNBpar(cl_unc);
				else
					[wcg, wcunc] = wcgainWithBNB(cl_unc);        
				end
        g_anal_lb = wcg.LowerBound;
        g_anal_ub = wcg.UpperBound;
        if g_anal_ub > g_inf
            [rsm, rsunc] = robstab(cl_unc);
            if rsm.UpperBound <= 1
                wcunc = rsunc;
            end            
            g_anal_ub = inf;
        end
        for j = 1:length(unc_names)
            name = unc_names{j};
            if ~isfield(wcunc, name)
                wcunc.(name) = 0;
            end
        end
        wcunc = rmfield(wcunc, dyn_unc_names);
    end
    if isempty(unc_set)
        wcunc = unc_nom;
    end    
end

function answer = eval_term_cond(g_syn, g_anal_lb, g_anal_ub, g_anal_ub_prev, cnt, wcunc, opt)
    answer = cnt >= opt.MaxIter...
        || (cnt > 0 && isempty(fieldnames(wcunc)))...
        || (is_in_interval(g_syn, [g_anal_lb, g_anal_ub], opt.IterTerminateTol)...
            && g_anal_ub >= (1 - opt.IterTerminateTol) * g_anal_ub_prev...
            && isfinite(g_anal_ub));
end

function [unc_names, dyn_unc_names, unc_nom] = get_unc(sys)
    unc = sys.Uncertainty;
    dyn_unc_names = {};
    unc_names = fieldnames(unc);
    unc_nom = struct;
    for j = 1:length(unc_names)
        name = unc_names{j};
        if isa(unc.(name), 'ultidyn')
            dyn_unc_names{end + 1} = name;
        else
            unc_nom.(name) = unc.(name).NominalValue;
        end
    end
end

function print_msg(cnt, g_syn, g_anal_lb, g_anal_ub, opt)
    if ~strcmp(opt.Display, 'off')
        if cnt == 0
            msg = 'inital ';
        else
             msg = sprintf('%d. wcg. syn.: %4.4f\t ', cnt, g_syn);
             if strcmp(opt.Display, 'iter') || strcmp(opt.Display, 'fitting')
                 msg = ['\n', msg];
             end
        end    
        msg = [msg, sprintf('wcg. anal.: [%4.4f, %4.4f]\n', g_anal_lb, g_anal_ub)];
        if strcmp(opt.Display, 'iter') || strcmp(opt.Display, 'fitting')
            msg = [msg, repmat('~', 1, ceil(1.01 * length(msg))), '\n'];
        end
        fprintf(msg);
    end
end

function answer = is_in_interval(val, int, tol)
    if nargin < 3
        tol = 1e-4;
    end
    if int(1) > int(2)
        int = flip(int);
    end
    int(1) = (1 - tol) * int(1);
    int(2) = (1 + tol) * int(2);
    if val >= int(1) && val <= int(2)
        answer = true;
    else
        answer = false;
    end
end

function info = save_wcgmin_info(K, info_sample, gain, unc_set, info)
    new_info.K = K;
    new_info.info_sample = info_sample;
    new_info.gain = gain;   
    new_info.unc_set = unc_set;
    if nargin == 4
        info = new_info;
    else
        info = [info, new_info];
    end
end

function isdup = is_duplicate_sample(unc_set, wcunc)
    isdup = false;
    names = fieldnames(wcunc);
    for kk = 1 : numel(unc_set)
        if ~isequal(sort(fieldnames(unc_set(kk))), sort(names))
            continue;
        end
        same = true;
        for jj = 1 : numel(names)
            if abs(unc_set(kk).(names{jj}) - wcunc.(names{jj})) > 1e-8
                same = false;
                break;
            end
        end
        if same
            isdup = true;
            return;
        end
    end
end
