function u = sl_processor(meas, pfb, rst, clk, pr, c, Ts)
%SL_PROCESSOR Simulink wrapper (Processor subsystem, sample time Ts): one controller tick.
%   u = [cmd; speed; mode; leak; src; dry; sf; defer; h_on; h_off; q_hat; q_loss; ops; prefill]
persistent st
if isempty(st), st = proc_init(1, Ts, c, 300); end
in = struct('h', meas(1), 'qin', meas(2), 'qout', meas(3), 'src', meas(4), 'cur', meas(5), ...
    'valid', meas(6), 'pfb', pfb, 'reset', rst, 'clock_h', clk);
[o, st] = processor_step(in, st, pr, c, 1);
u = [o.cmd; o.speed; o.mode; o.leak; o.src; o.dry; o.sf; o.defer; o.h_on; o.h_off; ...
     o.q_hat; o.q_loss; o.opsA + o.opsC + o.opsM; o.prefill];
end
