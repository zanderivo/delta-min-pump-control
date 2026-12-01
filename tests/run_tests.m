function T = run_tests()
%RUN_TESTS Unit and subsystem tests. Each test returns pass/fail with a numeric detail.
%   Results are written to results/tables/T00_unit_tests.csv by run_unit_tests.
C = pump_config(); c = C.ctrl;
tests = {@t_plant_conservation, @t_plant_analytic_drain, @t_plant_ode_reference, @t_sensors_adc, ...
    @t_sensor_faults, @t_fsm_modes, @t_dwell_rate_invariance, @t_leak_residual, @t_runsum_equals_window, ...
    @t_dry_run, @t_source_latch, @t_p2_disabled_equals_b1, @t_fault_phase, @t_lora_toa, @t_aloha, ...
    @t_hash_uniform, @t_kantian_t1_probability, @t_connectivity_hysteresis};
name = strings(numel(tests), 1); pass = false(numel(tests), 1); detail = strings(numel(tests), 1);
for i = 1:numel(tests)
    name(i) = string(func2str(tests{i}));
    try
        [pass(i), d] = tests{i}(C, c);
        detail(i) = string(d);
    catch e
        pass(i) = false; detail(i) = "ERROR: " + string(e.message);
    end
    fprintf('[%s] %s: %s\n', ternary(pass(i), 'PASS', 'FAIL'), name(i), detail(i));
end
T = table(name, pass, detail);
end

function s = ternary(b, x, y), if b, s = x; else, s = y; end, end

%% ---------------------------------------------------------------------------------------------
function [ok, d] = t_plant_conservation(C, ~)
P = struct('dt', 0.1, 'area', [1; 1.5; 2], 'pump_scale', [1; 1; 1], 'isPI', [0; 0; 0], 'pp', C.pp, 'P0', 0.2, 'Pf', 0.35);
ps = struct('h', [1.0; 0.05; 1.95], 'qin', [0; 0; 0]);
V0 = ps.h .* P.area * 1000; Vin = 0; Vout = 0; Vov = 0;
for k = 1:36000
    ex = struct('src', [1.5; 1.5; 1.5], 'lop', [0; 0; 0], 'q_dem', [8; 30; 2], 'q_leak', [1; 0; 0]);
    [ps, y] = plant_node_step(ps, [1; 0; 1], [1; 1; 1], ex, P);
    Vin = Vin + y.qin * 0.1 / 60; Vout = Vout + (y.served + y.leak) * 0.1 / 60; Vov = Vov + y.overflow * 0.1 / 60;
end
err = abs(V0 + Vin - Vout - Vov - ps.h .* P.area * 1000);
ok = all(err < 1e-6) && all(ps.h >= 0) && all(ps.h <= 2) && ps.h(2) == 0 && Vov(3) > 0;
d = sprintf('max closure error %.2e L; empty tank h=%.3f; overflow %.1f L', max(err), ps.h(2), Vov(3));
end

function [ok, d] = t_plant_analytic_drain(C, ~)
P = struct('dt', 0.1, 'area', 1, 'pump_scale', 1, 'isPI', 0, 'pp', C.pp, 'P0', 0.2, 'Pf', 0.35);
ps = struct('h', 1.5, 'qin', 0); q = 10;
for k = 1:6000, [ps, ~] = plant_node_step(ps, 0, 0, struct('src', 1.5, 'lop', 0, 'q_dem', q, 'q_leak', 0), P); end
h_an = 1.5 - q * 600 / 60 / 1000;
ok = abs(ps.h - h_an) < 1e-9; d = sprintf('drain 600 s: sim %.6f m, analytic %.6f m', ps.h, h_an);
end

function [ok, d] = t_plant_ode_reference(C, ~)
% discrete plant (exact-ZOH pump lag, Euler storage, dt=0.1 s) vs ode45 of the continuous model
pp = C.pp; A = 1000; qd = 8;
f = @(t, x) [(x(2) - qd) / (A * 60); (pump_flow(1.5, x(1), 1, pp) - x(2)) / pp.tau];
[~, X] = ode45(f, [0 1800], [0.8; 0], odeset('RelTol', 1e-10, 'AbsTol', 1e-12));
P = struct('dt', 0.1, 'area', 1, 'pump_scale', 1, 'isPI', 0, 'pp', pp, 'P0', 0.2, 'Pf', 0.35);
ps = struct('h', 0.8, 'qin', 0);
for k = 1:18000, [ps, ~] = plant_node_step(ps, 1, 1, struct('src', 1.5, 'lop', 0, 'q_dem', qd, 'q_leak', 0), P); end
e = abs(ps.h - X(end, 1));
ok = e < 1e-3; d = sprintf('30-min fill: discrete %.5f m, ode45 %.5f m, error %.2e m', ps.h, X(end, 1), e);
end

