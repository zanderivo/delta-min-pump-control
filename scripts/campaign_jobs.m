function J = campaign_jobs()
%CAMPAIGN_JOBS Full list of campaign jobs. Each job writes results/raw/ckpt/<name>.mat (variable 'out').
%   Workers (run_worker.m) claim jobs with an atomic mkdir lock, so several MATLAB processes
%   share the queue and a crash or sleep only loses the job in progress.
C = pump_config();
meth = {'B0','B1','P2','B2'};
scen = {'S1','S2','S3','S4','S5','S5b','S6','S7','S8','S9','S10','C1','C2','C3','C4','C5'};
rates = [1 5 10];
J = struct('name', {}, 'fn', {});
add = @(J, n, f) [J, struct('name', n, 'fn', f)];

%% fleet (long jobs first)
mk = @(m, fs, cs, a, N, sd, Ts, rep, dc, pl) struct('method', m, 'fs', fs, 'cs', cs, 'adopt', a, 'N', N, ...
    'seed', sd, 'Ts', Ts, 'report', rep, 'dclass', dc, 'ploss', pl);
allm = {'F0','F1','F1nB','F2','F3T1','F3T2','F3T3','F4'};
J = add(J, 'FX_dt', @() fleet_dt_job(C, mk));             % longest single job (four plant steps)
for fs = {'FS1','FS2','FS3','FS4'}, for g = 0:3
    runs = []; for sd = g*5+1:g*5+5, for m = 1:numel(allm), runs = [runs, mk(allm{m}, fs{1}, 'CS1', 1, 25, sd, 5, 'event', 'C', 0)]; end, end %#ok<AGROW>
    J = add(J, sprintf('FC_%s_g%d', fs{1}, g), @() fleet_job(runs, C));
end, end
specs = {};
for cs = {'CS2','CS4','CS6','CS7'}, for m = {'F3T1','F3T2','F3T3'}, specs{end+1} = {m{1}, cs{1}, 'event', 'C', 0}; end, end %#ok<AGROW>
for pl = [0.1 0.3 0.5], for m = {'F3T2','F3T3'}, specs{end+1} = {m{1}, 'CS3', 'event', 'C', pl}; end, end %#ok<AGROW>
specs{end+1} = {'F3T3', 'CS1', 'event', 'A', 0};
for m = {'F3T2','F3T3'}, specs{end+1} = {m{1}, 'CS1', 'periodic', 'C', 0}; end %#ok<AGROW>
for h = 1:3, for g = 0:3
    runs = []; for q = h:3:numel(specs), for sd = g*5+1:g*5+5
        sp = specs{q}; runs = [runs, mk(sp{1}, 'FS2', sp{2}, 1, 25, sd, 5, sp{3}, sp{4}, sp{5})]; %#ok<AGROW>
    end, end
    J = add(J, sprintf('FN_h%d_g%d', h, g), @() fleet_job(runs, C));
end, end
for g = 0:1
    runs = []; for a = [0.25 0.5 0.75], for m = {'F3T1','F3T3'}, for sd = g*10+1:g*10+10
        runs = [runs, mk(m{1}, 'FS2', 'CS1', a, 25, sd, 5, 'event', 'C', 0)]; end, end, end %#ok<AGROW>
    J = add(J, sprintf('FA_g%d', g), @() fleet_job(runs, C));
end
for N = [10 50], for g = 0:3
    runs = []; for m = {'F1','F2','F3T1','F3T3','F4'}, for sd = g*5+1:g*5+5
        runs = [runs, mk(m{1}, 'FS2', 'CS1', 1, N, sd, 5, 'event', 'C', 0)]; end, end %#ok<AGROW>
    J = add(J, sprintf('FS_N%d_g%d', N, g), @() fleet_job(runs, C));
end, end
for Ts = [1 10], for g = 0:1
    runs = []; for m = {'F1','F3T1','F3T3'}, for sd = g*10+1:g*10+10
        runs = [runs, mk(m{1}, 'FS2', 'CS1', 1, 25, sd, Ts, 'event', 'C', 0)]; end, end %#ok<AGROW>
    J = add(J, sprintf('FT_Ts%d_g%d', Ts, g), @() fleet_job(runs, C));
end, end

%% node: Simulink qualification + equivalence, per (scenario, Ts)
for s = 1:numel(scen), for r = rates
    rows = struct('scen', scen{s}, 'method', meth, 'Ts', r, 'seed', 1);
    J = add(J, sprintf('Q_%s_Ts%d', scen{s}, r), @() qual_job(rows, C));
end, end
%% node: evaluation, 20 seeds, per (scenario, Ts)
for s = 1:numel(scen), for r = rates
    rows = struct('scen', {}, 'method', {}, 'Ts', {}, 'seed', {});
    for m = 1:4, for sd = 1:20, rows(end+1) = struct('scen', scen{s}, 'method', meth{m}, 'Ts', r, 'seed', sd); end, end %#ok<AGROW>
    J = add(J, sprintf('E_%s_Ts%d', scen{s}, r), @() node_job(rows, C, strings(0, 1)));
