function [bytes, detail] = proc_memory(method, Ts, runsum, c, tier)
%PROC_MEMORY Static RAM footprint (bytes) of the controller state, float32 registers.
%   method 0 B0, 1 B1, 2 P2, 3 B2. tier 0..3 adds coordination state (L2).
%   Counts every persistent register of processor_step/coord functions.
if nargin < 5, tier = 0; end
w = 4;                                            % bytes per float32 / uint32
Ntr = max(2, round(c.trend_win / Ts));
Nl  = max(10, round(c.leak_win / Ts));
base = 8;                                         % k, last_cmd, don, doff, h_prev, same_cnt, mode, flags
if method == 0
    sc = base; buf = 0;
else
    sc = base + 22;                               % filters, timers, latches, Vnet, U_prev, src filters ...
    buf = Ntr + Nl * (1 + (1 - runsum));          % trend ring + U ring (+ dU ring for O(N))
end
if method == 2, sc = sc + 3; end                  % hon_rl, prefill flag, h_off active
if method == 3, sc = sc + 2; end                  % PI integrator, speed
coord = 0;
if tier >= 1, coord = coord + 3; end              % defer timer, slot id, share
if tier >= 2, coord = coord + 2 + 25 * 3; end     % peer table: id/urgency/age for N=25
if tier >= 3, coord = coord + 4 + 2; end          % grant bitmap, ttl, hub age, tier FSM timers
bytes = w * (sc + buf + coord);
detail = struct('scalars', sc, 'buffer_words', buf, 'coord_words', coord, 'Ntr', Ntr, 'Nl', Nl);
end
