function run_statistics()
%RUN_STATISTICS Build all result tables (CSV) from the raw campaign files.
addpath(fullfile(fileparts(mfilename('fullpath')), '..', 'src', 'common'));
p = project_paths(); C = pump_config(); H = stat_helpers();
rd = @(f) readtable(fullfile(p.raw, f), 'TextType', 'string');
if isfile(fullfile(p.raw, 'node_eval_runs_part1.csv')) && isfile(fullfile(p.raw, 'node_eval_runs_part2.csv'))
    EV = [rd('node_eval_runs_part1.csv'); rd('node_eval_runs_part2.csv')];
    writetable(EV, fullfile(p.raw, 'node_eval_runs.csv'));
else
    EV = rd('node_eval_runs.csv');
end
meths = ["B0", "B1", "P2", "B2"];
scen = unique(EV.scen, 'stable'); rates = [1 5 10];
Mn = {'starts_day','switch_per_h','on_h','Ecorr_kWh','kWh_per_m3','cost_php','below_pct','deficit_mh','unmet_L', ...
      'overflow_L','h_min','h_max','IAE_mh','ISE_m2h','RMSE_m','leak_delay_s','leak_fa_24h','unsafe_src_s','unsafe_lop_s', ...
      'lat_src_s','lat_lop_s','starts_unsafe','dry_trips','ops_mean','ops_per_s','ram_B','mode_chg_h','mass_err_pct'};

%% T10 node performance summary (mean, 95 % bootstrap CI) ------------------------------------
T10 = table();
for s = scen', for m = meths, for r = rates
    q = EV(EV.scen == s & EV.method == m & EV.Ts == r, :);
    row = table(s, m, r, height(q), 'VariableNames', {'scen','method','Ts','n'});
    for k = 1:numel(Mn)
        [mu, lo, hi, sd] = H.ci(q.(Mn{k}));
        row.([Mn{k} '_mean']) = mu; row.([Mn{k} '_lo']) = lo; row.([Mn{k} '_hi']) = hi; row.([Mn{k} '_sd']) = sd;
    end
    T10 = [T10; row]; %#ok<AGROW>
end, end, end
writetable(T10, fullfile(p.tables, 'T10_node_performance.csv'));

%% T11 paired comparisons ---------------------------------------------------------------------
cmp = {"P2", "B1"; "P2", "B0"; "B1", "B0"; "B2", "B1"; "P2", "B2"};
prim = {'starts_day','Ecorr_kWh','below_pct','unmet_L','overflow_L','IAE_mh'};
Mc = [prim, {'on_h','kWh_per_m3','h_min','deficit_mh','leak_delay_s','leak_fa_24h','unsafe_src_s','unsafe_lop_s','switch_per_h'}];
T11 = table();
for c = 1:size(cmp, 1), for r = rates, for s = scen', for k = 1:numel(Mc)
    a = EV(EV.scen == s & EV.method == cmp{c, 1} & EV.Ts == r, :); b = EV(EV.scen == s & EV.method == cmp{c, 2} & EV.Ts == r, :);
    [~, ia, ib] = intersect(a.seed, b.seed); a = a(ia, :); b = b(ib, :);
    R = H.paired(a.(Mc{k}), b.(Mc{k}));
    T11 = [T11; table(cmp{c, 1} + " vs " + cmp{c, 2}, r, s, string(Mc{k}), any(strcmp(Mc{k}, prim)), R.n, R.mean_a, R.mean_b, ...
        R.diff, R.diff_lo, R.diff_hi, R.pct, R.pct_lo, R.pct_hi, R.p, R.r_rb, ...
        'VariableNames', {'comparison','Ts','scen','metric','primary','n','mean_a','mean_b','diff','diff_lo','diff_hi', ...
        'pct','pct_lo','pct_hi','p','r_rb'})]; %#ok<AGROW>
end, end, end, end
T11.p_holm = nan(height(T11), 1);
G = findgroups(T11.comparison, T11.Ts, T11.primary);
for g = 1:max(G), ii = G == g; T11.p_holm(ii) = H.holm(T11.p(ii)); end
T11.signif = T11.p_holm < 0.05;
writetable(T11, fullfile(p.tables, 'T11_node_paired_tests.csv'));