end, end
%% ablation
as = {'S1','S2','S3','S4','S5b','S6','S7','S10','C1','C3'};
V = {'B1', struct(); 'P2', struct(); 'P2-A', struct('useA', 0); 'P2-B', struct('useB', 0); ...
     'P2-C', struct('useC', 0); 'P2-gate', struct('gateL', 0); 'P2-none', struct('useA', 0, 'useB', 0, 'useC', 0, 'gateL', 0); ...
     'P2-O(N)', struct('runsum', 0)};
for s = 1:numel(as)
    rows = []; lab = strings(0, 1);
    for v = 1:size(V, 1), for sd = 1:20
        rr = struct('scen', as{s}, 'method', 'P2', 'Ts', 5, 'seed', sd, 'useA', [], 'useB', [], 'useC', [], 'gateL', [], 'runsum', []);
        if strcmp(V{v, 1}, 'B1'), rr.method = 'B1'; end
        f = fieldnames(V{v, 2}); for q = 1:numel(f), rr.(f{q}) = V{v, 2}.(f{q}); end
        rows = [rows; rr]; lab(end+1, 1) = V{v, 1}; %#ok<AGROW>
    end, end
    J = add(J, sprintf('A_%s', as{s}), @() node_job(rows, C, lab));
end
%% Pareto sweep of fixed bands
hons = 0.65:0.05:1.10; hoffs = 1.30:0.10:1.80;
[HN, HF] = meshgrid(hons, hoffs); keep = HF - HN >= 0.30 - 1e-9; HN = HN(keep); HF = HF(keep);
for s = {'S1','S2','S7','S10','C3'}, for h = 1:6
    rows = struct('scen', {}, 'method', {}, 'Ts', {}, 'seed', {}, 'hon_fix', {}, 'hoff_fix', {});
    for q = h:6:numel(HN), for sd = 1:20
        rows(end+1) = struct('scen', s{1}, 'method', 'B1', 'Ts', 5, 'seed', sd, 'hon_fix', HN(q), 'hoff_fix', HF(q)); %#ok<AGROW>
    end, end
    J = add(J, sprintf('F_%s_h%d', s{1}, h), @() node_job(rows, C, strings(0, 1)));
end, end
%% robustness
V = {'nominal', struct(); 'area 0.8', struct('area_true', 0.8); 'area 1.2', struct('area_true', 1.2); ...
     'pump 0.8', struct('pump_scale', 0.8); 'pump 1.2', struct('pump_scale', 1.2); 'noise x5', struct('noise_mult', 5)};
ml = {'B1','P2','B2'};
for s = {'S1','S2','S10'}, for vv = 1:3
    rows = []; lab = strings(0, 1);
    for v = (2*vv-1):(2*vv), for mi = 1:3, for sd = 1:20
        rr = struct('scen', s{1}, 'method', ml{mi}, 'Ts', 5, 'seed', sd, 'area_true', [], 'pump_scale', [], 'noise_mult', []);
        f = fieldnames(V{v, 2}); for q = 1:numel(f), rr.(f{q}) = V{v, 2}.(f{q}); end
        rows = [rows; rr]; lab(end+1, 1) = V{v, 1}; %#ok<AGROW>
    end, end, end
    J = add(J, sprintf('R_%s_v%d', s{1}, vv), @() node_job(rows, C, lab));
end, end
%% leak ROC
sizes = [0 0.5 1 1.5 2 3 5]; thr = [0.8 1.0 1.2 1.5 2.0 2.5];
for r = rates, for th = thr
    rows = struct('scen', {}, 'method', {}, 'Ts', {}, 'seed', {}, 'leak_on', {}, 'leak_rate', {});
    for z = sizes, for sd = 1:20, rows(end+1) = struct('scen', 'S4', 'method', 'B1', 'Ts', r, 'seed', sd, 'leak_on', th, 'leak_rate', z); end, end %#ok<AGROW>
    for sd = 1:20, rows(end+1) = struct('scen', 'S6', 'method', 'B1', 'Ts', r, 'seed', sd, 'leak_on', th, 'leak_rate', NaN); end %#ok<AGROW>
    J = add(J, sprintf('L_Ts%d_th%02d', r, round(10 * th)), @() node_job(rows, C, strings(0, 1)));
end, end
%% model accuracy + execution time
J = add(J, 'M_accuracy', @() accuracy_job(C, meth, rates));
end

%% ----------------------------------------------------------------------------------------------
function out = node_job(rows, C, lab)
res = run_node_batch(rows, C, struct());
out = res.metrics;
if ~isempty(lab), out.variant = lab; end
end

function out = fleet_job(runs, C)
r = run_fleet_batch(runs, C, struct());
out = r.metrics;
end

