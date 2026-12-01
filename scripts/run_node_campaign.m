function run_node_campaign(stages, part)
%RUN_NODE_CAMPAIGN Layer-1 (single node) experimental campaign.
%   Stage Q : Simulink qualification matrix (node_system.slx), 4 methods x 16 scenarios x 3 Ts, seed 1
%             + harness equivalence check on every case
%   Stage E : evaluation, harness, 20 paired seeds (1-20), same matrix
%   Stage A : ablations of P2 components (Ts = 5 s, 20 seeds)
%   Stage F : fixed-band Pareto sweep of B1 (alternative designs)
%   Stage R : robustness / parameter-variation grid
%   Stage L : leak-detector ROC (threshold x leak size x Ts) and noise false alarms
%   Stage M : model accuracy (dt convergence) and execution-time proxy
if nargin < 1, stages = 'QEAFRLM'; end
if nargin < 2, part = 0; end          % 0 = all scenarios; 1/2 = halves of the evaluation matrix (parallel processes)
addpath(fullfile(fileparts(mfilename('fullpath')), '..', 'src', 'common'));
p = project_paths(); C = pump_config();
meth = {'B0', 'B1', 'P2', 'B2'};
scen = {'S1','S2','S3','S4','S5','S5b','S6','S7','S8','S9','S10','C1','C2','C3','C4','C5'};
rates = [1 5 10];

%% Q: Simulink qualification -----------------------------------------------------------------
if any(stages == 'Q')
    build_node_model();
    rows = struct('scen', {}, 'method', {}, 'Ts', {}, 'seed', {});
    for s = 1:numel(scen), for m = 1:numel(meth), for r = rates
        rows(end+1) = struct('scen', scen{s}, 'method', meth{m}, 'Ts', r, 'seed', 1); %#ok<AGROW>
    end, end, end
    n = numel(rows); MS = cell(n, 1); TK = cell(n, 1);
    t0 = tic;
    parfor i = 1:n
        cdir = fullfile(tempdir, sprintf('pump_sl_%d', feature('getpid')));
        Simulink.fileGenControl('set', 'CacheFolder', cdir, 'CodeGenFolder', cdir, 'createDir', true);
        [si, B] = make_sim_input(rows(i), C);
        so = sim(si);
        Fz = sl_log_rows(so.log_fast, 16); U = sl_log_rows(so.log_tick, 14);
        MS{i} = evaluate_node_trace(Fz, U, B, C, C.sim.horizon);
        TK{i} = struct('cmd', uint8(U(:, 1)), 'leak', uint8(U(:, 4)), 'mode', uint8(U(:, 3)), ...
            'h', Fz(1:round(rows(i).Ts / C.sim.dt):end, 1));
    end
    fprintf('Simulink qualification: %d runs in %.0f s\n', n, toc(t0));
    QS = vertcat(MS{:}); QS.engine = repmat("Simulink", height(QS), 1);
    writetable(QS, fullfile(p.raw, 'node_qualification_simulink.csv'));
    % harness equivalence on every case
    E = table();
    for r = rates
        idx = find([rows.Ts] == r);
        H = run_node_batch(rows(idx), C, struct('ticklog', true));
        for a = 1:numel(idx)
            i = idx(a); tk = TK{i};
            nt = min(numel(tk.cmd), size(H.T.cmd, 2));
            e = table(string(rows(i).scen), string(rows(i).method), r, ...
                sum(double(tk.cmd(1:nt))' ~= H.T.cmd(a, 1:nt)), sum(double(tk.leak(1:nt))' ~= H.T.leak(a, 1:nt)), ...
                sum(double(tk.mode(1:nt))' ~= H.T.mode(a, 1:nt)), max(abs(tk.h(1:nt)' - H.T.h(a, 1:nt))), nt, ...
                abs(QS.starts(i) - H.metrics.starts(a)), abs(QS.Ecorr_kWh(i) - H.metrics.Ecorr_kWh(a)), ...
                abs(QS.below_pct(i) - H.metrics.below_pct(a)), ...
                'VariableNames', {'scen','method','Ts','cmd_mismatch','leak_mismatch','mode_mismatch','max_abs_dh_m','ticks', ...
                'd_starts','d_Ecorr_kWh','d_below_pct'});
            E = [E; e]; %#ok<AGROW>
        end
    end
    E.pass = E.cmd_mismatch == 0 & E.leak_mismatch == 0 & E.mode_mismatch == 0 & E.max_abs_dh_m <= 1e-6;
    writetable(E, fullfile(p.tables, 'T05_simulink_harness_equivalence.csv'));
    fprintf('Equivalence: %d/%d cases identical\n', sum(E.pass), height(E));
