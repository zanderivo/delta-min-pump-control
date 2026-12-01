function B = node_spec(rows, C)
%NODE_SPEC Build per-instance scenario, fault, controller, plant and sensor settings.
%   rows: struct array with fields scen, method, Ts, seed and optional overrides:
%     useA useB useC gateL runsum hon_fix hoff_fix area_true pump_scale noise_mult
%   All rows of one batch must share Ts. Exogenous signals depend only on
%   (scen, seed), so different methods with the same seed are exactly paired.
R = numel(rows);
H = 3600;                                  % s
tday = @(clk) C.sim.warmup + clk * H;      % sim time of a clock hour on the evaluated day
dflt = struct('useA', 1, 'useB', 1, 'useC', 1, 'gateL', 1, 'runsum', 1, ...
    'hon_fix', C.ctrl.h_on_fixed, 'hoff_fix', C.ctrl.h_off, 'area_true', C.tank.area, ...
    'pump_scale', 1, 'noise_mult', 1, 'qout_bias', 0, 'negctrl', 0, ...
    'band', C.ctrl.band_target, 'tpref', C.ctrl.t_prefill, 'honrate', C.ctrl.hon_rate, 'leak_on', C.ctrl.leak_on, 'leak_rate', NaN);
fn = fieldnames(dflt);
for r = 1:R
    for k = 1:numel(fn)
        if ~isfield(rows, fn{k}) || isempty(rows(r).(fn{k})), rows(r).(fn{k}) = dflt.(fn{k}); end
    end
end
col = @(f) reshape([rows.(f)], [], 1);
z = zeros(R, 1); o = ones(R, 1); neg = -ones(R, 1);

%% exogenous profile parameters (scenario_signals)
sp.base = C.dem.base_L1 * o;  sp.lowfac = o;  sp.clock0 = C.sim.t0_clock + z;
sp.night_min = C.dem.night_min + z;
sp.m_c = C.dem.morning(1) + z; sp.m_w = C.dem.morning(2) + z; sp.m_amp = C.dem.morning(3) + z;
sp.e_c = C.dem.evening(1) + z; sp.e_w = C.dem.evening(2) + z; sp.e_amp = C.dem.evening(3) + z;
hh = (0:0.001:23.999);
D = C.dem;
rawm = D.night_min + 0.30 ./ (1 + exp(-(hh - 6.5) / 0.4)) .* (1 - 1 ./ (1 + exp(-(hh - 22.5) / 0.4))) ...
    + D.morning(3) * exp(-0.5 * ((mod(hh - D.morning(1) + 12, 24) - 12) / D.morning(2)).^2) ...
    + D.evening(3) * exp(-0.5 * ((mod(hh - D.evening(1) + 12, 24) - 12) / D.evening(2)).^2);
sp.dnorm = mean(rawm) + z;
sp.step_amp = z; sp.step_t0 = neg; sp.step_t1 = neg;
sp.rapid = z; sp.rapid_t0 = neg; sp.rapid_t1 = neg; sp.rapid_per = 300 * o; sp.rapid_lo = 4 * o; sp.rapid_hi = 20 * o;
sp.micro_amp = z; sp.leak_rate = z; sp.leak_t0 = neg; sp.leak_t1 = neg;
sp.src_nom = C.src.L1.nominal * o; sp.srcE_t0 = neg; sp.srcE_t1 = neg; sp.srcE_lvl = sp.src_nom; sp.src_ramp = 300 * o;
sp.iws = z; sp.iws_off_h = 22 * o; sp.iws_on_h = 4 * o; sp.iws_ramp = 600 * o;
sp.chat_t0 = neg; sp.chat_t1 = neg; sp.chat_per = 60 * o; sp.chat_lo = 0.22 * o; sp.chat_hi = 0.38 * o;
sp.H_sup = C.src.L2.H_supply * o; sp.out_t0 = neg; sp.out_t1 = neg;
sp.lopE_t0 = neg; sp.lopE_t1 = neg; sp.rst_delay = 300 * o;
sp.frz_t0 = neg; sp.frz_t1 = neg; sp.inv_t0 = neg; sp.inv_t1 = neg;
sp.scale = o; sp.phase_h = z; sp.micro_ph = zeros(R, 3);

%% faults (fault_inject)
tr.type = z; tr.arm = neg; tr.need = neg; tr.delay = z; tr.dur = z; tr.lvl = 0.15 * o;
tr.ramp = 300 * o; tr.gap = z; tr.inv_dur = z;

