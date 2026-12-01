function res = run_node_batch(rows, C, opts)
%RUN_NODE_BATCH Closed-loop simulation of R independent nodes (vectorized), online metrics.
%   Same plant/sensor/processor functions as the Simulink model (node_system.slx).
%   opts.log      : Rx1 logical, store 10-s decimated traces for these rows
%   opts.ticklog  : true -> store per-tick command/level/mode/alarm (equivalence test)
%   opts.horizon  : evaluated seconds (default C.sim.horizon)
if nargin < 3, opts = struct(); end
B = node_spec(rows, C);
R = B.R; Ts = B.Ts; dt = C.sim.dt; c = C.ctrl;
if ~isfield(opts, 'log'), opts.log = false(R, 1); end
if ~isfield(opts, 'ticklog'), opts.ticklog = false; end
if ~isfield(opts, 'horizon'), opts.horizon = C.sim.horizon; end
spt = round(Ts / dt);
Ttot = C.sim.warmup + opts.horizon;
Nst = round(Ttot / dt);
Mc = 3000; while mod(Mc, spt) ~= 0, Mc = Mc + 1; end
warm = C.sim.warmup;

% states
ps.h = B.h0; ps.qin = zeros(R, 1);
st = proc_init(R, Ts, c);
is.fired = false(R, 1); is.t_on = zeros(R, 1);
ss.frz_val = B.h0;
cmd = zeros(R, 1); spd = zeros(R, 1);
o = blank_out(R, c);
streams = cell(R, 1);
for r = 1:R
    streams{r} = RandStream('mrg32k3a', 'Seed', double(B.seeds(r)) * 7919 + B.scen_idx(r));
end

% metrics accumulators
z = zeros(R, 1); M = struct();
f0 = {'E_alt_J','pumped','served','leakV','ovf','unmet','E_J','on_s','IAE','ISE','below_s','deficit_ms', ...
      'starts','switches','unsafe_src_s','unsafe_lop_s','starts_unsafe','dry_trips','dry_false', ...
      'src_trips','leak_fa','healthy_s','ops_sum','ops_peak','ticks','mode_chg','defer_s', ...
      'prefill_s','sf_s','abs_err_sum','sq_err_sum','n_eval'};
for k = 1:numel(f0), M.(f0{k}) = z; end
M.hmin = z + inf; M.hmax = z - inf; M.mode_ticks = zeros(R, 9);
M.leak_on_t = nan(R, 1); M.leak_det_t = nan(R, 1);
M.ep_src_t = nan(R, 1); M.lat_src = nan(R, 1); M.ep_lop_t = nan(R, 1); M.lat_lop = nan(R, 1);
M.V_start = nan(R, 1); M.V_end = z;
prev_pfb = z; prev_leak = z; prev_dry = z; prev_src = z; prev_mode = zeros(R, 1);

% logs
nlog = sum(opts.log); kdec = round(10 / dt); Kl = ceil(Nst / kdec);
if nlog > 0
    L.t = zeros(1, Kl); L.idx = find(opts.log);
    lf = {'h','h_meas','qin','served','qdem','qleak','src','cmd','speed','mode','h_on','h_off', ...
          'qhat','qloss','leak','srcal','dry','sf','defer','P_W','prefill','lop'};
    for k = 1:numel(lf), L.(lf{k}) = zeros(nlog, Kl); end
    kl = 0;
end
if opts.ticklog
    Nt = floor(Nst / spt) + 1; T.cmd = zeros(R, Nt); T.h = zeros(R, Nt); T.mode = zeros(R, Nt);
    T.leak = zeros(R, Nt); T.kt = 0;
end