end

%% E: evaluation, 20 paired seeds ------------------------------------------------------------
if any(stages == 'E')
    sc = scen; if part == 1, sc = scen(1:8); elseif part == 2, sc = scen(9:end); end
    jobs = {}; for s = 1:numel(sc), for r = rates, jobs{end+1} = {sc{s}, r}; end, end %#ok<AGROW>
    out = cell(numel(jobs), 1); t0 = tic;
    parfor j = 1:numel(jobs)
        rows = struct('scen', {}, 'method', {}, 'Ts', {}, 'seed', {});
        for m = 1:numel(meth), for sd = 1:20
            rows(end+1) = struct('scen', jobs{j}{1}, 'method', meth{m}, 'Ts', jobs{j}{2}, 'seed', sd); %#ok<AGROW>
        end, end
        res = run_node_batch(rows, C, struct());
        out{j} = res.metrics;
    end
    EV = vertcat(out{:});
    if part == 0
        writetable(EV, fullfile(p.raw, 'node_eval_runs.csv'));
    else
        writetable(EV, fullfile(p.raw, sprintf('node_eval_runs_part%d.csv', part)));
    end
    fprintf('Evaluation: %d runs in %.0f s\n', height(EV), toc(t0));
end

%% A: ablations ---------------------------------------------------------------------------------
if any(stages == 'A')
    as = {'S1','S2','S3','S4','S5b','S6','S7','S10','C1','C3'};
    V = {'B1', struct(); 'P2', struct(); 'P2-A', struct('useA', 0); 'P2-B', struct('useB', 0); ...
         'P2-C', struct('useC', 0); 'P2-gate', struct('gateL', 0); 'P2-none', struct('useA', 0, 'useB', 0, 'useC', 0, 'gateL', 0); ...
         'P2-O(N)', struct('runsum', 0)};
    out = cell(numel(as), 1);
    parfor s = 1:numel(as)
        rows = []; lab = strings(0, 1);
        for v = 1:size(V, 1)
            for sd = 1:20
                rr = struct('scen', as{s}, 'method', 'P2', 'Ts', 5, 'seed', sd, 'useA', [], 'useB', [], 'useC', [], 'gateL', [], 'runsum', []);
                if strcmp(V{v, 1}, 'B1'), rr.method = 'B1'; end
                f = fieldnames(V{v, 2}); for q = 1:numel(f), rr.(f{q}) = V{v, 2}.(f{q}); end
                rows = [rows; rr]; lab(end+1, 1) = V{v, 1}; %#ok<AGROW>
            end
        end
        res = run_node_batch(rows, C, struct());
        T = res.metrics; T.variant = lab; out{s} = T;
    end
    AB = vertcat(out{:});
    writetable(AB, fullfile(p.raw, 'node_ablation_runs.csv'));
end

%% F: fixed-band Pareto sweep ---------------------------------------------------------------------
if any(stages == 'F')
    hons = 0.65:0.05:1.10; hoffs = 1.30:0.10:1.80;
    [HN, HF] = meshgrid(hons, hoffs); keep = HF - HN >= 0.30 - 1e-9; HN = HN(keep); HF = HF(keep);
    fs = {'S1','S2','S7','S10','C3'};
    jobs = {}; for s = 1:numel(fs), for h = 1:2, jobs{end+1} = {fs{s}, h}; end, end %#ok<AGROW>
    out = cell(numel(jobs), 1);
    parfor j = 1:numel(jobs)
        ii = jobs{j}{2}:2:numel(HN);
        rows = struct('scen', {}, 'method', {}, 'Ts', {}, 'seed', {}, 'hon_fix', {}, 'hoff_fix', {});
        for q = ii, for sd = 1:20
            rows(end+1) = struct('scen', jobs{j}{1}, 'method', 'B1', 'Ts', 5, 'seed', sd, 'hon_fix', HN(q), 'hoff_fix', HF(q)); %#ok<AGROW>
        end, end
        res = run_node_batch(rows, C, struct());
        out{j} = res.metrics;
    end
    PF = vertcat(out{:});
    writetable(PF, fullfile(p.raw, 'node_pareto_runs.csv'));