function out = qual_job(rows, C)
p = project_paths();
cdir = fullfile(tempdir, sprintf('pump_sl_%d', feature('getpid')));
Simulink.fileGenControl('set', 'CacheFolder', cdir, 'CodeGenFolder', cdir, 'createDir', true);
if ~bdIsLoaded('node_system'), load_system(fullfile(p.models, 'node_system.slx')); end
n = numel(rows); MS = cell(n, 1); E = table();
H = run_node_batch(rows, C, struct('ticklog', true));
for i = 1:n
    [si, B] = make_sim_input(rows(i), C);
    so = sim(si);
    Fz = sl_log_rows(so.log_fast, 16); U = sl_log_rows(so.log_tick, 14);
    MS{i} = evaluate_node_trace(Fz, U, B, C, C.sim.horizon);
    spt = round(rows(i).Ts / C.sim.dt);
    hs = Fz(1:spt:end, 1); nt = min(size(U, 1), size(H.T.cmd, 2));
    E = [E; table(string(rows(i).scen), string(rows(i).method), rows(i).Ts, ...
        sum(U(1:nt, 1)' ~= H.T.cmd(i, 1:nt)), sum(U(1:nt, 4)' ~= H.T.leak(i, 1:nt)), sum(U(1:nt, 3)' ~= H.T.mode(i, 1:nt)), ...
        max(abs(hs(1:nt)' - H.T.h(i, 1:nt))), nt, abs(MS{i}.starts - H.metrics.starts(i)), ...
        abs(MS{i}.Ecorr_kWh - H.metrics.Ecorr_kWh(i)), abs(MS{i}.below_pct - H.metrics.below_pct(i)), ...
        'VariableNames', {'scen','method','Ts','cmd_mismatch','leak_mismatch','mode_mismatch','max_abs_dh_m','ticks', ...
        'd_starts','d_Ecorr_kWh','d_below_pct'})]; %#ok<AGROW>
end
QS = vertcat(MS{:}); QS.engine = repmat("Simulink", height(QS), 1);
out = struct('QS', QS, 'E', E);
end

function out = accuracy_job(C, meth, rates)
rows = struct('scen', {'S1','S1','S7','S7','S4','S4'}, 'method', 'P2', 'Ts', 5, 'seed', {1, 2, 1, 2, 1, 2});
a = run_node_batch(rows, C, struct()); C2 = C; C2.sim.dt = 0.05; b = run_node_batch(rows, C2, struct());
Bm = b.metrics(:, {'starts','on_h','Ecorr_kWh','h_min','IAE_mh','leak_delay_s'});
Bm.Properties.VariableNames = strcat(Bm.Properties.VariableNames, '_dt005');     % rename before concatenation
DT = [a.metrics(:, {'scen','seed','starts','on_h','Ecorr_kWh','h_min','IAE_mh','leak_delay_s'}), Bm];
X = table();
for m = 0:3, for r = rates
    B = node_spec(struct('scen', 'S1', 'method', meth{m + 1}, 'Ts', r, 'seed', 1), C);
    st = proc_init(1, r, C.ctrl);
    in = struct('h', 1.0, 'qin', 30, 'qout', 8, 'src', 1.5, 'cur', 2.3, 'pfb', 1, 'reset', 0, 'valid', 1, 'clock_h', 12);
    tt = zeros(2000, 1);
    for q = 1:2000
        in.h = 1.0 + 1e-4 * mod(q, 9);
        t1 = tic; [~, st] = processor_step(in, st, B.pr, C.ctrl, 1); tt(q) = toc(t1);
    end
    X = [X; table(string(meth{m + 1}), r, 1e6 * median(tt(201:end)), 1e6 * prctile(tt(201:end), 99), ...
        'VariableNames', {'method','Ts','median_us','p99_us'})]; %#ok<AGROW>
end, end
out = struct('DT', DT, 'X', X);
end

function out = fleet_dt_job(C, mk)
% Fleet plant step-size study: 5 methods x 5 seeds (FS2, CS1, N = 25, Ts = 5 s) at several dt.
% Long format: one row per (dt, method, seed). The campaign step is C.sim.dt_fleet; 0.05 s is the reference.
runs = [];
for sd = 1:5, for m = {'F0','F1','F2','F3T1','F3T3'}, runs = [runs, mk(m{1}, 'FS2', 'CS1', 1, 25, sd, 5, 'event', 'C', 0)]; end, end %#ok<AGROW>
cols = {'method','seed','peak_Lmin','coinc_frac','kuramoto','Plow_pct','Plow_worst_pct','starts_node_day', ...
        'src_trips_node_day','kWh_per_m3','jain_P','below_pct_worst','unmet_L_total'};
out = table();
for dt = unique([0.5 0.25 C.sim.dt_fleet 0.05], 'stable')
    r = run_fleet_batch(runs, C, struct('dt', dt));
    M = r.metrics(:, cols); M.dt = repmat(dt, height(M), 1);
    out = [out; M]; %#ok<AGROW>
end
end