hmeas_last = B.h0;
P = B.P;
for k0 = 0:Mc:Nst-1
    nn = min(Mc, Nst - k0);
    tc = (k0:k0+nn-1) * dt;
    sg = scenario_signals(tc, B.sp);
    nt = ceil(nn / spt);
    NZ = zeros(R, 5, nt);
    for r = 1:R, NZ(r, :, :) = reshape(randn(streams{r}, 5, nt), 1, 5, nt); end
    for j = 1:nn
        t = tc(j); kk = k0 + j - 1;
        pfb = cmd;
        [is, fa] = fault_inject(is, t, pfb, B.tr);
        src = sg.src(:, j);
        src = src - fa.src_depth .* (src - fa.lvl) .* (fa.lvl < src);
        ex.src = src; ex.lop = max(sg.lop(:, j), fa.lop);
        ex.q_dem = sg.q_dem(:, j); ex.q_leak = sg.q_leak(:, j);
        [ps, y] = plant_node_step(ps, cmd, spd, ex, P);

        % ---- metrics (evaluation window only) ----
        if t >= warm
            if isnan(M.V_start(1)), M.V_start = ps.h .* P.area * 1000; end
            dm = dt / 60;
            M.pumped = M.pumped + y.qin * dm;  M.served = M.served + y.served * dm;
            M.leakV = M.leakV + y.leak * dm;   M.ovf = M.ovf + y.overflow * dm;
            M.unmet = M.unmet + y.unmet * dm;  M.E_J = M.E_J + y.P_W * dt;  M.E_alt_J = M.E_alt_J + y.P_alt * dt;
            M.on_s = M.on_s + (pfb > 0.5) * dt;
            e = y.h - c.h_ref;
            M.IAE = M.IAE + abs(e) * dt;  M.ISE = M.ISE + e.^2 * dt;
            M.below_s = M.below_s + (y.h < c.h_service) * dt;
            M.deficit_ms = M.deficit_ms + max(0, c.h_service - y.h) * dt;
            M.hmin = min(M.hmin, y.h); M.hmax = max(M.hmax, y.h);
            rise = (pfb > 0.5) & (prev_pfb <= 0.5);
            M.starts = M.starts + rise;
            M.switches = M.switches + (abs(pfb - prev_pfb) > 0.5);
            uns = src < B.src_dry_true; ul = ex.lop > 0.5;
            on = pfb > 0.5;
            M.unsafe_src_s = M.unsafe_src_s + (on & uns) * dt;
            M.unsafe_lop_s = M.unsafe_lop_s + (on & ul) * dt;
            M.starts_unsafe = M.starts_unsafe + (rise & (uns | ul));
            ns = isnan(M.ep_src_t) & on & uns; M.ep_src_t(ns) = t;
            ds = ~isnan(M.ep_src_t) & isnan(M.lat_src) & ~on; M.lat_src(ds) = t - M.ep_src_t(ds);
            nl = isnan(M.ep_lop_t) & on & ul; M.ep_lop_t(nl) = t;
            dl = ~isnan(M.ep_lop_t) & isnan(M.lat_lop) & ~on; M.lat_lop(dl) = t - M.ep_lop_t(dl);
            lk = ex.q_leak > 0;
            M.healthy_s = M.healthy_s + (~lk) * dt;
            nlk = isnan(M.leak_on_t) & lk; M.leak_on_t(nlk) = t;
            det = isnan(M.leak_det_t) & lk & (o.leak > 0.5); M.leak_det_t(det) = t;
            lrise = (o.leak > 0.5) & (prev_leak <= 0.5);
            M.leak_fa = M.leak_fa + (lrise & ~lk);
            drise = (o.dry > 0.5) & (prev_dry <= 0.5);
            M.dry_trips = M.dry_trips + drise;
            M.dry_false = M.dry_false + (drise & ~ul & ~uns);
            M.src_trips = M.src_trips + ((o.src > 0.5) & (prev_src <= 0.5));
            M.n_eval = M.n_eval + 1;
        end
        prev_pfb = pfb; prev_leak = o.leak; prev_dry = o.dry; prev_src = o.src;

        % ---- processor tick (sample, compute, hold) ----
        if mod(kk, spt) == 0
            jt = floor((kk - k0) / spt) + 1;
            nz = NZ(:, :, jt);
            flt.frz = fa.frz; flt.inv = fa.inv;
            [in, ss] = sensors_node(ss, y, ex, flt, nz, B.S);
            in.pfb = pfb; in.reset = sg.reset(:, j); in.clock_h = sg.clock_h(:, j);
            [o, st] = processor_step(in, st, B.pr, c, ones(R, 1));
            cmd = o.cmd; spd = o.speed; hmeas_last = in.h;
            if t >= warm
                ops = o.opsA + o.opsC + o.opsM;
                M.ops_sum = M.ops_sum + ops; M.ops_peak = max(M.ops_peak, ops); M.ticks = M.ticks + 1;
                M.mode_chg = M.mode_chg + (o.mode ~= prev_mode);
                M.defer_s = M.defer_s + o.defer * Ts;
                M.prefill_s = M.prefill_s + o.prefill * Ts;
                M.sf_s = M.sf_s + o.sf * Ts;
            end
            idx = sub2ind([R, 9], (1:R)', o.mode + 1);
            M.mode_ticks(idx) = M.mode_ticks(idx) + 1;
            prev_mode = o.mode;
            if opts.ticklog
                T.kt = T.kt + 1; T.cmd(:, T.kt) = o.cmd; T.h(:, T.kt) = y.h; T.mode(:, T.kt) = o.mode; T.leak(:, T.kt) = o.leak;
            end
        end
        if nlog > 0 && mod(kk, kdec) == 0
            kl = kl + 1; ii = L.idx; L.t(kl) = t;
            L.h(:, kl) = y.h(ii); L.h_meas(:, kl) = hmeas_last(ii); L.qin(:, kl) = y.qin(ii);
            L.served(:, kl) = y.served(ii); L.qdem(:, kl) = ex.q_dem(ii); L.qleak(:, kl) = ex.q_leak(ii);
            L.src(:, kl) = src(ii); L.cmd(:, kl) = cmd(ii); L.speed(:, kl) = spd(ii); L.mode(:, kl) = o.mode(ii);
            L.h_on(:, kl) = o.h_on(ii); L.h_off(:, kl) = o.h_off(ii); L.qhat(:, kl) = o.q_hat(ii);
            L.qloss(:, kl) = o.q_loss(ii); L.leak(:, kl) = o.leak(ii); L.srcal(:, kl) = o.src(ii);
            L.dry(:, kl) = o.dry(ii); L.sf(:, kl) = o.sf(ii); L.defer(:, kl) = o.defer(ii);
            L.P_W(:, kl) = y.P_W(ii); L.prefill(:, kl) = o.prefill(ii); L.lop(:, kl) = ex.lop(ii);
        end
    end
end
M.V_end = ps.h .* P.area * 1000;
res.M = M; res.B = B;
res.metrics = finalize_node_metrics(M, B, C, opts.horizon);
if nlog > 0
    fl = fieldnames(L);
    for k = 1:numel(fl)
        if size(L.(fl{k}), 2) == Kl, L.(fl{k}) = L.(fl{k})(:, 1:kl); end
    end
    res.L = L;
end
if opts.ticklog
    T.cmd = T.cmd(:, 1:T.kt); T.h = T.h(:, 1:T.kt); T.mode = T.mode(:, 1:T.kt); T.leak = T.leak(:, 1:T.kt);
    res.T = T;
end
end

function o = blank_out(R, c)
z = zeros(R, 1);
o = struct('cmd', z, 'speed', z, 'mode', z, 'leak', z, 'src', z, 'dry', z, 'sf', z, 'defer', z, ...
    'want', z, 'h_on', z + c.h_on_fixed, 'h_off', z + c.h_off, 'q_hat', z, 'trend', z, 'q_loss', z, ...
    'ttf', z, 'prefill', z, 'opsA', z, 'opsC', z, 'opsM', z);
end
