function [T, M] = evaluate_node_trace(F, U, B, C, horizon)
%EVALUATE_NODE_TRACE Offline (vectorized) metrics from full Simulink logs of one run.
%   F: Nst x 17 plant-rate log  [h qin served leak ovf unmet P_W P_alt cur src lop frz inv q_dem q_leak pfb speed]
%   U: Ntick x 14 processor log [cmd speed mode leak src dry sf defer h_on h_off q_hat q_loss ops prefill]
%   Independent re-implementation of the online accumulators in run_node_batch.
dt = C.sim.dt; Ts = B.Ts; spt = round(Ts / dt); c = C.ctrl; warm = C.sim.warmup;
Nst = size(F, 1); kk = (0:Nst-1)'; t = kk * dt;
ev = t >= warm;
% processor outputs held at plant rate as seen by the metric step (previous tick)
jt = floor((kk - 1) / spt) + 1; jt(kk == 0) = 0;
hold = @(col) [0; U(:, col)]; 
Hl = hold(4); Hs = hold(5); Hd = hold(6);
leak_al = Hl(jt + 1); src_al = Hs(jt + 1); dry_al = Hd(jt + 1);
h = F(:, 1); pfb = F(:, 16);
M = struct(); dm = dt / 60;
M.pumped = sum(F(ev, 2)) * dm; M.served = sum(F(ev, 3)) * dm; M.leakV = sum(F(ev, 4)) * dm;
M.ovf = sum(F(ev, 5)) * dm; M.unmet = sum(F(ev, 6)) * dm;
M.E_J = sum(F(ev, 7)) * dt; M.E_alt_J = sum(F(ev, 8)) * dt;
M.on_s = sum(pfb(ev) > 0.5) * dt;
e = h - c.h_ref;
M.IAE = sum(abs(e(ev))) * dt; M.ISE = sum(e(ev).^2) * dt;
M.below_s = sum(h(ev) < c.h_service) * dt;
M.deficit_ms = sum(max(0, c.h_service - h(ev))) * dt;
M.hmin = min(h(ev)); M.hmax = max(h(ev));
pp = [0; pfb(1:end-1)];
rise = (pfb > 0.5) & (pp <= 0.5);
M.starts = sum(rise & ev); M.switches = sum((abs(pfb - pp) > 0.5) & ev);
src = F(:, 10); uns = src < B.src_dry_true; ul = F(:, 11) > 0.5; on = pfb > 0.5;
M.unsafe_src_s = sum(on & uns & ev) * dt; M.unsafe_lop_s = sum(on & ul & ev) * dt;
M.starts_unsafe = sum(rise & (uns | ul) & ev);
[M.ep_src_t, M.lat_src] = first_episode(t, on & uns & ev, on, ev);
[M.ep_lop_t, M.lat_lop] = first_episode(t, on & ul & ev, on, ev);
lk = F(:, 15) > 0;
M.healthy_s = sum(~lk & ev) * dt;
i1 = find(lk & ev, 1); if isempty(i1), M.leak_on_t = NaN; else, M.leak_on_t = t(i1); end
i2 = find(lk & ev & leak_al > 0.5, 1); if isempty(i2), M.leak_det_t = NaN; else, M.leak_det_t = t(i2); end
pl = [0; leak_al(1:end-1)]; pd = [0; dry_al(1:end-1)]; ps_ = [0; src_al(1:end-1)];
M.leak_fa = sum((leak_al > 0.5) & (pl <= 0.5) & ~lk & ev);
dr = (dry_al > 0.5) & (pd <= 0.5) & ev;
M.dry_trips = sum(dr); M.dry_false = sum(dr & ~ul & ~uns);
M.src_trips = sum((src_al > 0.5) & (ps_ <= 0.5) & ev);
M.n_eval = sum(ev);
% processor-tick metrics
tt = (0:size(U, 1)-1)' * Ts; te = tt >= warm;
M.ops_sum = sum(U(te, 13)); M.ops_peak = max(U(te, 13)); M.ticks = sum(te);
md = U(:, 3); pm = [0; md(1:end-1)];
M.mode_chg = sum((md ~= pm) & te);
M.defer_s = sum(U(te, 8)) * Ts; M.prefill_s = sum(U(te, 14)) * Ts; M.sf_s = sum(U(te, 7)) * Ts;
M.mode_ticks = accumarray(md + 1, 1, [9 1])';
M.abs_err_sum = 0; M.sq_err_sum = 0;
iv = find(ev, 1);
M.V_start = h(iv) * B.P.area * 1000; M.V_end = h(end) * B.P.area * 1000;
T = finalize_node_metrics(M, B, C, horizon);
end

function [t0, lat] = first_episode(t, cond, on, ev)
i = find(cond, 1);
if isempty(i), t0 = NaN; lat = NaN; return; end
t0 = t(i);
j = find(~on(i:end) & ev(i:end), 1);
if isempty(j), lat = NaN; else, lat = t(i + j - 1) - t0; end
end