%% T12 protection and diagnostics --------------------------------------------------------------
ps = ["S4","C1","C2","S5","S5b","C4","S8","S9","S10","S6","C5"];
T12 = table();
for s = ps, for m = meths, for r = rates
    q = EV(EV.scen == s & EV.method == m & EV.Ts == r, :);
    if isempty(q), continue; end
    T12 = [T12; table(s, m, r, height(q), mean(q.leak_detected), median(q.leak_delay_s, 'omitnan'), ...
        prctile(q.leak_delay_s, 25), prctile(q.leak_delay_s, 75), max(q.leak_delay_s), mean(q.leak_fa_24h), ...
        mean(q.unsafe_src_s), max(q.unsafe_src_s), mean(q.unsafe_lop_s), max(q.unsafe_lop_s), ...
        median(q.lat_src_s, 'omitnan'), max(q.lat_src_s), median(q.lat_lop_s, 'omitnan'), max(q.lat_lop_s), ...
        mean(q.starts_unsafe), mean(q.dry_trips), mean(q.src_trips), mean(q.overflow_L), mean(q.sf_s), mean(q.unmet_L), mean(q.below_pct), ...
        'VariableNames', {'scen','method','Ts','n','leak_detect_rate','leak_delay_med_s','leak_delay_q1_s','leak_delay_q3_s', ...
        'leak_delay_max_s','leak_fa_24h','unsafe_src_mean_s','unsafe_src_max_s','unsafe_lop_mean_s','unsafe_lop_max_s', ...
        'trip_src_med_s','trip_src_max_s','trip_lop_med_s','trip_lop_max_s','starts_unsafe','dry_trips','src_trips', ...
        'overflow_L','sensor_fault_s','unmet_L','below_pct'})]; %#ok<AGROW>
end, end, end
writetable(T12, fullfile(p.tables, 'T12_protection_diagnostics.csv'));

%% T13 sampling-rate sensitivity (per method, pooled over scenarios and per scenario) -------------
T13 = table();
rm = {'starts_day','Ecorr_kWh','below_pct','unmet_L','IAE_mh','leak_delay_s','leak_fa_24h','unsafe_src_s','unsafe_lop_s','ops_per_s','ram_B'};
for m = meths, for r = rates
    q = EV(EV.method == m & EV.Ts == r, :);
    row = table(m, r, 'VariableNames', {'method','Ts'});
    for k = 1:numel(rm), [mu, lo, hi] = H.ci(q.(rm{k})); row.([rm{k} '_mean']) = mu; row.([rm{k} '_lo']) = lo; row.([rm{k} '_hi']) = hi; end
    hl = q(ismember(q.scen, ["S1","S3","S6","S7","C5"]), :);
    row.fa_healthy_24h_mean = mean(hl.leak_fa_24h); row.fa_healthy_24h_max = max(hl.leak_fa_24h);
    T13 = [T13; row]; %#ok<AGROW>
end, end
writetable(T13, fullfile(p.tables, 'T13_rate_sensitivity.csv'));
% Ts effect within method: paired Ts=10 vs Ts=1, Ts=5 vs Ts=1 (pooled over scenarios, matched seed+scen)
T13b = table();
for m = meths, for rr = [5 10], for k = 1:numel(rm)
    a = EV(EV.method == m & EV.Ts == rr, :); b = EV(EV.method == m & EV.Ts == 1, :);
    [~, ia, ib] = intersect(a.scen + "_" + a.seed, b.scen + "_" + b.seed); a = a(ia, :); b = b(ib, :);
    R = H.paired(a.(rm{k}), b.(rm{k}));
    T13b = [T13b; table(m, rr, string(rm{k}), R.n, R.mean_a, R.mean_b, R.pct, R.pct_lo, R.pct_hi, R.p, ...
        'VariableNames', {'method','Ts','metric','n','mean_Ts','mean_Ts1','pct_vs_Ts1','pct_lo','pct_hi','p'})]; %#ok<AGROW>
end, end, end
T13b.p_holm = H.holm(T13b.p);
writetable(T13b, fullfile(p.tables, 'T13b_rate_paired.csv'));

%% T14 computational load -------------------------------------------------------------------------
X = readtable(fullfile(p.stats, 'exec_time_proxy.csv'), 'TextType', 'string');
AB = rd('node_ablation_runs.csv');
T14 = table();
for m = meths, for r = rates
    q = EV(EV.method == m & EV.Ts == r, :); x = X(X.method == m & X.Ts == r, :);
    [~, det] = proc_memory(find(meths == m) - 1, r, 1, C.ctrl);
    T14 = [T14; table(m, r, mean(q.ops_mean), max(q.ops_peak), mean(q.ops_per_s), q.ram_B(1), det.buffer_words, ...
        mean(q.mode_chg_h), mean(q.switch_per_h), 3600 / r, x.median_us, x.p99_us, ...
        'VariableNames', {'method','Ts','ops_per_tick_mean','ops_per_tick_peak','ops_per_s','ram_B','buffer_words', ...
        'mode_changes_per_h','switching_per_h','ticks_per_h','exec_median_us','exec_p99_us'})]; %#ok<AGROW>
end, end
q1 = AB(AB.variant == "P2", :); q2 = AB(AB.variant == "P2-O(N)", :);
T14 = [T14; table("P2 O(N) residual", 5, mean(q2.ops_mean), max(q2.ops_peak), mean(q2.ops_per_s), q2.ram_B(1), NaN, ...
    mean(q2.mode_chg_h), mean(q2.switch_per_h), 720, NaN, NaN, 'VariableNames', T14.Properties.VariableNames)];
