function sel = tune_p2()
%TUNE_P2 Select P2 parameters on TUNING seeds 101-110 only (evaluation seeds 1-20 untouched).
%   Grid: band (reserve-shifted band width), honrate (threshold rate limit), tpref (pre-fill horizon).
%   Rule (fixed before running): among configurations whose mean time-below-floor and unmet
%   volume do not exceed B1 in every tuning scenario and whose h_max <= 1.80 m, pick the one
%   with the lowest mean starts ratio P2/B1; ties broken by lower storage-corrected energy.
addpath(fullfile(fileparts(mfilename('fullpath')), '..', 'src', 'common'));
p = project_paths(); C = pump_config();
bands = [0.85 1.00 1.10]; rates = [0.0002 0.0005 1.0]; tprefs = [2700 5400];
scens = {'S1', 'S2', 'S5b', 'S7', 'S10', 'C3'};
seeds = 101:110;
G = combvec(bands, rates, tprefs)';
out = cell(numel(scens), 1);
parfor s = 1:numel(scens)
    addpath(fullfile(p.src, 'common')); project_paths(); %#ok<PFBNS>
    rows = struct('scen', {}, 'method', {}, 'Ts', {}, 'seed', {}, 'band', {}, 'honrate', {}, 'tpref', {}, 'cfg', {});
    for sd = seeds
        rows(end+1) = struct('scen', scens{s}, 'method', 'B1', 'Ts', 5, 'seed', sd, 'band', [], 'honrate', [], 'tpref', [], 'cfg', 0);
        for g = 1:size(G, 1)
            rows(end+1) = struct('scen', scens{s}, 'method', 'P2', 'Ts', 5, 'seed', sd, ...
                'band', G(g, 1), 'honrate', G(g, 2), 'tpref', G(g, 3), 'cfg', g);
        end
    end
    r = run_node_batch(rmfield(rows, 'cfg'), C, struct());
    T = r.metrics; T.cfg = [rows.cfg]';
    out{s} = T;
end
T = vertcat(out{:});
writetable(T, fullfile(p.stats, 'tuning_runs.csv'));
% aggregate per configuration and scenario
S = groupsummary(T, {'cfg', 'scen'}, 'mean', {'starts_day', 'below_pct', 'unmet_L', 'h_max', 'Ecorr_kWh'});
ref = S(S.cfg == 0, :);
ok = true(size(G, 1), 1); ratio = zeros(size(G, 1), 1); E = zeros(size(G, 1), 1);
for g = 1:size(G, 1)
    q = S(S.cfg == g, :);
    [~, ia, ib] = intersect(q.scen, ref.scen);
    q = q(ia, :); rr = ref(ib, :);
    ok(g) = all(q.mean_below_pct <= rr.mean_below_pct + 1e-9) && all(q.mean_unmet_L <= rr.mean_unmet_L + 1e-6) ...
        && all(q.mean_h_max <= 1.80);
    ratio(g) = mean(q.mean_starts_day ./ rr.mean_starts_day);
    E(g) = mean(q.mean_Ecorr_kWh ./ rr.mean_Ecorr_kWh);
end
R = table((1:size(G, 1))', G(:, 1), G(:, 2), G(:, 3), ok, ratio, E, ...
    'VariableNames', {'cfg', 'band_m', 'honrate_m_per_s', 'tprefill_s', 'feasible', 'starts_ratio_vs_B1', 'Ecorr_ratio_vs_B1'});
cand = R(R.feasible, :);
if isempty(cand), warning('no feasible configuration; selecting lowest starts ratio'); cand = R; end
cand = sortrows(cand, {'starts_ratio_vs_B1', 'Ecorr_ratio_vs_B1'});
sel = cand(1, :);
R.selected = R.cfg == sel.cfg;
writetable(R, fullfile(p.tables, 'T03_p2_tuning_grid.csv'));
disp(R); disp(sel);
end