h0 = z; seeds = col('seed');
for r = 1:R
    rs = RandStream('mrg32k3a', 'Seed', double(seeds(r)));      % seed-only stream: paired across methods
    sp.scale(r) = 0.9 + 0.2 * rand(rs);
    sp.phase_h(r) = -0.25 + 0.5 * rand(rs);
    h0(r) = C.tank.h0_range(1) + diff(C.tank.h0_range) * rand(rs);
    sp.micro_ph(r, :) = 2 * pi * rand(rs, 1, 3);
    dly = rand(rs);                                            % fault phase offset draw
    switch char(rows(r).scen)
        case 'S1'   % normal residential demand
        case 'S2'   % sudden high demand
            sp.step_amp(r) = 14; sp.step_t0(r) = tday(8); sp.step_t1(r) = tday(12);
        case 'S3'   % low-demand period
            sp.lowfac(r) = 0.35;
        case 'S4'   % unmetered leak 3 L/min
            sp.leak_rate(r) = 3; sp.leak_t0(r) = tday(6); sp.leak_t1(r) = tday(18);
        case {'S5', 'S5b'}   % low source water: onset while pump ON (S5) / OFF (S5b)
            tr.type(r) = 1; tr.arm(r) = tday(9); tr.need(r) = double(strcmp(rows(r).scen, 'S5'));
            tr.delay(r) = 60 * dly; tr.dur(r) = 3600; tr.lvl(r) = 0.15;
            if strcmp(rows(r).scen, 'S5'), tr.ramp(r) = 120; else, tr.ramp(r) = 1800; end   % abrupt / gradual drawdown
        case 'S6'   % sensor noise + small measurement variation
            rows(r).noise_mult = 2.5; sp.micro_amp(r) = 1.5;
        case 'S7'   % rapid repeated demand changes
            sp.rapid(r) = 1; sp.rapid_t0(r) = tday(6); sp.rapid_t1(r) = tday(18);
        case 'S8'   % level transmitter frozen while pumping, later invalid
            tr.type(r) = 3; tr.arm(r) = tday(10); tr.need(r) = 1; tr.delay(r) = 30 * dly;
            tr.dur(r) = 1800; tr.gap(r) = 1800; tr.inv_dur(r) = 1200;
        case 'S9'   % loss of prime while running (source sensor healthy)
            tr.type(r) = 2; tr.arm(r) = tday(8); tr.need(r) = 1; tr.delay(r) = 60 * dly; tr.dur(r) = 3600;
        case 'S10'  % intermittent supply 22:00-04:00 (D2 Maynilad night interruption)
            sp.iws(r) = 1;
        case 'C1'   % leak + high demand
            sp.leak_rate(r) = 3; sp.leak_t0(r) = tday(6); sp.leak_t1(r) = tday(18);
            sp.step_amp(r) = 14; sp.step_t0(r) = tday(8); sp.step_t1(r) = tday(12);
        case 'C2'   % leak + low source
            sp.leak_rate(r) = 3; sp.leak_t0(r) = tday(6); sp.leak_t1(r) = tday(18);
            tr.type(r) = 1; tr.arm(r) = tday(12) + 600 * dly; tr.need(r) = -1; tr.dur(r) = 3600;
        case 'C3'   % demand above pump capacity (infeasible by design)
            sp.step_amp(r) = 40; sp.step_t0(r) = tday(9); sp.step_t1(r) = tday(11);
        case 'C4'   % source chattering around the trip level
            sp.chat_t0(r) = tday(10) + 60 * dly; sp.chat_t1(r) = sp.chat_t0(r) + 3600;
        case 'C5'   % outlet flow meter under-reads by 1 L/min (bias)
            rows(r).qout_bias = -1.0;
        case 'SNEG' % negative control: leak downstream of the single common meter
            sp.leak_rate(r) = 3; sp.leak_t0(r) = tday(6); sp.leak_t1(r) = tday(18); rows(r).negctrl = 1;
        otherwise
            error('node_spec:scen', 'Unknown scenario %s', rows(r).scen);
    end
end

col = @(f) reshape([rows.(f)], [], 1);   % re-bind: rows were modified by scenario overrides
%% controller settings
mcode = containers.Map({'B0', 'B1', 'P2', 'B2'}, {0, 1, 2, 3});
pr.method = cellfun(@(s) mcode(char(s)), {rows.method})';
pr.useA = col('useA'); pr.useB = col('useB'); pr.useC = col('useC'); pr.gateL = col('gateL');
pr.runsum = col('runsum'); pr.hon_fix = col('hon_fix'); pr.hoff_fix = col('hoff_fix');
pr.band = col('band'); pr.tpref = col('tpref'); pr.honrate = col('honrate'); pr.leak_on = col('leak_on');
lr = col('leak_rate'); sel = ~isnan(lr); sp.leak_rate(sel) = lr(sel);   % leak-size sweep (0 = healthy control day)
pr.src_dry = C.ctrl.L1.src_dry * o; pr.src_restart = C.ctrl.L1.src_restart * o; pr.src_warn = C.ctrl.L1.src_warn * o;
pr.I_nom = C.pp.I_nom * o; pr.iws_known = sp.iws; pr.iws_off_h = sp.iws_off_h;

%% plant + sensors
P.dt = C.sim.dt; P.area = col('area_true'); P.pump_scale = col('pump_scale');
P.isPI = double(pr.method == 3); P.pp = C.pp; P.P0 = C.src.L1.avail_P0; P.Pf = C.src.L1.avail_Pf;
S.bits = C.sen.bits; S.level_rng = C.sen.level_rng; S.level_sig = C.sen.level_sig;
S.flow_rng = C.sen.flow_rng; S.qout_rng = C.sen.qout_rng; S.flow_sig = C.sen.flow_sig; S.src_rng = C.sen.src_rng_L1;
S.src_sig = C.sen.src_sig_L1; S.cur_rng = C.sen.cur_rng; S.cur_sig = C.sen.cur_sig;
S.noise_mult = col('noise_mult'); S.qout_bias = col('qout_bias'); S.negctrl = col('negctrl');

B.R = R; B.rows = rows; B.sp = sp; B.tr = tr; B.pr = pr; B.P = P; B.S = S; B.h0 = h0;
B.Ts = rows(1).Ts; B.seeds = seeds;
B.src_dry_true = C.ctrl.L1.src_dry;
B.scen_idx = cellfun(@(s) sum(double(char(s)) .* (1:numel(char(s)))), {rows.scen})';
end