writetable(T14, fullfile(p.tables, 'T14_computational_load.csv'));
eqON = all(abs(q1.starts - q2.starts) == 0) && all(abs(q1.leak_delay_s - q2.leak_delay_s) < 1e-9 | (isnan(q1.leak_delay_s) & isnan(q2.leak_delay_s))) && all(q1.leak_fa == q2.leak_fa);

%% T15 ablation --------------------------------------------------------------------------------------
T15 = table(); am = {'starts_day','Ecorr_kWh','below_pct','unmet_L','h_min','IAE_mh','leak_fa_24h'};
for s = unique(AB.scen, 'stable')', for v = unique(AB.variant, 'stable')'
    a = AB(AB.scen == s & AB.variant == v, :); b = AB(AB.scen == s & AB.variant == "P2", :);
    [~, ia, ib] = intersect(a.seed, b.seed); a = a(ia, :); b = b(ib, :);
    row = table(s, v, 'VariableNames', {'scen','variant'});
    for k = 1:numel(am)
        R = H.paired(a.(am{k}), b.(am{k}));
        row.([am{k} '_mean']) = R.mean_a; row.([am{k} '_pct_vs_P2']) = R.pct; row.([am{k} '_p']) = R.p;
    end
    T15 = [T15; row]; %#ok<AGROW>
end, end
writetable(T15, fullfile(p.tables, 'T15_ablation.csv'));

%% T16 Pareto sweep of fixed bands vs P2 ---------------------------------------------------------------
PF = rd('node_pareto_runs.csv');
pscen = unique(PF.scen, 'stable');
G = groupsummary(PF, {'hon_fix', 'hoff_fix', 'scen'}, 'mean', {'starts_day', 'below_pct', 'unmet_L', 'Ecorr_kWh', 'h_min'});
P2s = groupsummary(EV(EV.method == "P2" & EV.Ts == 5 & ismember(EV.scen, pscen), :), 'scen', 'mean', {'starts_day', 'below_pct', 'unmet_L', 'Ecorr_kWh', 'h_min'});
ref = G(abs(G.hon_fix - 0.80) < 1e-9 & abs(G.hoff_fix - 1.50) < 1e-9, :);
bands = unique(G(:, {'hon_fix', 'hoff_fix'}), 'rows');
T16 = table();
for b = 1:height(bands)
    q = G(abs(G.hon_fix - bands.hon_fix(b)) < 1e-9 & abs(G.hoff_fix - bands.hoff_fix(b)) < 1e-9, :);
    [~, ia, ib] = intersect(q.scen, ref.scen); q = q(ia, :); rf = ref(ib, :);
    T16 = [T16; table("fixed", bands.hon_fix(b), bands.hoff_fix(b), mean(q.mean_starts_day ./ rf.mean_starts_day), ...
        max(q.mean_below_pct), max(q.mean_unmet_L), mean(q.mean_Ecorr_kWh ./ rf.mean_Ecorr_kWh), min(q.mean_h_min), ...
        'VariableNames', {'design','h_on','h_off','starts_ratio','below_pct_worst','unmet_L_worst','Ecorr_ratio','h_min_worst'})]; %#ok<AGROW>
end
[~, ia, ib] = intersect(P2s.scen, ref.scen); q = P2s(ia, :); rf = ref(ib, :);
T16 = [T16; table("P2 adaptive", NaN, NaN, mean(q.mean_starts_day ./ rf.mean_starts_day), max(q.mean_below_pct), ...
    max(q.mean_unmet_L), mean(q.mean_Ecorr_kWh ./ rf.mean_Ecorr_kWh), min(q.mean_h_min), 'VariableNames', T16.Properties.VariableNames)];
% Pareto frontier over (starts_ratio, below_pct_worst, unmet_L_worst)
Z = [T16.starts_ratio, T16.below_pct_worst, T16.unmet_L_worst];
nd = true(height(T16), 1);
for i = 1:height(T16)
    dom = all(Z <= Z(i, :) + 1e-9, 2) & any(Z < Z(i, :) - 1e-9, 2);
    nd(i) = ~any(dom);
end
T16.pareto_optimal = nd;
iP = height(T16);
T16.dominates_P2 = all(Z <= Z(iP, :) + 1e-9, 2) & any(Z < Z(iP, :) - 1e-9, 2);
writetable(T16, fullfile(p.tables, 'T16_pareto_fixed_vs_P2.csv'));
writetable(G, fullfile(p.stats, 'pareto_by_scenario.csv'));

%% T17 robustness -------------------------------------------------------------------------------------
RB = rd('node_robustness_runs.csv');
T17 = groupsummary(RB, {'scen', 'variant', 'method'}, {'mean', 'std'}, {'starts_day', 'Ecorr_kWh', 'below_pct', 'unmet_L', 'overflow_L', 'h_min', 'leak_fa_24h', 'mass_err_pct'});
writetable(T17, fullfile(p.tables, 'T17_robustness.csv'));

