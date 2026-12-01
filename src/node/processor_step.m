function [o, st] = processor_step(in, st, pr, c, permit)
%PROCESSOR_STEP One execution tick of the simulated microcontroller (R instances, vectorized).
%
%   Execution cycle (identical for all methods; disabled stages are skipped and
%   not counted in the operation tally):
%     1 acquire + validate (range, validity flag, stale/frozen detection)
%     2 demand estimation (fast/slow causal EMA, bounded trend)
%     3 leak supervision (windowed water-balance residual, O(N) or O(1))
%     4 source supervision (trip/restart latch, source trend)
%     5 dry-run supervision (flow + current underload, grace, confirm, retry)
%     6 threshold scheduling (fixed | adaptive P2 components A,B,C + leak gating)
%     7 command arbitration (protection > emergency > coordination > hysteresis/PI)
%     8 mode resolution + bookkeeping
%
%   in : struct of Rx1 measured inputs  h, qin, qout, src, cur, pfb, reset, valid, clock_h
%   pr : struct of Rx1 per-instance settings
%        method 0=B0 fixed ON/OFF, 1=B1 fixed+supervisor, 2=P2 adaptive, 3=B2 PI/VFD
%        useA useB useC gateL runsum src_dry src_restart src_warn I_nom iws_known iws_off_h hon_fix hoff_fix band tpref honrate
%   permit : Rx1 coordination permission for a NON-emergency start (1 when standalone)
%   o  : outputs (cmd, speed, mode, flags, thresholds, estimates, urgency, ops)

Ts = st.Ts;
R  = numel(in.h);
m  = pr.method;
isB0 = (m == 0); sup = ~isB0; isP = (m == 2); isPI = (m == 3);
A  = c.area_model * 1000;                         % L per m of level
nA = zeros(R, 1); nC = zeros(R, 1); nM = zeros(R, 1);   % op tally: arith, compare, memory

%% 1 acquisition + validation --------------------------------------------------
h = in.h;
same = (abs(h - st.h_prev) < 1e-9) & (h > 0.002) & (h < 1.998);   % rail readings are saturated, not stale
st.same_cnt = (st.same_cnt + Ts) .* same;
st.h_prev = h;
bad = (in.valid < 0.5) | (h < 0) | (h > 2.05) | (st.same_cnt >= max(c.stale_sec, c.stale_min_n * Ts));
st.sf_ok = (st.sf_ok + Ts) .* ~bad;
st.sf = sup & (bad | (st.sf & st.sf_ok < c.sf_clear));
nA = nA + 3; nC = nC + 6; nM = nM + 8;

%% 2 demand estimation ---------------------------------------------------------
af = exp(-Ts / c.tau_fast); as = exp(-Ts / c.tau_slow);
first = st.k == 0;
if first
    st.qf(:) = in.qout; st.qs(:) = in.qout;
    for i = 1:st.Ntr, st.tr_buf(i, :) = in.qout'; end
    st.s1(:) = in.src; st.s2(:) = in.src;
end
st.qf = af * st.qf + (1 - af) * in.qout;
st.qs = as * st.qs + (1 - as) * in.qout;
ip = mod(st.k, st.Ntr) + 1;
q_old = st.tr_buf(ip, :)';
st.tr_buf(ip, :) = st.qf';
trend = min(max((st.qf - q_old) / (st.Ntr * Ts), -c.trend_max), c.trend_max);
nA = nA + 9; nC = nC + 2; nM = nM + 6;

