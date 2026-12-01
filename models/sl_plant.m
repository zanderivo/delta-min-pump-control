function y = sl_plant(exo, cmd, spd, t, P, tr, h0)
%SL_PLANT Simulink wrapper (Plant subsystem): fault injector + tank/pump physics, R = 1.
%   exo = [q_dem; q_leak; src; lop; reset; clock_h]
%   y   = [h; qin; served; leak; overflow; unmet; P_W; P_alt; cur; src_true; lop; frz; inv; q_dem; q_leak]
persistent ps is
if isempty(ps)
    ps = struct('h', h0, 'qin', 0);
    is = struct('fired', false, 't_on', 0);
end
[is, fa] = fault_inject(is, t, cmd, tr);
src = exo(3);
src = src - fa.src_depth .* (src - fa.lvl) .* (fa.lvl < src);
ex = struct('src', src, 'lop', max(exo(4), fa.lop), 'q_dem', exo(1), 'q_leak', exo(2));
[ps, o] = plant_node_step(ps, cmd, spd, ex, P);
y = [o.h; o.qin; o.served; o.leak; o.overflow; o.unmet; o.P_W; o.P_alt; o.cur; ...
     src; ex.lop; fa.frz; fa.inv; ex.q_dem; ex.q_leak];
end
