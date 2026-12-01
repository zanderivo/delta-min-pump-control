function res = run_fleet_batch(runs, C, opts)
%RUN_FLEET_BATCH Simulate S fleet runs of N buildings on one trunk main each (vectorized).
%   Each node runs the full standalone controller (processor_step); the coordination layer
%   (coord_step) only supplies a start permit. Trunk hydraulics couple the nodes.
if nargin < 3, opts = struct(); end
if ~isfield(opts, 'log'), opts.log = false; end
if ~isfield(opts, 'horizon'), opts.horizon = C.sim.horizon; end
if ~isfield(opts, 'dt'), opts.dt = C.sim.dt_fleet; end
F = fleet_spec(runs, C);
S = F.S; N = F.N; R = F.R; Ts = F.Ts; c = C.ctrl; dt = opts.dt; F.P.dt = dt;
spt = round(Ts / dt); warm = C.sim.warmup;
Nst = round((warm + opts.horizon) / dt);
Mc = 1200; while mod(Mc, spt) ~= 0, Mc = Mc + 1; end
rs = RandStream('mrg32k3a', 'Seed', 7 + 1000 * double(runs(1).seed) + S);

ps.h = F.h0; ps.qin = zeros(R, 1);
st = proc_init(R, Ts, c);
ss.frz_val = F.h0;
K = coord_init(F);
cmd = zeros(R, 1); spd = zeros(R, 1);
z = zeros(R, 1);
o = struct('cmd', z, 'speed', z, 'mode', z, 'leak', z, 'src', z, 'dry', z, 'sf', z, 'defer', z, ...
    'want', z, 'h_on', z, 'h_off', z, 'q_hat', z, 'trend', z, 'q_loss', z, 'ttf', z + 1e4, 'prefill', z, ...
    'opsA', z, 'opsC', z, 'opsM', z);
streams = cell(R, 1);
for r = 1:R, streams{r} = RandStream('mrg32k3a', 'Seed', 500000 + double(runs(F.run(r)).seed) * 997 + F.node(r)); end
tr0 = struct('type', z, 'arm', z - 1, 'need', z - 1, 'delay', z, 'dur', z, 'lvl', z, 'ramp', z + 1, 'gap', z, 'inv_dur', z);
is = struct('fired', false(R, 1), 't_on', z);

% ---- accumulators ----------------------------------------------------------------------------
A = struct();
nz0 = {'served','dem','unmet','below_s','on_s','starts','E_J','defer_s','defer_max','src_trips','dry_trips', ...
       'Plow_s','sup_s','viol','viol_defer','pumped','prev_cmd','prev_src','prev_dry','cops','pops','nticks'};
for k = 1:numel(nz0), A.(nz0{k}) = z; end
A.Pmin = z + inf; A.V0 = nan(R, 1);
A.bucket = zeros(S, 1); A.bk_n = 0; A.peak60 = zeros(S, 1); A.Qsum = zeros(S, 1); A.nQ = 0;
A.last_start = -1e9 * ones(S, 1); A.coinc = zeros(S, 1); A.nstart_run = zeros(S, 1);
A.kur_sum = zeros(S, 1); A.kur_n = 0; A.Phist = zeros(S, 81); A.non_hist = zeros(S, N + 1);
A.hub_down = false(S, 1);
if opts.log, L.t = []; L.Qtot = []; L.non = []; L.Pmin = []; L.Pfar = []; L.tier = []; L.h = []; L.cmd = []; L.Hs = []; end

