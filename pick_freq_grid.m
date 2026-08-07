function freq = pick_freq_grid(cl_ss, blk_str, opt, nb)
    if nargin < 3 || isempty(opt)
        freq = [];
    else
        freq = opt.FrequencyVector;
    end
    if ~isempty(freq)
        return;
		end
		if nargin >= 3 && ~isempty(opt.NFrequencyPoints)
			n_points = opt.NFrequencyPoints;
		elseif nargin < 4
        n_points = 60;
    else        
        n_points = ceil(1.5 * size(blk_str(1:end - 1, :), 1) * ceil(nb * (nb + 1) / 2));
%         n_points = 3 * size(blk_str(1:end - 1, :), 1) * ceil(nb * (nb + 1) / 2);				
% 				n_points = 100;
        if n_points == 1
            n_points = 2;
        end
    end        
    Delta = reconstruct_unc(blk_str(1:end - 1, :));
    try
        wcgopt = wcOptions('VaryFrequency','on');
        [gain, ~, info] = wcgain(lft(Delta, cl_ss), wcgopt);
    catch er
%         keyboard;
%         if strcmp(er.identifier, 'MATLAB:svd:matrixWithNaNInf')
            warning(er.message);
%             save(['wcgain_grid_error_', char(datetime)], 'cl_ss', 'Delta', 'wcgopt', 'er');
            robopt = robOptions('VaryFrequency', 'on');
            [gain, ~, info] = robstab(lft(Delta, cl_ss), robopt);
%         else
%             throw(er);
%         end
    end       
% %     mubounds = mussv(cl_ss, blk_str, 's');
% %     freq_mu = mubounds.Frequency;
    freq = info.Frequency;
    freq(freq == 0) = [];
    freq(~isfinite(freq)) = [];
    if isempty(freq)
        % degenerate analysis output (all frequencies zero or non-finite):
        % fall back to a generic grid instead of propagating NaN bounds
        % into frd (this killed several examples with the error
        % Control:ltiobject:frdProperties1)
        freq = logspace(-2, 2, n_points)';
        return;
    end
    n_peaks = min(1, numel(freq));
    mean_pow = mean(log10(freq));
    w_c = 10^mean_pow;
    fac = 1e4;
    w_min = max(w_c / fac, min(freq));
    w_max = min(w_c * fac, max(freq));
    freq = logspace(log10(w_min), log10(w_max), n_points - n_peaks)';
    % append the frequencies with the largest bounds, keeping only
    % finite, positive candidates
    [~, ind] = sort(info.Bounds(:, 2), 'descend');
    freq_peak = info.Frequency(ind);
    freq_peak = freq_peak(isfinite(freq_peak) & freq_peak > 0);
    freq_peak = freq_peak(1 : min(n_peaks, numel(freq_peak)));
    freq = sort([freq; freq_peak(:)]);
end

function Delta = reconstruct_unc(blk_str)
    Delta = [];
    for blk = 1:size(blk_str, 1)
        delta = ultidyn(['delta_dyn_', num2str(blk)], blk_str(blk, :));
        Delta = blkdiag(Delta, delta);
    end
end