%% T18 leak-detector ROC --------------------------------------------------------------------------------
LR = rd('node_leak_roc_runs.csv');
T18 = table();
for r = rates, for th = unique(LR.leak_on)'
    q = LR(LR.Ts == r & abs(LR.leak_on - th) < 1e-9 & LR.scen == "S4", :);
    h0 = q(q.leak_rate == 0, :); n6 = LR(LR.Ts == r & abs(LR.leak_on - th) < 1e-9 & LR.scen == "S6", :);
    fa = mean([h0.leak_fa_24h; n6.leak_fa_24h]);
    sizes = unique(q.leak_rate(q.leak_rate > 0))';
    mdl = NaN;
    for z = sizes
        qq = q(q.leak_rate == z, :);
        tpr = mean(qq.leak_detected == 1 & qq.leak_delay_s <= 600);
        T18 = [T18; table(r, th, z, tpr, median(qq.leak_delay_s, 'omitnan'), fa, mean(h0.leak_fa_24h), mean(n6.leak_fa_24h), NaN, ...
            'VariableNames', {'Ts','threshold_Lmin','leak_Lmin','TPR_600s','delay_med_s','FA_24h_pooled','FA_24h_S4healthy','FA_24h_S6noise','min_detectable_Lmin'})]; %#ok<AGROW>
        if isnan(mdl) && tpr >= 0.95, mdl = z; end
    end
    T18.min_detectable_Lmin(T18.Ts == r & abs(T18.threshold_Lmin - th) < 1e-9) = mdl;
end, end
writetable(T18, fullfile(p.tables, 'T18_leak_roc.csv'));

%% T19 model accuracy and verification ---------------------------------------------------------------------
UT = readtable(fullfile(p.tables, 'T00_unit_tests.csv'), 'TextType', 'string');
EQ = readtable(fullfile(p.tables, 'T05_simulink_harness_equivalence.csv'), 'TextType', 'string');
DN = readtable(fullfile(p.stats, 'dt_convergence_node.csv'), 'TextType', 'string');
item = strings(0, 1); val = strings(0, 1); okc = false(0, 1);
add = @(I, V, O, i, v, o) deal([I; string(i)], [V; string(v)], [O; logical(o)]);   % pass current lists (anonymous fns capture values)
[item, val, okc] = add(item, val, okc, 'Pump curve fit (D5) RMSE / R^2', sprintf('%.3f m / %.4f', C.pump.rmse_m, C.pump.r2), C.pump.r2 > 0.99);
[item, val, okc] = add(item, val, okc, 'Analytic drain test', UT.detail(UT.name == "t_plant_analytic_drain"), UT.pass(UT.name == "t_plant_analytic_drain"));
[item, val, okc] = add(item, val, okc, 'Discrete plant vs ode45 (30-min fill)', UT.detail(UT.name == "t_plant_ode_reference"), UT.pass(UT.name == "t_plant_ode_reference"));
[item, val, okc] = add(item, val, okc, 'Mass-balance closure, all node evaluation runs (max %)', sprintf('%.2e %%', max(EV.mass_err_pct)), max(EV.mass_err_pct) < 0.01);
[item, val, okc] = add(item, val, okc, 'Simulink vs harness: identical cases', sprintf('%d / %d (max |dh| %.1e m)', sum(EQ.pass), height(EQ), max(EQ.max_abs_dh_m)), all(EQ.pass));
ddt = max(abs(DN.Ecorr_kWh - DN.Ecorr_kWh_dt005) ./ DN.Ecorr_kWh) * 100;
[item, val, okc] = add(item, val, okc, 'dt 0.1 s vs 0.05 s: max energy difference, starts difference', sprintf('%.3f %%, %d starts', ddt, max(abs(DN.starts - DN.starts_dt005))), ddt < 0.5);
if isfile(fullfile(p.stats, 'dt_convergence_fleet.csv'))
    DF = readtable(fullfile(p.stats, 'dt_convergence_fleet.csv'), 'TextType', 'string');
    GD = groupsummary(DF, {'dt', 'method'}, 'mean', {'peak_Lmin', 'kWh_per_m3', 'coinc_frac', 'starts_node_day'});
    writetable(GD, fullfile(p.stats, 'dt_convergence_fleet_means.csv'));
    a = GD(abs(GD.dt - C.sim.dt_fleet) < 1e-9, :); b = GD(abs(GD.dt - 0.05) < 1e-9, :);
    [~, ia, ib] = intersect(a.method, b.method); a = a(ia, :); b = b(ib, :);
    rel = @(f) 100 * max(abs(a.(f) - b.(f)) ./ abs(b.(f)));
    % step-size error relative to the statistical uncertainty of the campaign means
    % (95 % CI half-width, 1.96*sd/sqrt(n), of each method over the 20 FS2 campaign seeds)
    FLc = [rd('fleet_runs_core1.csv'); rd('fleet_runs_core2.csv')]; FLc = FLc(FLc.fs == "FS2", :);
    hw = @(m, f) 1.96 * std(FLc.(f)(FLc.method == m)) / sqrt(sum(FLc.method == m));
    rci = @(f) max(arrayfun(@(i) abs(a.(['mean_' f])(i) - b.(['mean_' f])(i)) / hw(a.method(i), f), 1:height(a)));
    rr = [rci('peak_Lmin'), rci('kWh_per_m3'), rci('coinc_frac'), rci('starts_node_day')];
    [item, val, okc] = add(item, val, okc, sprintf(['Fleet dt %.2g s vs 0.05 s (5 methods x 5 seeds): max |mean difference| / 95 %% CI half-width ' ...
        'of the 20-seed campaign mean; peak draw / energy intensity / coincident starts / starts'], C.sim.dt_fleet), ...
        sprintf('%.2f / %.2f / %.2f / %.2f (relative: %.2f %% / %.2f %% / %.2f %% / %.1f %%)', rr, rel('mean_peak_Lmin'), ...
        rel('mean_kWh_per_m3'), rel('mean_coinc_frac'), rel('mean_starts_node_day')), all(rr(1:3) < 1));
    [~, oa] = sort(a.mean_starts_node_day); [~, ob] = sort(b.mean_starts_node_day);
    [item, val, okc] = add(item, val, okc, sprintf('Fleet dt %.2g s vs 0.05 s: method ranking by starts/node/day unchanged (max mean difference)', C.sim.dt_fleet), ...
        sprintf('%s (%.1f %%)', string(isequal(oa, ob)), rel('mean_starts_node_day')), isequal(oa, ob));