function [ok, d] = t_sensors_adc(~, ~)
x = linspace(-0.5, 2.5, 20001);
y = quantize_adc(x, 0, 2, 12);
lsb = 2 / 4095;
ok = max(abs(y(x >= 0 & x <= 2) - x(x >= 0 & x <= 2))) <= lsb / 2 + 1e-12 && min(y) == 0 && max(y) == 2;
d = sprintf('LSB %.3g m, max quantisation error %.3g m, clipped to [%g, %g]', lsb, max(abs(y(x >= 0 & x <= 2) - x(x >= 0 & x <= 2))), min(y), max(y));
end

function [ok, d] = t_sensor_faults(C, ~)
row = struct('scen', 'S8', 'method', 'B1', 'Ts', 5, 'seed', 3);
r = run_node_batch(row, C, struct('log', true));
L = r.L; sfon = find(L.sf > 0.5, 1);
ok = r.metrics.sf_s > 0 && r.metrics.overflow_L == 0 && ~isempty(sfon);
rB0 = run_node_batch(struct('scen', 'S8', 'method', 'B0', 'Ts', 5, 'seed', 3), C, struct());
d = sprintf('B1 sensor-fault time %.0f s, B1 overflow %.1f L, B0 overflow %.1f L', r.metrics.sf_s, r.metrics.overflow_L, rB0.metrics.overflow_L);
ok = ok && rB0.metrics.overflow_L > 0;
end

function [ok, d] = t_fsm_modes(C, c)
% synthetic 5-s sample sequence exercising every operating mode (INIT..DEFERRED)
pr = base_pr(C, 2); st = proc_init(1, 5, c);
seen = zeros(1, 9); h = 1.0;
for k = 1:2400
    in = struct('h', 1.0, 'qin', 0, 'qout', 8, 'src', 1.5, 'cur', 0, 'pfb', st.last_cmd, 'reset', 0, 'valid', 1, 'clock_h', 12);
    permit = 1;
    if k > 400 && k <= 800, in.qout = 25; end                          % HIGH DEMAND (slow filter > 15 L/min)
    if k > 800 && k <= 1400, in.qout = 1; end                          % ENERGY SAVING (< 3.5 L/min)
    if k > 1500 && k <= 1560, in.h = 0.70; permit = 0; end             % start wanted but not permitted -> DEFERRED
    if k > 1600 && k <= 1800, in.qout = 2; h = h - 6 * 5 / 60000; in.h = h; end   % 4 L/min unexplained -> LEAK
    if k > 1900 && k <= 1960, in.src = 0.2; end                        % LOW SOURCE
    if k > 2000 && k <= 2200, in.h = 0.60; in.cur = 0.3; end           % running without flow/current -> DRY RUN
    if k > 2300 && k <= 2320, in.valid = 0; end                        % SENSOR FAULT
    in.h = in.h + 1e-4 * mod(k, 7);
    [o, st] = processor_step(in, st, pr, c, permit);
    seen(o.mode + 1) = 1;
end
ok = all(seen); d = sprintf('modes reached %s (INIT NORMAL HIGH ESAVE LEAK LOWSRC DRY SFAULT DEFER)', mat2str(seen));
end

function [ok, d] = t_dwell_rate_invariance(C, c)
okall = true; msg = '';
for Ts = [1 5 10]
    r = run_node_batch(struct('scen', 'S7', 'method', 'P2', 'Ts', Ts, 'seed', 2), C, struct('log', true, 'horizon', 21600));
    cm = r.L.cmd; tt = r.L.t;
    e = find(diff(cm) ~= 0); gaps = diff(tt(e));
    okall = okall && (isempty(gaps) || min(gaps) >= c.dwell - 10);
    msg = [msg sprintf('Ts=%g: min interval between switches %.0f s; ', Ts, min([gaps inf]))]; %#ok<AGROW>
end
ok = okall; d = msg;
end

