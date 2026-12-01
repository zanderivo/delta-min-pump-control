function sg = scenario_signals(t, sp)
%SCENARIO_SIGNALS Exogenous truth signals for R runs at times t (vectorized, codegen-safe).
%   t  : 1xM simulation times (s); sp: struct of Rx1 / RxE parameter arrays
%   (built by scenario_spec). Returns RxM arrays:
%   q_dem (L/min), q_leak (L/min), src (m head; L1 only), lop (0/1), valid (0/1),
%   freeze (0/1), reset (0/1), Hsup (m supply head; L2 only), clock_h.
R = size(sp.base, 1);
M = numel(t);
T = repmat(t(:)', R, 1);
clk = mod(sp.clock0 + T, 86400) / 3600;                     % clock hour
sg.clock_h = clk;

% ---- demand ----------------------------------------------------------------
hh = mod(clk + repmat(sp.phase_h, 1, M), 24);
raw = sp.night_min + 0.30 .* plat(hh) ...
    + sp.m_amp .* exp(-0.5 .* (circd(hh, sp.m_c) ./ sp.m_w).^2) ...
    + sp.e_amp .* exp(-0.5 .* (circd(hh, sp.e_c) ./ sp.e_w).^2);
q = repmat(sp.base .* sp.scale .* sp.lowfac ./ sp.dnorm, 1, M) .* raw;
q = q + repmat(sp.step_amp, 1, M) .* inwin(T, sp.step_t0, sp.step_t1);
% rapid repeated demand changes (square wave) replaces demand inside window
rw = inwin(T, sp.rapid_t0, sp.rapid_t1) & repmat(sp.rapid > 0.5, 1, M);
ph = mod(floor((T - repmat(sp.rapid_t0, 1, M)) ./ repmat(sp.rapid_per, 1, M)), 2);
qr = repmat(sp.rapid_lo, 1, M) .* (ph == 0) + repmat(sp.rapid_hi, 1, M) .* (ph == 1);
q(rw) = qr(rw);
% small deterministic variation (S6)
for j = 1:3
    q = q + repmat(sp.micro_amp / 3, 1, M) .* sin(2*pi*T ./ (420*j + 60) + repmat(sp.micro_ph(:, j), 1, M));
end
sg.q_dem = max(q, 0.2);

% ---- leak ------------------------------------------------------------------
sg.q_leak = repmat(sp.leak_rate, 1, M) .* inwin(T, sp.leak_t0, sp.leak_t1);

% ---- source head (L1) ------------------------------------------------------
src = repmat(sp.src_nom, 1, M);
E = size(sp.srcE_t0, 2);
for e = 1:E
    f = ramp_win(T, sp.srcE_t0(:, e), sp.srcE_t1(:, e), sp.src_ramp);      % 0..1 depth
    lvl = repmat(sp.srcE_lvl(:, e), 1, M);
    src = src - f .* (src - lvl) .* (lvl < src);
end
% intermittent supply schedule (daily window off_h -> on_h)
iws = repmat(sp.iws > 0.5, 1, M);
fo = iws_factor(clk, sp.iws_off_h, sp.iws_on_h, sp.iws_ramp);             % 1 = supply on
src(iws) = src(iws) .* fo(iws);
% chatter around the trip level (C4)
cw = inwin(T, sp.chat_t0, sp.chat_t1);
cph = mod(floor((T - repmat(sp.chat_t0, 1, M)) ./ repmat(sp.chat_per, 1, M)), 2);
cv = repmat(sp.chat_lo, 1, M) .* (cph == 0) + repmat(sp.chat_hi, 1, M) .* (cph == 1);
src(cw) = cv(cw);
sg.src = max(src, 0);

% ---- supply head (L2) --------------------------------------------------------
H = repmat(sp.H_sup, 1, M);
H(iws) = H(iws) .* fo(iws);
H = H .* (1 - inwin(T, sp.out_t0, sp.out_t1));
sg.Hsup = H;

% ---- loss of prime, sensor faults, reset ------------------------------------
lop = false(R, M); rst = false(R, M);
for e = 1:size(sp.lopE_t0, 2)
    lop = lop | inwin(T, sp.lopE_t0(:, e), sp.lopE_t1(:, e));
    tr = sp.lopE_t1(:, e) + sp.rst_delay;
    rst = rst | inwin(T, tr, tr + 10);
end
sg.lop = double(lop);
sg.reset = double(rst);
sg.freeze = double(inwin(T, sp.frz_t0, sp.frz_t1));
sg.valid = double(~inwin(T, sp.inv_t0, sp.inv_t1));
end

% ============================================================================
function m = inwin(T, a, b)
M = size(T, 2);
m = (T >= repmat(a, 1, M)) & (T < repmat(b, 1, M));
end

function f = ramp_win(T, a, b, rmp)
% trapezoid 0->1 over rmp seconds after a, 1->0 over rmp seconds after b
M = size(T, 2);
A = repmat(a, 1, M); B = repmat(b, 1, M); Rr = repmat(rmp, 1, M);
f = min(max((T - A) ./ Rr, 0), 1) .* (1 - min(max((T - B) ./ Rr, 0), 1));
end

function fo = iws_factor(clk, off_h, on_h, rmp_s)
% 1 when supply on, 0 when off; linear ramps of rmp_s at both edges.
M = size(clk, 2);
OFF = repmat(off_h, 1, M); ON = repmat(on_h, 1, M); Rh = repmat(rmp_s / 3600, 1, M);
d_off = mod(clk - OFF, 24);                 % hours since off time
len = mod(ON - OFF, 24);                    % off-window length (h)
down = min(d_off ./ Rh, 1);                 % ramp down after off time
up = min(max((d_off - len) ./ Rh, 0), 1);   % ramp up after on time
inside = d_off < len;
fo = ones(size(clk));
fo(inside) = 1 - down(inside);
after = ~inside & (d_off < len + Rh);
fo(after) = up(after);
end

function p = plat(h)
p = 1 ./ (1 + exp(-(h - 6.5) / 0.4)) .* (1 - 1 ./ (1 + exp(-(h - 22.5) / 0.4)));
end

function d = circd(h, c)
d = mod(h - c + 12, 24) - 12;
end
