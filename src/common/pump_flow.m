function Q = pump_flow(Hs, h_tank, n, pp)
%PUMP_FLOW Operating-point flow (L/min) of the booster pump, vectorized.
%   Pump curve with affinity scaling:  Hp(Q,n) = H0*n^2 - c1*n*Q - c2*Q^2
%   System curve:                      Hsys(Q) = H_lift + h_tank - Hs + k_pipe*Q^2
%   Hs = suction-side head (m): sump level relative to pump inlet (L1) or main
%   pressure head at the node (L2). Solved in closed form (positive root).
%   Codegen-compatible (used inside a Simulink MATLAB Function block).
a = pp.k_pipe + pp.c2;
b = pp.c1 .* n;
c = pp.H_lift + h_tank - Hs - pp.H0 .* n.^2;
disc = b.^2 - 4 .* a .* c;
Q = (-b + sqrt(max(disc, 0))) ./ (2 .* a);
Q = min(max(Q, 0), pp.Q_cap);
Q(disc < 0) = 0;
end