function [ok, d] = t_leak_residual(C, c)
pr = base_pr(C, 1); st = proc_init(1, 5, c); det = NaN; h = 1.2;
for k = 1:400
    h = h - 3 * 5 / 60 / 1000;                                 % 3 L/min unmetered loss
    in = struct('h', h, 'qin', 0, 'qout', 0, 'src', 1.5, 'cur', 0, 'pfb', 0, 'reset', 0, 'valid', 1, 'clock_h', 12);
    [o, st] = processor_step(in, st, pr, c, 1);
    if isnan(det) && o.leak > 0.5, det = k * 5; end
end
ok = det <= c.leak_win + c.leak_confirm + 10 && abs(o.q_loss - 3) < 0.05;
d = sprintf('3 L/min loss detected at %.0f s (bound %d s), residual %.3f L/min', det, c.leak_win + c.leak_confirm + 10, o.q_loss);
end

function [ok, d] = t_runsum_equals_window(C, ~)
rows = struct('scen', {'S4', 'S4', 'S6', 'S6'}, 'method', 'B1', 'Ts', 5, 'seed', 4, 'runsum', {1, 0, 1, 0});
r = run_node_batch(rows, C, struct('ticklog', true));
d1 = max(abs(r.T.leak(1, :) - r.T.leak(2, :))); d2 = max(abs(r.T.leak(3, :) - r.T.leak(4, :)));
ok = d1 == 0 && d2 == 0;
d = sprintf('alarm sequence differences O(1) vs O(N): S4 %d, S6 %d; ops/tick %.0f vs %.0f', d1, d2, r.metrics.ops_mean(1), r.metrics.ops_mean(2));
end

function [ok, d] = t_dry_run(C, c)
pr = base_pr(C, 1); st = proc_init(1, 1, c); trip = NaN; h = 0.7;
for k = 1:900
    in = struct('h', h + 1e-4 * mod(k, 5), 'qin', 0, 'qout', 6, 'src', 1.5, 'cur', 0.4, 'pfb', st.last_cmd, 'reset', 0, 'valid', 1, 'clock_h', 12);
    [o, st] = processor_step(in, st, pr, c, 1);
    if isnan(trip) && o.dry > 0.5, trip = k; end
end
ok = ~isnan(trip) && trip <= c.dry_grace + c.dry_confirm + 2;
d = sprintf('dry-run trip after %d s of running (grace %d + confirm %d); auto-retry %d s', trip, c.dry_grace, c.dry_confirm, c.dry_retry);
end

function [ok, d] = t_source_latch(C, c)
pr = base_pr(C, 1); st = proc_init(1, 1, c); al = zeros(1, 400);
src = [1.5 * ones(1, 50), 0.25 * ones(1, 50), 0.45 * ones(1, 100), 0.7 * ones(1, 200)];
for k = 1:400
    in = struct('h', 1.0 + 1e-4 * mod(k, 5), 'qin', 0, 'qout', 6, 'src', src(k), 'cur', 0, 'pfb', 0, 'reset', 0, 'valid', 1, 'clock_h', 12);
    [o, st] = processor_step(in, st, pr, c, 1); al(k) = o.src;
end
clr = find(al(201:end) < 0.5, 1) + 200;
ok = al(51) == 1 && all(al(51:200) == 1) && clr - 200 >= c.src_recover && clr - 200 <= c.src_recover + 2;
d = sprintf('trip at sample 51, held through 0.45 m (below restart %.2f m), cleared %d s after restart level', c.L1.src_restart, clr - 200);
end

function [ok, d] = t_p2_disabled_equals_b1(C, ~)
rows = struct('scen', {'S2', 'S2'}, 'method', {'B1', 'P2'}, 'Ts', 5, 'seed', 5, 'useA', {[], 0}, 'useB', {[], 0}, 'useC', {[], 0}, 'gateL', {[], 0});
r = run_node_batch(rows, C, struct('ticklog', true));
dh = max(abs(r.T.h(1, :) - r.T.h(2, :))); dc = sum(r.T.cmd(1, :) ~= r.T.cmd(2, :));
ok = dh == 0 && dc == 0; d = sprintf('P2 with A,B,C,gating disabled vs B1: max |dh| %.2e m, command differences %d', dh, dc);
end