end

%% R: robustness / parameter variation ------------------------------------------------------------
if any(stages == 'R')
    V = {'nominal', struct(); 'area 0.8', struct('area_true', 0.8); 'area 1.2', struct('area_true', 1.2); ...
         'pump 0.8', struct('pump_scale', 0.8); 'pump 1.2', struct('pump_scale', 1.2); 'noise x5', struct('noise_mult', 5)};
    rs_ = {'S1','S2','S10'};
    out = cell(numel(rs_), 1);
    parfor s = 1:numel(rs_)
        rows = []; lab = strings(0, 1);
        mlist = {'B1','P2','B2'};
        for v = 1:size(V, 1), for mi = 1:3, for sd = 1:20
            rr = struct('scen', rs_{s}, 'method', mlist{mi}, 'Ts', 5, 'seed', sd, 'area_true', [], 'pump_scale', [], 'noise_mult', []);
            f = fieldnames(V{v, 2}); for q = 1:numel(f), rr.(f{q}) = V{v, 2}.(f{q}); end
            rows = [rows; rr]; lab(end+1, 1) = V{v, 1}; %#ok<AGROW>
        end, end, end
        res = run_node_batch(rows, C, struct());
        T = res.metrics; T.variant = lab; out{s} = T;
    end
    RB = vertcat(out{:});
    writetable(RB, fullfile(p.raw, 'node_robustness_runs.csv'));
end

%% L: leak ROC ---------------------------------------------------------------------------------------
if any(stages == 'L')
    sizes = [0 0.5 1 1.5 2 3 5]; thr = [0.8 1.0 1.2 1.5 2.0 2.5];
    jobs = {}; for r = rates, for h = 1:2, jobs{end+1} = {r, h}; end, end %#ok<AGROW>
    out = cell(numel(jobs), 1);
    parfor j = 1:numel(jobs)
        rows = struct('scen', {}, 'method', {}, 'Ts', {}, 'seed', {}, 'leak_on', {}, 'leak_rate', {});
        for q = jobs{j}{2}:2:numel(thr), for z = sizes, for sd = 1:20
            rows(end+1) = struct('scen', 'S4', 'method', 'B1', 'Ts', jobs{j}{1}, 'seed', sd, 'leak_on', thr(q), 'leak_rate', z); %#ok<AGROW>
        end, end, end
        for q = jobs{j}{2}:2:numel(thr), for sd = 1:20
            rows(end+1) = struct('scen', 'S6', 'method', 'B1', 'Ts', jobs{j}{1}, 'seed', sd, 'leak_on', thr(q), 'leak_rate', NaN); %#ok<AGROW>
        end, end
        res = run_node_batch(rows, C, struct());
        out{j} = res.metrics;
    end
    LR = vertcat(out{:});
    writetable(LR, fullfile(p.raw, 'node_leak_roc_runs.csv'));
end

%% M: model accuracy and execution-time proxy ------------------------------------------------------
if any(stages == 'M')
    rows = struct('scen', {'S1','S1','S7','S7','S4','S4'}, 'method', 'P2', 'Ts', 5, 'seed', {1, 2, 1, 2, 1, 2});
    a = run_node_batch(rows, C, struct());
    C2 = C; C2.sim.dt = 0.05;
    b = run_node_batch(rows, C2, struct());
    DT = [a.metrics(:, {'scen','seed','starts','on_h','Ecorr_kWh','h_min','IAE_mh','leak_delay_s'}), ...
          b.metrics(:, {'starts','on_h','Ecorr_kWh','h_min','IAE_mh','leak_delay_s'})];
    DT.Properties.VariableNames(9:end) = strcat(DT.Properties.VariableNames(9:end), '_dt005');
    writetable(DT, fullfile(p.stats, 'dt_convergence_node.csv'));
    % execution-time proxy of processor_step (R = 1), median of repeated calls
    X = table();
    for m = 0:3
        for r = rates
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
        end
    end
    writetable(X, fullfile(p.stats, 'exec_time_proxy.csv'));
end
end