end
[item, val, okc] = add(item, val, okc, 'O(1) running-sum residual = O(N) window residual (ablation, 200 runs)', string(eqON), eqON);
[item, val, okc] = add(item, val, okc, 'Unit tests passed', sprintf('%d / %d', sum(UT.pass), height(UT)), all(UT.pass));
T19 = table(item, val, okc, 'VariableNames', {'check', 'value', 'pass'});
writetable(T19, fullfile(p.tables, 'T19_model_accuracy_verification.csv'));

%% T20 energy-model sensitivity -------------------------------------------------------------------------------
T20 = table();
for s = scen', for c = 1:2
    pairs = {"P2", "B1"; "B2", "B1"};
    a = EV(EV.scen == s & EV.method == pairs{c, 1} & EV.Ts == 5, :); b = EV(EV.scen == s & EV.method == pairs{c, 2} & EV.Ts == 5, :);
    [~, ia, ib] = intersect(a.seed, b.seed); a = a(ia, :); b = b(ib, :);
    pc = @(f) 100 * (mean(a.(f)) - mean(b.(f))) / mean(b.(f));
    T20 = [T20; table(s, pairs{c, 1} + " vs " + pairs{c, 2}, pc('E_run_kWh'), pc('Ecorr_s0_kWh'), pc('Ecorr_s1_kWh'), pc('Ecorr_s3_kWh'), ...
        100 * (mean(a.Ecorr_cons_kWh) - mean(b.Ecorr_kWh)) / mean(b.Ecorr_kWh), ...
        'VariableNames', {'scen','comparison','pct_E_uncorrected','pct_Ecorr_Estart0','pct_Ecorr_Estart1','pct_Ecorr_Estart3','pct_Ecorr_VFD_conservative'})]; %#ok<AGROW>
end, end
writetable(T20, fullfile(p.tables, 'T20_energy_sensitivity.csv'));

%% Fleet tables ---------------------------------------------------------------------------------------------
FL = [rd('fleet_runs_core1.csv'); rd('fleet_runs_core2.csv')];
CN = rd('fleet_runs_conn.csv'); AD = rd('fleet_runs_adoptN.csv');
writetable([FL; CN; AD], fullfile(p.raw, 'fleet_runs_all.csv'));
fm = {'peak_Lmin','PAR','coinc_frac','kuramoto','pumps_on_p95','Pmin_worst_m','P_p5_m','Plow_pct','Plow_worst_pct','jain_P', ...
      'served_frac_worst','jain','unmet_L_total','below_pct_mean','below_pct_worst','starts_node_day','kWh_per_m3', ...
      'defer_s_node_day','defer_max_s','src_trips_node_day','srcTrip_worst_day','dry_trips_node_day','viol_protect','viol_defer'};
fmeth = ["F0","F1","F1nB","F2","F3T1","F3T2","F3T3","F4"];
T30 = table();
for f = unique(FL.fs)', for m = fmeth
    q = FL(FL.fs == f & FL.method == m, :);
    row = table(f, m, height(q), 'VariableNames', {'fs','method','n'});
    for k = 1:numel(fm), [mu, lo, hi] = H.ci(q.(fm{k})); row.([fm{k} '_mean']) = mu; row.([fm{k} '_lo']) = lo; row.([fm{k} '_hi']) = hi; end
    T30 = [T30; row]; %#ok<AGROW>
