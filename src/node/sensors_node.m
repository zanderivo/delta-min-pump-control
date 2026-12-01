function [in, ss] = sensors_node(ss, y, ex, flt, nz, S)
%SENSORS_NODE Virtual sensors: additive noise, bias, 12-bit ADC, freeze and invalid faults.
%   nz: Rx5 standard-normal draws for this tick [level qin qout src current].
%   S : sensor ranges/sigmas, noise_mult (Rx1), qout_bias (Rx1), negctrl (Rx1),
%       src_rng, src_sig, bits.
b = S.bits;
nm = S.noise_mult;
hm = quantize_adc(y.h + nz(:, 1) .* S.level_sig .* nm, S.level_rng(1), S.level_rng(2), b);
ss.frz_val(flt.frz < 0.5) = hm(flt.frz < 0.5);           % sample-and-hold of a stuck transmitter
hm(flt.frz > 0.5) = ss.frz_val(flt.frz > 0.5);
hm(flt.inv > 0.5) = 0;                                   % 4-20 mA under-range (wire break)
qo = y.served + S.negctrl .* y.leak + S.qout_bias;
in.h    = hm;
in.qin  = quantize_adc(y.qin + nz(:, 2) .* S.flow_sig .* nm, S.flow_rng(1), S.flow_rng(2), b);
in.qout = quantize_adc(qo + nz(:, 3) .* S.flow_sig .* nm, S.qout_rng(1), S.qout_rng(2), b);
in.src  = quantize_adc(ex.src + nz(:, 4) .* S.src_sig .* nm, S.src_rng(1), S.src_rng(2), b);
in.cur  = quantize_adc(y.cur + nz(:, 5) .* S.cur_sig .* nm, S.cur_rng(1), S.cur_rng(2), b);
in.valid = 1 - flt.inv;
end
