function [ps, y] = plant_node_step(ps, cmd, speed, ex, P)
%PLANT_NODE_STEP Physical process for R building tanks over one integration step dt.
%   ps : state  h (m), qin (L/min)                                   (Rx1)
%   cmd, speed : actuator outputs held by the ZOH                    (Rx1)
%   ex : exogenous truth  src (m suction/supply head), lop (0/1), q_dem, q_leak (L/min)
%   P  : dt, area (Rx1 true area), pump_scale (Rx1), isPI (Rx1), pp (pump struct),
%        P0, Pf (pressure-driven availability limits, m)
%   Mass balance:  A*dh/dt = (q_in - q_served - q_leak - q_overflow)/60000
%   Pump:          datasheet H-Q curve (D5) + system curve, first-order flow build-up
%   Availability:  Wagner pressure-outflow relation, q = q_pump*sqrt((Hs-P0)/(Pf-P0))
dt = P.dt;
on = cmd > 0.5;
avail = sqrt(min(max((ex.src - P.P0) ./ (P.Pf - P.P0), 0), 1));
qp = pump_flow(ex.src, ps.h, max(speed, 1e-3), P.pp) .* P.pump_scale;
q_t = qp .* avail .* on .* (ex.lop < 0.5);
ps.qin = q_t + (ps.qin - q_t) .* exp(-dt / P.pp.tau);       % exact ZOH discretisation
ps.qin = max(ps.qin, 0);
% motor current / electrical power (affinity: P ~ n^3, I ~ n^2)
wet = ps.qin > P.pp.flow_on_thresh;
fdry = wet + (~wet) .* P.pp.dry_frac;
eta = 1 - P.isPI .* (1 - P.pp.vfd_eta);
P_aff = P.pp.P_run .* speed.^P.pp.vfd_exp ./ eta .* fdry;            % affinity-law power
% conservative VFD alternative: constant wire-to-water efficiency (P ~ hydraulic power)
Hsys = P.pp.H_lift + ps.h - ex.src + P.pp.k_pipe .* ps.qin.^2;
P_cons = 9.81 .* (ps.qin / 60) .* max(Hsys, 0) ./ P.pp.eta_ww .* wet + P.pp.P_run .* speed.^2 .* P.pp.dry_frac .* (~wet);
P_W = on .* P_aff + P.pp.P_idle;
P_alt = P_W + P.isPI .* on .* (P_cons - P_aff);
cur = on .* P.pp.I_nom .* max(speed, 0.3).^2 .* fdry;
% withdrawal with finite storage
Lpm = P.area * 1000;                                          % L per m
V = ps.h .* Lpm;
want = (ex.q_dem + ex.q_leak) * (dt / 60);
have = V + ps.qin * (dt / 60);
sc = min(1, have ./ max(want, 1e-9));
served = ex.q_dem .* sc;
leak = ex.q_leak .* sc;
Vn = V + (ps.qin - served - leak) * (dt / 60);
Vmax = 2.0 * Lpm;
ovf = max(Vn - Vmax, 0);
ps.h = max(min(Vn, Vmax), 0) ./ Lpm;
% output struct assembled once (code-generation compatible)
y = struct('P_W', P_W, 'P_alt', P_alt, 'cur', cur, 'served', served, 'leak', leak, ...
    'unmet', ex.q_dem - served, 'overflow', ovf / (dt / 60), 'qin', ps.qin, 'h', ps.h);
end