end, end
writetable(T30, fullfile(p.tables, 'T30_fleet_performance.csv'));
fc = {"F1","F0"; "F3T3","F1"; "F3T3","F2"; "F3T2","F1"; "F3T1","F1"; "F2","F1"; "F1nB","F1"; "F4","F1"; "F3T3","F0"; "F3T3","F4"};
fp = {'peak_Lmin','coinc_frac','kuramoto','Plow_pct','Plow_worst_pct','jain_P','src_trips_node_day','starts_node_day','kWh_per_m3','unmet_L_total','below_pct_worst'};
T31 = table();
for c = 1:size(fc, 1), for f = unique(FL.fs)', for k = 1:numel(fp)
    a = FL(FL.fs == f & FL.method == fc{c, 1}, :); b = FL(FL.fs == f & FL.method == fc{c, 2}, :);
    [~, ia, ib] = intersect(a.seed, b.seed); a = a(ia, :); b = b(ib, :);
    R = H.paired(a.(fp{k}), b.(fp{k}));
    T31 = [T31; table(fc{c, 1} + " vs " + fc{c, 2}, f, string(fp{k}), R.n, R.mean_a, R.mean_b, R.diff, R.pct, R.pct_lo, R.pct_hi, R.p, R.r_rb, ...
        'VariableNames', {'comparison','fs','metric','n','mean_a','mean_b','diff','pct','pct_lo','pct_hi','p','r_rb'})]; %#ok<AGROW>
end, end, end
T31.p_holm = nan(height(T31), 1);
G = findgroups(T31.comparison, T31.fs);
for g = 1:max(G), ii = G == g; T31.p_holm(ii) = H.holm(T31.p(ii)); end
T31.signif = T31.p_holm < 0.05;
writetable(T31, fullfile(p.tables, 'T31_fleet_paired_tests.csv'));

base = FL(FL.fs == "FS2" & ismember(FL.method, ["F1","F3T1","F3T2","F3T3","F4"]), :);
CC = [base; CN];
cm = {'peak_Lmin','coinc_frac','Plow_pct','Plow_worst_pct','src_trips_node_day','starts_node_day','unmet_L_total','below_pct_worst', ...
      'defer_max_s','viol_protect','viol_defer','tier0_pct','tier1_pct','tier2_pct','tier3_pct','tier_sw_node_day','fallback_med_s', ...
      'pkts_node_day','air_s_node_day','duty_pct_max','pdr_ul','pdr_dl','mesh_util_pct','radio_J_node_day','radio_vs_pump_pct','supp_node_day'};
T32 = groupsummary(CC, {'cs', 'method', 'report', 'dclass', 'ploss'}, 'mean', cm);
writetable(T32, fullfile(p.tables, 'T32_fleet_connectivity_network.csv'));

ADf = [AD(AD.adopt < 1, :); FL(FL.fs == "FS2" & ismember(FL.method, ["F3T1","F3T3"]), :)];
am2 = {'peak_Lmin','Plow_pct','below_coord','below_greedy','unmet_coord','unmet_greedy','Plow_coord','Plow_greedy','srcTrip_coord','srcTrip_greedy','n_coord'};
T33 = groupsummary(ADf(ADf.N == 25, :), {'method', 'adopt'}, 'mean', am2);
f1 = FL(FL.fs == "FS2" & FL.method == "F1", :);
T33 = [T33; table("F1 (a=0)", 0, height(f1), mean(f1.peak_Lmin), mean(f1.Plow_pct), NaN, mean(f1.below_greedy), NaN, mean(f1.unmet_greedy), ...
    NaN, mean(f1.Plow_greedy), NaN, mean(f1.srcTrip_greedy), 0, 'VariableNames', T33.Properties.VariableNames)];
writetable(T33, fullfile(p.tables, 'T33_fleet_partial_adoption.csv'));

sc = [AD(AD.adopt == 1, :); FL(FL.fs == "FS2" & ismember(FL.method, ["F1","F2","F3T1","F3T3","F4"]), :)];
T34 = groupsummary(sc, {'N', 'Ts', 'method'}, 'mean', {'peak_Lmin','coinc_frac','Plow_pct','Plow_worst_pct','src_trips_node_day', ...
    'starts_node_day','unmet_L_total','below_pct_worst','pkts_node_day','ops_coord_tick','ops_proc_tick'});
writetable(T34, fullfile(p.tables, 'T34_fleet_scale_and_rate.csv'));

T36 = groupsummary(FL(FL.fs == "FS2", :), 'method', 'mean', {'ops_coord_tick','ops_proc_tick','ram_B','pkts_node_day','air_s_node_day','radio_J_node_day','radio_vs_pump_pct'});
writetable(T36, fullfile(p.tables, 'T36_tier_cost.csv'));

