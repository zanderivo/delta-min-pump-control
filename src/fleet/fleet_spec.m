function F = fleet_spec(runs, C)
%FLEET_SPEC Per-run and per-node settings for a batch of fleet runs (same N and Ts in a batch).
%   runs: struct array with fields
%     method  'F0' (all B1) | 'F1' (all P2) | 'F2' (P2+jitter) | 'F3T1' | 'F3T2' | 'F3T3' | 'F4'
%     fs      'FS1'..'FS4'  supply scenario;  cs 'CS1'..'CS7' connectivity scenario
%     adopt   fraction of nodes that coordinate (others run greedy P2)
%     N, seed, Ts, report ('event'|'periodic'), dclass ('C'|'A'), ploss (extra loss prob)
S = numel(runs); N = runs(1).N; R = N * S; Ts = runs(1).Ts;
dflt = struct('adopt', 1, 'report', 'event', 'dclass', 'C', 'ploss', 0, 'cs', 'CS1');
fn = fieldnames(dflt);
for s = 1:S
    for k = 1:numel(fn)
        if ~isfield(runs, fn{k}) || isempty(runs(s).(fn{k})), runs(s).(fn{k}) = dflt.(fn{k}); end
    end
end
H = 3600; tday = @(clk) C.sim.warmup + clk * H;
o = ones(R, 1); z = zeros(R, 1); neg = -o;
node = repmat((1:N)', S, 1);              % trunk position index
run = kron((1:S)', ones(N, 1));           % run index of each node

% ---- node rows for node_spec-compatible fields ------------------------------
rows = struct('scen', repmat({'S1'}, R, 1), 'method', 'P2', 'Ts', Ts, 'seed', 0);
B = node_spec(rows, C);                   % defaults; overridden below
sp = B.sp; pr = B.pr; P = B.P; Sn = B.S;
sp.base = C.dem.base_L2 * o;
area = z; h0 = z; ylat = z; shad = z; isCoord = false(R, 1); bad = false(R, 1); outr = false(R, 1);
Hsup = C.src.L2.H_supply * o; rmul = o; iws = z; out0 = neg; out1 = neg;
for s = 1:S
    rs = RandStream('mrg32k3a', 'Seed', 100000 + double(runs(s).seed));
    ii = (run == s);
    sp.scale(ii) = C.fleet.scale_rng(1) + diff(C.fleet.scale_rng) * rand(rs, N, 1);
    sp.phase_h(ii) = C.fleet.phase_rng(1) + diff(C.fleet.phase_rng) * rand(rs, N, 1);
    sp.micro_ph(ii, :) = 2 * pi * rand(rs, N, 3);
    area(ii) = C.fleet.area_set(randi(rs, 3, N, 1));
    h0(ii) = C.tank.h0_range(1) + diff(C.tank.h0_range) * rand(rs, N, 1);
    ylat(ii) = C.fleet.lateral * (2 * rand(rs, N, 1) - 1);
    shad(ii) = C.radio.sigma_sh * randn(rs, N, 1);
    adopt = rand(rs, N, 1) < runs(s).adopt;
    isCoord(ii) = adopt & ~any(strcmp(runs(s).method, {'F0', 'F1', 'F1nB'}));
    switch runs(s).fs
        case 'FS1'
        case 'FS2', iws(ii) = 1;                                   % 22:00-04:00 interruption
        case 'FS3', rmul(ii) = 1 / 0.6^2;                          % main capacity -40 %
        case 'FS4', out0(ii) = tday(12); out1(ii) = tday(14);      % 2-h midday outage
        otherwise, error('fleet_spec:fs', 'unknown %s', runs(s).fs);
    end
    if strcmp(runs(s).cs, 'CS4')                                   % 20 % of nodes out of gateway range
        k = find(ii); pick = randperm(rs, N, round(0.2 * N)); outr(k(pick)) = true;
    end
    if strcmp(runs(s).cs, 'CS6')                                   % one faulty node (max urgency forever)
        k = find(ii); bad(k(randi(rs, N))) = true;
    end
end
sp.iws = iws; sp.H_sup = Hsup; sp.out_t0 = out0; sp.out_t1 = out1;
pr.method = 2 * o; mF0 = arrayfun(@(r) strcmp(r.method, 'F0'), runs(:));
pr.method(mF0(run)) = 1;                                           % F0 fleet runs B1 everywhere
mnB = arrayfun(@(r) strcmp(r.method, 'F1nB'), runs(:));
pr.useB(mnB(run)) = 0;                                              % F1nB: P2 without source-aware pre-fill (mechanism ablation)
pr.src_dry = C.ctrl.L2.src_dry * o; pr.src_restart = C.ctrl.L2.src_restart * o; pr.src_warn = C.ctrl.L2.src_warn * o;
pr.iws_known = iws; pr.iws_off_h = sp.iws_off_h;
P.dt = C.sim.dt_fleet; P.area = area; P.P0 = C.src.L2.avail_P0; P.Pf = C.src.L2.avail_Pf; P.isPI = z; P.pump_scale = o;
Sn.src_rng = C.sen.src_rng_L2; Sn.src_sig = C.sen.src_sig_L2;
B.tr.type = z;                                                     % no injected node faults in the fleet

% ---- radio geometry and link budget (gateway at the DMA inlet, x = 0) --------------
xpos = node * C.fleet.spacing;
d_gw = sqrt(xpos.^2 + ylat.^2 + 8^2);
rr = C.radio;
pl = rr.PL0 + 10 * rr.n_exp * log10(max(d_gw, 1)) + shad + rr.pen_dB;
noise = -174 + 10 * log10(rr.bw_star) + rr.NF;
snr = rr.tx_dBm + rr.g_node_dBi + rr.g_gw_dBi - pl - noise;
sf = 12 * o;
for k = 12:-1:7, sf(snr >= rr.snr_req(k - 6) + rr.sf_margin) = k; end
snr(outr) = -60;                                                   % CS4: out of range
p_ul = 1 ./ (1 + exp(-1.5 * (snr - rr.snr_req(sf - 6)')));           % link success vs demod limit
% mesh links (node-node, Meshtastic LongFast SF11/250 kHz, no penetration on one side)
noise_m = -174 + 10 * log10(rr.mesh_bw) + rr.NF;
pm = zeros(N, N, S);
for s = 1:S
    ii = find(run == s);
    X = xpos(ii); Y = ylat(ii);
    D = sqrt((X - X').^2 + (Y - Y').^2) + eye(N);
    PL = rr.PL0 + 10 * rr.n_exp * log10(max(D, 1)) + rr.pen_dB + (shad(ii) + shad(ii)') / 2;
    SN = rr.tx_dBm + 2 * rr.g_node_dBi - PL - noise_m;
    q = 1 ./ (1 + exp(-1.5 * (SN - rr.snr_req(11 - 6))));
    q(logical(eye(N))) = 0;
    pm(:, :, s) = q;
end
% multi-hop reach probability (managed flood, hop limit): 1 - prod(1 - p) over paths, approx.
reach = pm;
for hop = 2:rr.mesh_hops
    for s = 1:S
        Q = reach(:, :, s); A1 = pm(:, :, s);
        relay = 1 - exp(-(Q * A1) * rr.mesh_supp);                 % union over relays (Poisson approx.)
        reach(:, :, s) = 1 - (1 - Q) .* (1 - relay);
        reach(:, :, s) = reach(:, :, s) .* ~eye(N);
    end
end

% ---- coordination settings per node ------------------------------------------
mt = {runs.method};
tierMax = zeros(S, 1);
for s = 1:S
    switch mt{s}
        case {'F0', 'F1', 'F1nB'}, tierMax(s) = 0;
        case 'F2', tierMax(s) = -1;                                % jitter (not a tier)
        case 'F3T1', tierMax(s) = 1;
        case 'F3T2', tierMax(s) = 2;
        case {'F3T3', 'F4'}, tierMax(s) = 3;
    end
end
F.S = S; F.N = N; F.R = R; F.Ts = Ts; F.runs = runs; F.node = node; F.run = run;
F.B = B; F.sp = sp; F.pr = pr; F.P = P; F.Sn = Sn; F.h0 = h0; F.area = area;
F.rmul = rmul; F.isCoord = isCoord; F.bad = bad; F.outr = outr;
F.tierMax = reshape(tierMax(run), [], 1); F.oracle = reshape(strcmp(mt(run), 'F4'), [], 1);
F.jitter = reshape(strcmp(mt(run), 'F2'), [], 1) & isCoord;
F.sf = sf; F.p_ul = p_ul; F.d_gw = d_gw; F.reach = reach; F.snr = snr;
F.periodic = arrayfun(@(r) strcmp(r.report, 'periodic'), runs(:)); F.periodic = reshape(F.periodic(run), [], 1);
F.classA = arrayfun(@(r) strcmp(r.dclass, 'A'), runs(:)); F.classA = reshape(F.classA(run), [], 1);
F.ploss = [runs.ploss]'; F.ploss = reshape(F.ploss(run), [], 1);
F.cs = {runs.cs}';
% trunk constants for the pressure model and the Kantian estimates
rseg = C.fleet.r_total * (25 / N)^2 / N;          % main sized for the fleet: same capacity per building
F.rseg = rseg * rmul;
frac = ((N:-1:1)' / N).^2;                                 % uniform running-pump flow profile
F.kpos = rseg * cumsum(frac);                               % head-loss factor at position i (per (L/min)^2)
F.kpos = F.kpos(node) .* rmul;
F.nmax = sqrt(max(C.src.L2.H_supply - C.fleet.P_target, 0) ./ (F.kpos(node == N) )) / C.fleet.q_nom_est;
F.nmax = reshape(F.nmax(run), [], 1);
end
