function y = quantize_adc(x, lo, hi, bits)
%QUANTIZE_ADC Clip to [lo,hi] and quantize to 2^bits-1 levels (vectorized).
levels = 2^bits - 1;
span = hi - lo;
xc = min(max(x, lo), hi);
y = lo + round((xc - lo) ./ span .* levels) ./ levels .* span;
end