%% T40 hypothesis scorecard --------------------------------------------------------------------------------
S = strings(0, 1); D = strings(0, 1); V = strings(0, 1); E = strings(0, 1);
g11 = @(cmpn, sc_, met, r) T11(T11.comparison == cmpn & T11.scen == sc_ & T11.metric == met & T11.Ts == r, :);
% H1
x = [g11("P2 vs B1", "S1", "starts_day", 5); g11("P2 vs B1", "S3", "starts_day", 5); g11("P2 vs B1", "S6", "starts_day", 5); g11("P2 vs B1", "S7", "starts_day", 5)];
v = verdict(x.pct < 0 & x.signif, x.pct > 0 & x.signif);
S(end+1) = "H1"; D(end+1) = "P2 has fewer starts/day than B1 in S1, S3, S6, S7 (Ts = 5 s)"; V(end+1) = v;
E(end+1) = strjoin(compose("%s %+.1f%% [%+.1f, %+.1f], p_Holm=%.2g", x.scen, x.pct, x.pct_lo, x.pct_hi, x.p_holm), "; ");
% H2
x = T11(T11.comparison == "P2 vs B1" & T11.metric == "Ecorr_kWh" & T11.Ts == 5, :);
up = x.pct > 0 & x.signif; dn = x.pct < 0 & x.signif;
if ~any(up), v = "supported"; elseif any(dn), v = "mixed"; else, v = "not supported"; end
S(end+1) = "H2"; D(end+1) = "P2 storage-corrected energy <= B1 (all scenarios, Ts = 5 s; expected null)"; V(end+1) = v;
E(end+1) = sprintf('%d/%d scenarios significantly higher (max %+.2f%%), %d significantly lower; mean change %+.2f%%', sum(up), height(x), max(x.pct), sum(dn), mean(x.pct));
% H3
x = [g11("P2 vs B1", "S2", "below_pct", 5); g11("P2 vs B1", "C1", "below_pct", 5); g11("P2 vs B1", "C3", "below_pct", 5); g11("P2 vs B1", "C3", "unmet_L", 5)];
v = verdict(x.diff <= 0, x.diff > 0 & x.signif);
S(end+1) = "H3"; D(end+1) = "P2 time below floor (and unmet volume in C3) <= B1 in S2, C1, C3"; V(end+1) = v;
E(end+1) = strjoin(compose("%s %s: %.3g vs %.3g (p_Holm=%.2g)", x.scen, x.metric, x.mean_a, x.mean_b, x.p_holm), "; ");
% H4
x = T13(ismember(T13.method, ["B1","P2"]), :);
v = "supported"; if any(x.fa_healthy_24h_mean > 1), v = "not supported"; end
S(end+1) = "H4"; D(end+1) = "Leak false alarms <= 1 per 24 h at every Ts (healthy scenarios S1, S3, S6, S7, C5)"; V(end+1) = v;
E(end+1) = strjoin(compose("%s Ts=%g: mean %.2f, max %.2f /24h", x.method, x.Ts, x.fa_healthy_24h_mean, x.fa_healthy_24h_max), "; ");
% fleet
g31 = @(cmpn, f, met) T31(T31.comparison == cmpn & T31.fs == f & T31.metric == met, :);
x = [g31("F1 vs F0", "FS1", "coinc_frac"); g31("F1 vs F0", "FS2", "coinc_frac"); g31("F1 vs F0", "FS1", "peak_Lmin"); g31("F1 vs F0", "FS2", "peak_Lmin")];
v = verdict(x.pct > 0 & x.signif, x.pct < 0 & x.signif);
S(end+1) = "H-F1"; D(end+1) = "Homogeneous P2 (F1) synchronises more than B1 (F0): coincident starts and peak draw, FS1/FS2"; V(end+1) = v;
E(end+1) = strjoin(compose("%s %s %+.1f%% (p_Holm=%.2g)", x.fs, x.metric, x.pct, x.p_holm), "; ");
x = [g31("F3T3 vs F1", "FS1", "peak_Lmin"); g31("F3T3 vs F1", "FS2", "peak_Lmin"); g31("F3T3 vs F1", "FS1", "Plow_worst_pct"); g31("F3T3 vs F1", "FS2", "Plow_worst_pct"); ...
     g31("F3T3 vs F2", "FS1", "peak_Lmin"); g31("F3T3 vs F2", "FS2", "peak_Lmin"); g31("F3T3 vs F2", "FS1", "Plow_worst_pct"); g31("F3T3 vs F2", "FS2", "Plow_worst_pct")];
