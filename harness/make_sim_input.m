function [si, B] = make_sim_input(row, C, horizon)
%MAKE_SIM_INPUT Build a Simulink.SimulationInput for one node run (same signals as the harness).
if nargin < 3, horizon = C.sim.horizon; end
B = node_spec(row, C);
dt = C.sim.dt; Ts = row.Ts; spt = round(Ts / dt);
Nst = round((C.sim.warmup + horizon) / dt);
t = (0:Nst-1) * dt;
sg = scenario_signals(t, B.sp);
EXO = [t' - 1e-7, sg.q_dem', sg.q_leak', sg.src', sg.lop', sg.reset', sg.clock_h', t'];
rs = RandStream('mrg32k3a', 'Seed', double(B.seeds(1)) * 7919 + B.scen_idx(1));
nt = Nst / spt;
NZ = randn(rs, 5, nt);
NOISE = [((0:nt-1) * Ts)' - 1e-7, NZ'];
SIMP = struct('P', B.P, 'tr', B.tr, 'h0', B.h0, 'S', B.S, 'pr', B.pr, 'c', C.ctrl, 'Ts', Ts);
si = Simulink.SimulationInput('node_system');
si = si.setVariable('SIMP', SIMP); si = si.setVariable('EXO', EXO); si = si.setVariable('NOISE', NOISE);
si = si.setVariable('DT', dt); si = si.setVariable('TS', Ts); si = si.setVariable('TSTOP', (Nst - 1) * dt);
end