cs = F.cs;
for k0 = 0:Mc:Nst-1
    nn = min(Mc, Nst - k0);
    tc = (k0:k0+nn-1) * dt;
    sg = scenario_signals(tc, F.sp);
    nt = ceil(nn / spt);
    NZ = zeros(R, 5, nt);
    for r = 1:R, NZ(r, :, :) = reshape(randn(streams{r}, 5, nt), 1, 5, nt); end
    for j = 1:nn
        t = tc(j); kk = k0 + j - 1;
        pfb = cmd;
        % trunk-main hydraulics: segment flows (downstream sum) -> cumulative head loss
        Q = reshape(ps.qin, N, S);
        Qseg = flipud(cumsum(flipud(Q), 1));
        loss = cumsum(reshape(F.rseg, N, S) .* Qseg.^2, 1);
        Hs = sg.Hsup(:, j);
        Pn = max(Hs - loss(:), 0);
        ex.src = Pn; ex.lop = z; ex.q_dem = sg.q_dem(:, j); ex.q_leak = z;
        [ps, y] = plant_node_step(ps, cmd, spd, ex, F.P);
        Qtot = sum(reshape(y.qin, N, S), 1)';
        if t >= warm
            if isnan(A.V0(1)), A.V0 = ps.h .* F.area * 1000; end
            dm = dt / 60;
            A.served = A.served + y.served * dm; A.dem = A.dem + ex.q_dem * dm; A.unmet = A.unmet + y.unmet * dm;
            A.pumped = A.pumped + y.qin * dm;
            A.below_s = A.below_s + (y.h < c.h_service) * dt; A.on_s = A.on_s + (pfb > 0.5) * dt;
            A.E_J = A.E_J + y.P_W * dt;
            rise = (pfb > 0.5) & (A.prev_cmd <= 0.5);
            A.starts = A.starts + rise;
            for s = find(accumarray(F.run(rise), 1, [S 1]) > 0)'
                nr = sum(rise(F.run == s));
                if t - A.last_start(s) < 60, A.coinc(s) = A.coinc(s) + nr; else, A.coinc(s) = A.coinc(s) + nr - 1; end
                A.last_start(s) = t; A.nstart_run(s) = A.nstart_run(s) + nr;
            end
            supon = Hs > 0.5;
            A.sup_s = A.sup_s + supon * dt;
            A.Plow_s = A.Plow_s + (supon & Pn < c.L2.src_dry) * dt;
            A.Pmin(supon) = min(A.Pmin(supon), Pn(supon));
            A.Qsum = A.Qsum + Qtot; A.nQ = A.nQ + 1;
            A.bucket = A.bucket + Qtot; A.bk_n = A.bk_n + 1;
            if A.bk_n * dt >= 60
                A.peak60 = max(A.peak60, A.bucket / A.bk_n); A.bucket(:) = 0; A.bk_n = 0;
            end
        end
        A.prev_cmd = pfb;
        if mod(kk, spt) == 0
            jt = floor((kk - k0) / spt) + 1;
            flt = struct('frz', z, 'inv', z);
            [in, ss] = sensors_node(ss, y, ex, flt, NZ(:, :, jt), F.Sn);
            in.pfb = pfb; in.reset = z; in.clock_h = sg.clock_h(:, j);
            % gateway availability per run
            hub_up = true(S, 1);
            for s = 1:S
                switch cs{s}
                    case 'CS2', hub_up(s) = ~(t >= warm + 3.5 * 3600 && t < warm + 6 * 3600);
                    case 'CS7', hub_up(s) = mod(floor(t / 300), 2) == 0;     % intermittent link, 5 min on/off
                    case 'CS7f', hub_up(s) = mod(floor(t / 20), 2) == 0;     % flicker shorter than hub timeout (test)
                end
                if ~hub_up(s) && ~A.hub_down(s), K.hub_down_t(s) = t; A.hub_down(s) = true; end
                if hub_up(s), A.hub_down(s) = false; end
            end
            truth = struct('pend', double(o.want > 0.5 | o.defer > 0.5) .* (o.cmd < 0.5), 'ttf', o.ttf, 'on', o.cmd);
            [K, permit] = coord_step(K, F, C, t, o, in, Qtot, hub_up, truth, rs);
            [o, st] = processor_step(in, st, F.pr, c, permit);
            cmd = o.cmd; spd = o.speed;
            if t >= warm
                A.defer_s = A.defer_s + o.defer * Ts;
                A.cops = A.cops + K.ops; A.pops = A.pops + o.opsA + o.opsC + o.opsM; A.nticks = A.nticks + 1;
                A.defer_max = max(A.defer_max, st.defer_t);
                A.viol = A.viol + (o.cmd > 0.5 & (o.src > 0.5 | o.dry > 0.5));
                A.viol_defer = A.viol_defer + (st.defer_t > c.defer_max + Ts) + (o.defer > 0.5 & in.h <= c.coord_floor - 0.01);
                A.src_trips = A.src_trips + (o.src > 0.5 & A.prev_src <= 0.5);
                A.dry_trips = A.dry_trips + (o.dry > 0.5 & A.prev_dry <= 0.5);
                if mod(kk, round(60 / dt)) == 0
                    % Kuramoto order parameter of fill/drain phases
                    span = max(o.h_off - o.h_on, 0.05);
                    x = min(max((y.h - o.h_on) ./ span, 0), 1);
                    ph = pi * x .* (cmd > 0.5) + (2 * pi - pi * x) .* (cmd <= 0.5);
                    zr = abs(accumarray(F.run, exp(1i * ph), [S 1]) / N);
                    A.kur_sum = A.kur_sum + zr; A.kur_n = A.kur_n + 1;
                    non = accumarray(F.run, cmd > 0.5, [S 1]);
                    A.non_hist = A.non_hist + full(sparse((1:S)', non + 1, 1, S, N + 1));
                    pb = min(max(round(Pn / 0.25), 0), 80) + 1;
                    msk = Hs > 0.5;
                    A.Phist = A.Phist + full(sparse(F.run(msk), pb(msk), 1, S, 81));
                end
            end
            A.prev_src = o.src; A.prev_dry = o.dry;
            if opts.log && mod(kk, round(30 / dt)) == 0
                L.t(end+1) = t; L.Qtot(:, end+1) = Qtot; L.non(:, end+1) = accumarray(F.run, cmd > 0.5, [S 1]);
                PP = reshape(Pn, N, S); L.Pmin(:, end+1) = min(PP, [], 1)'; L.Pfar(:, end+1) = PP(N, :)';
                L.tier(:, end+1) = K.tier; L.h(:, end+1) = y.h; L.cmd(:, end+1) = cmd; L.Hs(:, end+1) = Hs(1:N:end);
            end
        end
    end
end
A.V1 = ps.h .* F.area * 1000;
res.F = F; res.A = A; res.K = K;
res.metrics = finalize_fleet_metrics(A, K, F, C, opts.horizon);
if opts.log, res.L = L; end
end
