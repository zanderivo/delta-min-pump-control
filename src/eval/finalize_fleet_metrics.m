function T = finalize_fleet_metrics(A, K, F, C, horizon)
%FINALIZE_FLEET_METRICS Per-run fleet, fairness, network, tier and processor metrics.
S = F.S; N = F.N; run = F.run; day = horizon / 86400; rr = C.radio; pp = C.pp;
runs = F.runs;
T = table();
T.method = string({runs.method})'; T.fs = string({runs.fs})'; T.cs = string(F.cs);
T.adopt = [runs.adopt]'; T.N = N + zeros(S, 1); T.seed = [runs.seed]'; T.Ts = F.Ts + zeros(S, 1);
T.report = string({runs.report})'; T.dclass = string({runs.dclass})'; T.ploss = [runs.ploss]';
g = @(x, fn) accumarray(run, x, [S 1], fn);
T.peak_Lmin = A.peak60; T.mean_Lmin = A.Qsum / max(A.nQ, 1); T.PAR = T.peak_Lmin ./ max(T.mean_Lmin, 1e-6);
T.coinc_frac = A.coinc ./ max(A.nstart_run, 1);
T.kuramoto = A.kur_sum / max(A.kur_n, 1);
nh = A.non_hist ./ max(sum(A.non_hist, 2), 1);
T.pumps_on_p95 = arrayfun(@(s) find(cumsum(nh(s, :)) >= 0.95, 1) - 1, (1:S)');
T.Pmin_worst_m = g(A.Pmin, @min);
ph = A.Phist ./ max(sum(A.Phist, 2), 1);
T.P_p5_m = arrayfun(@(s) (find(cumsum(ph(s, :)) >= 0.05, 1) - 1) * 0.25, (1:S)');
T.Plow_pct = 100 * g(A.Plow_s, @sum) ./ max(g(A.sup_s, @sum), 1);
adq = 1 - A.Plow_s ./ max(A.sup_s, 1);                        % per-node pressure adequacy while supply is on
T.Plow_worst_pct = 100 * g(1 - adq, @max);
T.jain_P = g(adq, @sum).^2 ./ (N * g(adq.^2, @sum));
T.srcTrip_worst_day = g(A.src_trips, @max) / day;
sf = A.served ./ max(A.dem, 1e-9);
T.served_frac_mean = g(sf, @mean); T.served_frac_worst = g(sf, @min);
T.jain = g(sf, @sum).^2 ./ (N * g(sf.^2, @sum));
T.unmet_L_total = g(A.unmet, @sum); T.unmet_L_worst = g(A.unmet, @max);
bp = 100 * A.below_s / horizon;
T.below_pct_mean = g(bp, @mean); T.below_pct_worst = g(bp, @max);
T.starts_node_day = g(A.starts, @mean) / day; T.on_h_node = g(A.on_s, @mean) / 3600;
% adopters vs non-adopters (partial adoption, H-F6)
cn = F.isCoord; gm = @(x, m) accumarray(run(m), x(m), [S 1], @mean, NaN);
T.below_coord = gm(bp, cn); T.below_greedy = gm(bp, ~cn);
T.unmet_coord = gm(A.unmet, cn); T.unmet_greedy = gm(A.unmet, ~cn);
T.Plow_coord = 100 * gm(A.Plow_s ./ max(A.sup_s, 1), cn); T.Plow_greedy = 100 * gm(A.Plow_s ./ max(A.sup_s, 1), ~cn);
T.srcTrip_coord = gm(A.src_trips, cn) / day; T.srcTrip_greedy = gm(A.src_trips, ~cn) / day;
T.n_coord = accumarray(run, double(cn), [S 1]);
Qn = pump_flow(C.src.L2.H_supply, C.ctrl.h_ref, 1, pp); e_ref = pp.P_run / (Qn / 60) / 3.6e6;
Ecorr = (A.E_J + A.starts * pp.E_start) / 3.6e6 - (A.V1 - A.V0) * e_ref;
T.E_kWh_total = g(Ecorr, @sum);
T.kWh_per_m3 = T.E_kWh_total ./ max(g(A.served, @sum) / 1000, 1e-6);
T.pumped_m3 = g(A.pumped, @sum) / 1000;
T.defer_s_node_day = g(A.defer_s, @mean) / day; T.defer_max_s = g(A.defer_max, @max);
T.viol_protect = g(A.viol, @sum); T.viol_defer = g(A.viol_defer, @sum);
T.src_trips_node_day = g(A.src_trips, @mean) / day; T.dry_trips_node_day = g(A.dry_trips, @mean) / day;
% network
co = F.isCoord;
nn = max(g(double(co), @sum), 1);
ul = K.n_tx - K.n_mesh_tx;
T.pkts_node_day = g(K.n_tx .* co, @sum) ./ nn / day;
T.air_s_node_day = g(K.air_s .* co, @sum) ./ nn / day;
T.duty_pct_max = 100 * g(K.air_s, @max) / horizon;
T.pdr_ul = g(K.n_ul_ok, @sum) ./ max(g(ul, @sum), 1);
T.pdr_dl = g(K.n_dl_ok, @sum) ./ max(g(K.n_dl, @sum), 1);
T.mesh_util_pct = 100 * K.mesh_air / horizon;
T.supp_node_day = g(K.n_supp, @sum) ./ nn / day;
rxC = co & F.tierMax >= 2 & ~F.classA;
E_rad = K.air_s * rr.I_tx * rr.V + rxC * rr.I_rx * rr.V * horizon + (~rxC & co) .* ul * 2 * rr.I_rx * rr.V;
T.radio_J_node_day = g(E_rad .* co, @sum) ./ nn / day;
T.radio_vs_pump_pct = 100 * (T.radio_J_node_day * N .* (nn / N) / 3.6e6) ./ max(T.E_kWh_total / day, 1e-9);
ts = K.tier_s ./ max(sum(K.tier_s, 2), 1);
for k = 0:3, T.(sprintf('tier%d_pct', k)) = 100 * g(ts(:, k + 1) .* co, @sum) ./ nn; end
T.tier_sw_node_day = g(K.tier_sw .* co, @sum) ./ nn / day;
T.fallback_med_s = g(K.fallback_t, @(x) median(x(~isnan(x))));
T.ops_coord_tick = g(A.cops ./ max(A.nticks, 1), @mean);
T.ops_proc_tick = g(A.pops ./ max(A.nticks, 1), @mean);
tm = zeros(S, 1); for s = 1:S, tm(s) = max(F.tierMax(run == s)); end
T.ram_B = arrayfun(@(k) proc_memory(2, F.Ts, 1, C.ctrl, max(k, 0)), tm);
end