v = verdict(x.pct < 0 & x.signif, x.pct > 0 & x.signif);
S(end+1) = "H-F2"; D(end+1) = "Hub-coordinated fleet (F3T3) lowers peak draw and worst-node low-pressure time vs F1 and F2"; V(end+1) = v;
E(end+1) = strjoin(compose("%s %s %s %+.1f%% (p_Holm=%.2g)", x.comparison, x.fs, x.metric, x.pct, x.p_holm), "; ");
x = [g31("F3T3 vs F1", "FS1", "jain_P"); g31("F3T3 vs F1", "FS2", "jain_P")]; y = [g31("F3T3 vs F1", "FS1", "starts_node_day"); g31("F3T3 vs F1", "FS2", "starts_node_day")];
v = verdict((x.pct > 0 & x.signif) & y.pct <= 10, x.pct < 0 & x.signif);
S(end+1) = "H-F3"; D(end+1) = "F3T3 improves pressure fairness (Jain) vs F1 with <= 10 % more starts"; V(end+1) = v;
E(end+1) = strjoin(compose("%s Jain %.5f vs %.5f (%+.3f%%, p_Holm=%.2g), starts %+.1f%%", x.fs, x.mean_a, x.mean_b, x.pct, x.p_holm, y.pct), "; ");
q = T30(T30.fs == "FS2", :); gm = @(m, f) q.(f)(q.method == m);
ordP = gm("F3T3", "Plow_pct_mean") <= gm("F3T2", "Plow_pct_mean") && gm("F3T2", "Plow_pct_mean") <= gm("F3T1", "Plow_pct_mean") && gm("F3T1", "Plow_pct_mean") <= gm("F1", "Plow_pct_mean");
viol = sum(FL.viol_protect) + sum(FL.viol_defer) + sum(CN.viol_protect) + sum(CN.viol_defer) + sum(AD.viol_protect) + sum(AD.viol_defer);
v = "supported"; if ~ordP, v = "partially supported"; end; if viol > 0, v = "not supported"; end
S(end+1) = "H-F4"; D(end+1) = "Graceful degradation: low-pressure time F3T3 <= F3T2 <= F3T1 <= F1 (FS2), zero safety-invariant violations"; V(end+1) = v;
E(end+1) = sprintf('Plow%% F3T3 %.2f, F3T2 %.2f, F3T1 %.2f, F1 %.2f; invariant violations over all fleet runs: %d', ...
    gm("F3T3", "Plow_pct_mean"), gm("F3T2", "Plow_pct_mean"), gm("F3T1", "Plow_pct_mean"), gm("F1", "Plow_pct_mean"), viol);
ev = CN(CN.cs == "CS1" & CN.report == "periodic" & CN.method == "F3T3", :); e0 = FL(FL.fs == "FS2" & FL.method == "F3T3", :); f1 = FL(FL.fs == "FS2" & FL.method == "F1", :);
red = 100 * (1 - mean(e0.pkts_node_day) / mean(ev.pkts_node_day));
pk_ev = mean(f1.peak_Lmin) - mean(e0.peak_Lmin); pk_pe = mean(f1.peak_Lmin) - mean(ev.peak_Lmin);
loss = 100 * (pk_pe - pk_ev) / max(abs(pk_pe), 1e-9);
v = "not supported"; if red >= 80 && loss <= 10, v = "supported"; end
S(end+1) = "H-F5"; D(end+1) = "Event-triggered reporting cuts packets >= 80 % vs periodic with <= 10 % loss of peak reduction (F3T3, FS2)"; V(end+1) = v;
E(end+1) = sprintf('packets/node/day event %.0f vs periodic %.0f (%.1f%% fewer); peak reduction vs F1 %.1f vs %.1f L/min (loss %.1f%%)', mean(e0.pkts_node_day), mean(ev.pkts_node_day), red, pk_ev, pk_pe, loss);
q = T33(T33.method == "F3T3" & abs(T33.adopt - 0.5) < 1e-9, :);
v = "supported"; if q.mean_below_coord > q.mean_below_greedy + 0.05 || q.mean_unmet_coord > q.mean_unmet_greedy + 1, v = "not supported"; end
S(end+1) = "H-F6"; D(end+1) = "At 50 % adoption, coordinating nodes are not worse off than greedy nodes (F3T3, FS2)"; V(end+1) = v;
E(end+1) = sprintf('below floor %.3f%% vs %.3f%%; unmet %.2f vs %.2f L; low-pressure %.2f%% vs %.2f%%', q.mean_below_coord, q.mean_below_greedy, q.mean_unmet_coord, q.mean_unmet_greedy, q.mean_Plow_coord, q.mean_Plow_greedy);
q = T30(T30.fs == "FS2", :);
gap = (gm("F1", "peak_Lmin_mean") - gm("F3T3", "peak_Lmin_mean")) / max(gm("F1", "peak_Lmin_mean") - gm("F4", "peak_Lmin_mean"), 1e-9);
v = "not supported"; if gap >= 0.5, v = "supported"; end
S(end+1) = "H-F7"; D(end+1) = "F3T3 closes >= 50 % of the F1 -> F4 (oracle) gap in peak draw (FS2)"; V(end+1) = v;
E(end+1) = sprintf('peak F1 %.1f, F3T3 %.1f, F4 %.1f L/min: gap closed %.0f%%', gm("F1", "peak_Lmin_mean"), gm("F3T3", "peak_Lmin_mean"), gm("F4", "peak_Lmin_mean"), 100 * gap);
T40 = table(S', D', V', E', 'VariableNames', {'hypothesis', 'statement', 'verdict', 'evidence'});
writetable(T40, fullfile(p.tables, 'T40_hypothesis_scorecard.csv'));
disp(T40(:, 1:3));
end

function v = verdict(good, bad)
if all(good), v = "supported"; elseif any(bad), v = "adverse"; elseif any(good), v = "partially supported"; else, v = "not supported"; end
end