function [ok, d] = t_fault_phase(C, ~)
rows = struct('scen', {'S5', 'S5b', 'S9'}, 'method', 'B0', 'Ts', 5, 'seed', 6);
B = node_spec(rows, C);
r = run_node_batch(rows, C, struct('log', true(3, 1)));
L = r.L; okp = true; msg = '';
for i = 1:3
    if i < 3, k1 = find(L.src(i, :) < C.src.L1.nominal - 0.02, 1); else, k1 = find(L.lop(i, :) > 0.5, 1); end
    st0 = L.cmd(i, max(k1 - 1, 1));
    okp = okp && (st0 == B.tr.need(i));
    msg = [msg sprintf('%s onset t=%.0f s with pump=%d (requested %g); ', rows(i).scen, L.t(k1), st0, B.tr.need(i))]; %#ok<AGROW>
end
okp = okp && r.metrics.unsafe_src_s(1) > 0 && r.metrics.unsafe_lop_s(3) > 0;
ok = okp; d = [msg sprintf('B0 unsafe exposure S5 %.0f s, S9 %.0f s', r.metrics.unsafe_src_s(1), r.metrics.unsafe_lop_s(3))];
end

function [ok, d] = t_lora_toa(~, ~)
t7 = lora_toa(20, 7, 125e3, 1, 8); t12 = lora_toa(20, 12, 125e3, 1, 8);
ok = abs(t7 - 0.05658) < 2e-4 && abs(t12 - 1.3189) < 2e-3;
d = sprintf('ToA 20 B: SF7 %.2f ms (ref 56.58), SF12 %.1f ms (ref 1318.9)', 1e3 * t7, 1e3 * t12);
end

function [ok, d] = t_aloha(~, ~)
rs = RandStream('mrg32k3a', 'Seed', 1); T0 = 1; Tw = 2000; G = [0.1 0.25 0.5 1.0]; Sx = zeros(size(G));
for g = 1:numel(G)
    n = poissrnd(G(g) * Tw / T0); ts = sort(rand(rs, n, 1) * Tw);
    okp = true(n, 1);
    dtp = diff(ts); col = dtp < T0; okp([col; false]) = false; okp([false; col]) = false;
    Sx(g) = sum(okp) * T0 / Tw;
end
Sa = G .* exp(-2 * G);
ok = max(abs(Sx - Sa)) < 0.03;
d = sprintf('pure-ALOHA throughput sim %s vs G*exp(-2G) %s', mat2str(round(Sx, 3)), mat2str(round(Sa, 3)));
end

function [ok, d] = t_hash_uniform(~, ~)
u = hash_u(repmat((1:200)', 50, 1), kron((1:50)', ones(200, 1)));
[~, p] = kstest(u, 'CDF', makedist('Uniform'), 'Alpha', 0.01);
ok = p > 0.01 && min(u) >= 0 && max(u) < 1; d = sprintf('KS p-value %.3f (n=%d), mean %.3f', p, numel(u), mean(u));
end

function [ok, d] = t_kantian_t1_probability(~, ~)
pst = 0.2; n = 20000; u = hash_u(17 + zeros(n, 1), (1:n)');
f = mean(u < pst); ok = abs(f - pst) < 0.01; d = sprintf('slot lottery acceptance %.4f vs target %.2f', f, pst);
end

function [ok, d] = t_connectivity_hysteresis(C, ~)
% gateway flickers on/off every 20 s (shorter than the 60 s hub timeout): no tier flapping expected
runs = struct('method', 'F3T3', 'fs', 'FS1', 'cs', 'CS7f', 'adopt', 1, 'N', 10, 'seed', 1, 'Ts', 5, 'report', 'event', 'dclass', 'C', 'ploss', 0);
r = run_fleet_batch(runs, C, struct('horizon', 6 * 3600));
m = r.metrics; sw = m.tier_sw_node_day * 6 / 24;
ok = m.viol_protect == 0 && m.viol_defer == 0 && sw <= 3 && m.tier3_pct > 95;
d = sprintf('20-s gateway flicker over 6 h: %.2f tier switches per node (start-up only), %.1f %% time at T3, violations %d/%d', sw, m.tier3_pct, m.viol_protect, m.viol_defer);
end

function pr = base_pr(C, m)
B = node_spec(struct('scen', 'S1', 'method', 'B1', 'Ts', 1, 'seed', 1), C);
pr = B.pr; pr.method = m;
end