%% 3 leak supervision ------------------------------------------------------------
st.Vnet = st.Vnet + (in.qin - in.qout) * (Ts / 60);
U = st.Vnet - h * A;                                % cumulative unexplained loss (L)
il = mod(st.k, st.Nl) + 1;
dU = U - st.U_prev; st.U_prev = U;
U_old = st.U_buf(il, :)';
st.U_buf(il, :) = U';
st.dU_buf(il, :) = dU';
full = st.k >= st.Nl;
loss_run = (U - U_old) / (c.leak_win / 60);        % O(1) running-sum residual
loss_win = sum(st.dU_buf, 1)' / (c.leak_win / 60); % O(N) window sum residual
q_loss = sup .* full .* (pr.runsum .* loss_run + (1 - pr.runsum) .* loss_win);
st.lk_block = max(st.lk_block - Ts, 0);
st.lk_block(st.sf) = c.leak_win;                  % residual invalid while level sensor faulty
ok_l = full & (st.lk_block <= 0) & (st.same_cnt == 0);   % only fresh level samples confirm a leak
on_ = sup & ok_l & (q_loss >= pr.leak_on);
off_ = sup & ok_l & (q_loss <= min(c.leak_off, 0.55 * pr.leak_on));
st.lk_conf = (st.lk_conf + Ts) .* on_ + max(st.lk_conf - Ts, 0) .* ~on_;
st.lk_clr = (st.lk_clr + Ts) .* off_;
st.leak = sup & ((st.leak & ~(st.lk_clr >= c.leak_clear)) | (st.lk_conf >= c.leak_confirm));
st.leak(st.sf) = false; st.lk_conf(st.sf) = 0;            % leak diagnosis invalid during a level-sensor fault
nA = nA + sup .* (8 + (1 - pr.runsum) .* st.Nl);
nC = nC + sup .* 5;
nM = nM + sup .* (6 + (1 - pr.runsum) .* st.Nl);

%% 4 source supervision ------------------------------------------------------------
a1 = exp(-Ts / c.src_trend_tau);
st.s1 = a1 * st.s1 + (1 - a1) * in.src;
st.s2 = a1 * st.s2 + (1 - a1) * st.s1;
src_slope = (st.s1 - st.s2) / c.src_trend_tau;     % m/s, causal slope estimate
low = in.src < pr.src_dry;
okr = in.src >= pr.src_restart;
st.src_al = sup & (st.src_al | low);
st.src_rec = (st.src_rec + Ts) .* (st.src_al & okr & ~low);
rec = st.src_rec >= c.src_recover;
st.src_al = st.src_al & ~rec;
st.src_rec = st.src_rec .* ~rec;
nA = nA + sup .* 7; nC = nC + sup .* 4; nM = nM + sup .* 4;

%% 5 dry-run supervision ---------------------------------------------------------------
running = (st.last_cmd > 0.5) & (in.pfb > 0.5);
st.on_time = (st.on_time + Ts) .* running;
I_exp = pr.I_nom .* max(st.speed, 0.3).^2;
under = running & (st.on_time >= c.dry_grace) & (in.qin < c.dry_flow) & (in.cur < c.dry_cur_frac * I_exp);
st.dry_conf = (st.dry_conf + Ts) .* under + max(st.dry_conf - Ts, 0) .* (running & ~under);
st.dry_conf = st.dry_conf .* running;
trip = sup & (st.dry_conf >= c.dry_confirm);
st.dry_age = (st.dry_age + Ts) .* st.dry;
clr = (in.reset > 0.5 & ~low) | (st.dry_age >= c.dry_retry);
st.dry = sup & ((st.dry & ~clr) | trip);
nA = nA + sup .* 6; nC = nC + sup .* 8; nM = nM + sup .* 5;

%% 6 threshold scheduling --------------------------------------------------------------
h_off = pr.hoff_fix;
q_pred = max(0, st.qf + c.t_look * trend);
hon_A = min(max(c.h_service + c.margin + q_pred * (c.t_res / 60) / A, c.h_on_min), c.h_on_max);
hon_t = pr.hon_fix + (hon_A - pr.hon_fix) .* pr.useA;
% component C: rate-limited threshold motion (anti-chatter under rapid demand changes)
step = pr.honrate * Ts;
st.hon_rl = pr.useC .* (st.hon_rl + min(max(hon_t - st.hon_rl, -step), step)) + (1 - pr.useC) .* hon_t;
hon = st.hon_rl;
hoff_A = min(max(hon + pr.band, pr.hoff_fix), c.h_off_max);   % reserve-shifted upper threshold
h_off = pr.hoff_fix + (hoff_A - pr.hoff_fix) .* pr.useA;
% component B: source-aware pre-fill (predicted source loss or known supply-off window)
tt_dry = (in.src - pr.src_dry) ./ max(-src_slope, 1e-6);          % s until source trip
pred_loss = (src_slope < c.src_fall_rate) & (tt_dry < pr.tpref) & ~low;
tto = mod(pr.iws_off_h - in.clock_h, 24) * 3600;                  % s until scheduled off
sched = (pr.iws_known > 0.5) & (tto < pr.tpref) & ~low;
pref = isP & pr.useB & (pred_loss | sched);
hon(pref) = max(hon(pref), c.prefill_h_on);
h_off(pref) = c.prefill_h_off;
% abnormal-condition gating: confirmed leak -> conservative reserve
lg = isP & pr.gateL & st.leak;
hon(lg) = max(hon(lg), c.leak_h_on);
hon = min(hon, h_off - c.min_gap);
hon(~isP) = pr.hon_fix(~isP);
h_off(~isP) = pr.hoff_fix(~isP);
nA = nA + isP .* 16; nC = nC + isP .* 12; nM = nM + isP .* 4;

