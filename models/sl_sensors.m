function meas = sl_sensors(y, nz, S, h0)
%SL_SENSORS Simulink wrapper (Sensors subsystem, sample time Ts): noise, bias, 12-bit ADC.
%   meas = [h; qin; qout; src; cur; valid]
persistent ss
if isempty(ss), ss = struct('frz_val', h0); end
yy = struct('h', y(1), 'qin', y(2), 'served', y(3), 'leak', y(4), 'cur', y(9));
ex = struct('src', y(10));
flt = struct('frz', y(12), 'inv', y(13));
[in, ss] = sensors_node(ss, yy, ex, flt, nz(:)', S);
meas = [in.h; in.qin; in.qout; in.src; in.cur; in.valid];
end
