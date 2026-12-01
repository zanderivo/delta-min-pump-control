function [is, a] = fault_inject(is, t, pfb, tr)
%FAULT_INJECT Test-bench fault injector (truth side only; never seen by the processor).
%   Faults can be armed at time tr.arm and fire when the pump state equals tr.need
%   (1 = while running, 0 = while stopped, -1 = unconditional). tr.delay adds a
%   random phase offset relative to the processor clock.
%   tr.type: 0 none, 1 source drop, 2 loss of prime, 3 sensor freeze -> invalid
fire = ~is.fired & (tr.type > 0) & (t >= tr.arm) & ((tr.need < 0) | (abs(pfb - tr.need) < 0.5));
is.t_on(fire) = t + tr.delay(fire);
is.fired = is.fired | fire;
d = t - is.t_on;
f = is.fired & (d >= 0);
ramp = max(tr.ramp, 1);
a.src_depth = (tr.type == 1) .* f .* min(max(d ./ ramp, 0), 1) .* (1 - min(max((d - tr.dur) ./ ramp, 0), 1));
a.lop  = double((tr.type == 2) & f & (d < tr.dur));
a.frz  = double((tr.type == 3) & f & (d < tr.dur));
a.inv  = double((tr.type == 3) & f & (d >= tr.dur + tr.gap) & (d < tr.dur + tr.gap + tr.inv_dur));
a.lvl  = tr.lvl;
end