%% 7 command arbitration ----------------------------------------------------------------
st.don  = (st.don + Ts) .* (st.last_cmd > 0.5);
st.doff = (st.doff + Ts) .* (st.last_cmd <= 0.5);
prot = (h >= c.h_stop) | (sup & (st.sf | st.dry | st.src_al));
emerg = ~prot & (h <= c.h_emerg);
cmd = st.last_cmd;
speed = st.speed;
% ON/OFF hysteresis methods
stop_req = (st.last_cmd > 0.5) & (h >= h_off) & (st.don >= c.dwell);
want = (st.last_cmd <= 0.5) & (h <= hon) & (st.doff >= c.dwell);
% B2: PI level loop on a variable-speed drive
e = c.h_ref - h;
st.integ = min(max(st.integ + isPI .* (c.pi_ki * e * Ts), 0), 1);
u = c.pi_kp * e + st.integ;
% sleep/wake band around h_ref; PI modulates speed while awake
stop_pi = (st.last_cmd > 0.5) & (h >= c.h_ref + c.vfd_band) & (st.don >= c.dwell);
want_pi = (st.last_cmd <= 0.5) & (h <= c.h_ref - c.vfd_band) & (st.doff >= c.dwell);
stop_req(isPI) = stop_pi(isPI);
want(isPI) = want_pi(isPI);
% coordination layer may DEFER a non-emergency start (bounded, invariant I2)
force = (st.defer_t >= c.defer_max) | (h <= c.coord_floor);
allow = (permit > 0.5) | force;
deferred = want & ~allow & ~prot & ~emerg;
st.defer_t = (st.defer_t + Ts) .* deferred;
start = want & allow;
cmd(stop_req) = 0;
cmd(start) = 1;
cmd(emerg) = 1;
cmd(prot) = 0;
speed(:) = 1;
spi = min(max(u, c.vfd_nmin), 1);
speed(isPI) = spi(isPI);
speed(emerg) = 1;
speed = speed .* cmd;
nA = nA + 4 + isPI .* 8; nC = nC + 12 + isPI .* 4; nM = nM + 4;

%% 8 mode resolution + bookkeeping --------------------------------------------------------
% 0 INIT 1 NORMAL 2 HIGH_DEMAND 3 ENERGY_SAVING 4 LEAK 5 LOW_SOURCE 6 DRY_RUN 7 SENSOR_FAULT 8 DEFERRED
mode = ones(R, 1);
mode(st.qs >= c.q_high) = 2;
mode(st.qs <= c.q_low) = 3;
if st.k * Ts < c.init_sec, mode(:) = 0; end
mode(deferred) = 8;
mode(st.leak) = 4;
mode(st.src_al) = 5;
mode(st.dry) = 6;
mode(st.sf) = 7;
nC = nC + 8; nM = nM + 2;

st.last_cmd = cmd;
st.speed = speed;
st.k = st.k + 1;

ttf = max(0, (h - c.h_service) * A) ./ max(st.qs, 0.5) * 60;     % s to service floor

o.cmd = cmd;  o.speed = speed;  o.mode = mode;
o.leak = double(st.leak);  o.src = double(st.src_al);  o.dry = double(st.dry);
o.sf = double(st.sf);  o.defer = double(deferred);  o.want = double(want);
o.h_on = hon;  o.h_off = h_off;  o.q_hat = st.qf;  o.trend = trend;  o.q_loss = q_loss;
o.ttf = ttf;  o.prefill = double(pref);
o.opsA = nA;  o.opsC = nC;  o.opsM = nM;
end
