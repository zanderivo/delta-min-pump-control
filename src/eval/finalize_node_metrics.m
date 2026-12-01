function T = finalize_node_metrics(M, B, C, horizon)
%FINALIZE_NODE_METRICS Convert online accumulators into the per-run metric table.
R = B.R; rows = B.rows; Ts = B.Ts; c = C.ctrl; pp = C.pp;
day = horizon / 86400; hrs = horizon / 3600;
Qn = pump_flow(C.src.L1.nominal, c.h_ref, 1, pp);          % nominal operating point (L/min)
e_ref = pp.P_run / (Qn / 60) / 3.6e6;                       % kWh per litre pumped at nominal
T = table();
T.scen = string({rows.scen})'; T.method = string({rows.method})'; T.Ts = Ts + zeros(R, 1);
T.seed = B.seeds;
vf = {'useA','useB','useC','gateL','runsum','hon_fix','hoff_fix','area_true','pump_scale','band','tpref','honrate','noise_mult','leak_on','leak_rate'};
for k = 1:numel(vf), T.(vf{k}) = reshape([rows.(vf{k})], [], 1); end
T.starts = M.starts;  T.starts_day = M.starts / day;  T.switch_per_h = M.switches / hrs;
T.on_h = M.on_s / 3600;  T.duty_pct = 100 * M.on_s / horizon;
T.pumped_L = M.pumped; T.served_L = M.served; T.leak_L = M.leakV; T.overflow_L = M.ovf; T.unmet_L = M.unmet;
dV = M.V_end - M.V_start;
T.V_start_L = M.V_start; T.V_end_L = M.V_end;
T.mass_err_L = M.pumped - M.served - M.leakV - M.ovf - dV;
T.mass_err_pct = 100 * abs(T.mass_err_L) ./ max(M.pumped, 1);
E0 = M.E_J / 3.6e6;
T.E_run_kWh = E0;
for s = 1:numel(pp.E_start_sweep)
    Es = E0 + M.starts * pp.E_start * pp.E_start_sweep(s) / 3.6e6;
    T.(sprintf('E_s%d_kWh', pp.E_start_sweep(s))) = Es;
    T.(sprintf('Ecorr_s%d_kWh', pp.E_start_sweep(s))) = Es - dV * e_ref;
end
T.Ecorr_kWh = T.Ecorr_s1_kWh;
T.Ecorr_cons_kWh = (M.E_alt_J + M.starts * pp.E_start) / 3.6e6 - dV * e_ref;   % B2 with constant wire-to-water efficiency
T.kWh_per_m3 = T.Ecorr_kWh ./ max(M.served / 1000, 1e-6);
T.cost_php = T.Ecorr_kWh * C.tariff_php_kwh;
T.IAE_mh = M.IAE / 3600;  T.ISE_m2h = M.ISE / 3600;
T.MAE_m = M.IAE / horizon;  T.RMSE_m = sqrt(M.ISE / horizon);
T.h_min = M.hmin; T.h_max = M.hmax;
T.below_pct = 100 * M.below_s / horizon;  T.deficit_mh = M.deficit_ms / 3600;
T.leak_detected = double(~isnan(M.leak_det_t));
T.leak_delay_s = M.leak_det_t - M.leak_on_t;
T.leak_fa = M.leak_fa;  T.leak_fa_24h = M.leak_fa ./ max(M.healthy_s / 86400, 1e-6);
T.unsafe_src_s = M.unsafe_src_s; T.unsafe_lop_s = M.unsafe_lop_s; T.starts_unsafe = M.starts_unsafe;
T.lat_src_s = M.lat_src; T.lat_lop_s = M.lat_lop;
T.dry_trips = M.dry_trips; T.dry_false = M.dry_false; T.src_trips = M.src_trips;
T.ops_mean = M.ops_sum ./ max(M.ticks, 1); T.ops_peak = M.ops_peak; T.ops_per_s = T.ops_mean / Ts;
mem = zeros(R, 1);
for r = 1:R, mem(r) = proc_memory(B.pr.method(r), Ts, B.pr.runsum(r), c); end
T.ram_B = mem;
T.mode_chg_h = M.mode_chg / hrs;  T.defer_s = M.defer_s; T.prefill_s = M.prefill_s; T.sf_s = M.sf_s;
mn = {'INIT','NORMAL','HIGH','ESAVE','LEAK','LOWSRC','DRY','SFAULT','DEFER'};
occ = M.mode_ticks ./ max(sum(M.mode_ticks, 2), 1) * 100;
for k = 1:9, T.(['pct_' mn{k}]) = occ(:, k); end
T.modes_seen = sum(M.mode_ticks > 0, 2);
end
