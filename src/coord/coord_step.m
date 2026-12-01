function [K, permit] = coord_step(K, F, C, t, o, in, Qtot, hub_up, truth, rs)
%COORD_STEP One coordination tick for all nodes of all runs (vectorized).
%   Universalizable (Kantian) start rule evaluated at the best available tier:
%     T3 HUB   gateway allocates starts within main capacity (urgency order), GRANT bitmap
%     T2 MESH  peers exchange urgency beacons; node starts if its urgency rank fits the free capacity
%     T1 AUTO  node infers running pumps from its own inlet pressure; slot lottery with p = w*free/N
%     T0 STANDALONE (permit always)
%   Safety is never delegated: the processor applies protection and the bounded-deferral
%   invariant (I2) after this permit.
%   o: processor outputs of the previous tick; in: measurements of this tick
%   Qtot: S x 1 DMA inlet flow (bulk meter at the gateway); hub_up: S x 1 logical
%   truth: struct with exact pend/ttf/on (used only by the oracle F4)
Ts = F.Ts; N = F.N; S = F.S; R = F.R; k = C.coord; rr = C.radio; cc = C.ctrl;
run = F.run; node = F.node;
idg = node + 1000 * double([F.runs(run).seed]');
pend = double(o.want > 0.5 | o.defer > 0.5) .* (o.cmd < 0.5);
on = double(o.cmd > 0.5);
ttf = o.ttf;
ttf(F.bad) = 0; pend(F.bad) = 1;                        % CS6: faulty node claims maximum urgency
band = floor(ttf / k.urg_band);
w = min(max(k.T_ref ./ max(ttf, 1), k.w_rng(1)), k.w_rng(2));
ops = zeros(R, 1);
% hourly duty-cycle budget
hr = floor(t / 3600); if hr ~= K.hour, K.air_h(:) = 0; K.hour = hr; end

%% 1 STATUS / BEACON transmissions (event-triggered or periodic) -------------------------
coordNode = F.isCoord & F.tierMax >= 2;
chg = (pend ~= K.last_pend) | (on ~= K.last_on) | ((band ~= K.last_band) & pend > 0.5);   % urgency only matters while pending
due = (t - K.last_tx) >= k.T_hb;
per = F.periodic & ((t - K.last_tx) >= k.T_periodic);
want_tx = coordNode & ((~F.periodic & (chg | due)) | per);
mesh_mode = coordNode & (K.tier <= 2 | F.tierMax == 2);
toa_ul = lora_toa(rr.payload + rr.lorawan_ovh, F.sf, rr.bw_star, rr.cr, rr.preamble);
toa_ms = lora_toa(rr.payload + rr.mesh_ovh, rr.mesh_sf, rr.mesh_bw, rr.cr, 16);
toa = toa_ul .* ~mesh_mode + toa_ms .* mesh_mode;
ok_budget = (K.air_h + toa) <= rr.duty_frac * 3600;
tx = want_tx & ok_budget;
K.n_supp = K.n_supp + (want_tx & ~ok_budget);
K.n_tx = K.n_tx + tx; K.air_s = K.air_s + tx .* toa; K.air_h = K.air_h + tx .* toa;
K.last_pend(tx) = pend(tx); K.last_on(tx) = on(tx); K.last_band(tx) = band(tx); K.last_tx(tx) = t;
ops = ops + coordNode .* 10;

% uplink to the gateway (star) with pure-ALOHA collisions on 8 channels
ul = tx & ~mesh_mode;
ch = randi(rs, rr.channels, R, 1); off = rand(rs, R, 1) * Ts;
okc = true(R, 1);
for s = 1:S
    ii = find(ul & run == s);
    if numel(ii) > 1
        for a = 1:numel(ii)
            for b = a+1:numel(ii)
                ia = ii(a); ib = ii(b);
                if ch(ia) == ch(ib) && abs(off(ia) - off(ib)) < max(toa(ia), toa(ib))
                    okc(ia) = false; okc(ib) = false;
                end
            end
        end
    end
end
hubr = hub_up(run);
rx_ul = ul & okc & hubr & (rand(rs, R, 1) < F.p_ul .* (1 - F.ploss));
K.n_ul_ok = K.n_ul_ok + rx_ul;
K.hub_age_tbl = K.hub_age_tbl + Ts;
for s = 1:S
    ii = find(rx_ul & run == s);
    if ~isempty(ii)
        K.hub_pend(node(ii), s) = pend(ii); K.hub_ttf(node(ii), s) = ttf(ii); K.hub_age_tbl(node(ii), s) = 0;
    end
end

% mesh beacons (managed flood)
mb = tx & mesh_mode;
K.n_mesh_tx = K.n_mesh_tx + mb;
K.peer_age = K.peer_age + Ts;
for s = 1:S
    ii = find(mb & run == s);
    if isempty(ii), continue; end
    j = node(ii);
    RE = F.reach(j, :, s) .* (1 - F.ploss(ii));
    got = rand(rs, size(RE)) < RE;                       % numel(j) x N receivers
    receivers = F.isCoord(run == s)';
    got = got & receivers;
    for a = 1:numel(j)
        g = got(a, :);
        K.peer_age(j(a), g, s) = 0; K.peer_pend(j(a), g, s) = pend(ii(a));
        K.peer_ttf(j(a), g, s) = ttf(ii(a)); K.peer_on(j(a), g, s) = on(ii(a));
    end
    % airtime on the shared mesh channel: original + suppressed rebroadcasts (hop limit)
    K.mesh_air(s) = K.mesh_air(s) + numel(j) * toa_ms * (1 + (rr.mesh_hops - 1) * rr.mesh_supp);
end

%% 2 hub allocation + GRANT broadcast --------------------------------------------------------
hubMeth = F.tierMax >= 3 & ~F.oracle;
if t >= K.hub_next
    K.hub_next = t + k.T_hub;
    for s = 1:S
        ii = find(run == s);
        if ~any(hubMeth(ii)) || ~hub_up(s), continue; end
        n_on = Qtot(s) / C.fleet.q_nom_est;                  % from the DMA bulk meter
        free = floor(F.nmax(ii(1)) - n_on);
        fresh = K.hub_age_tbl(:, s) < k.peer_to;
        cand = find(fresh & K.hub_pend(:, s) > 0.5);
        [~, oi] = sort(K.hub_ttf(cand, s) + 1e-6 * hash_u(cand, floor(t)));
        cand = cand(oi);
        g = zeros(N, 1);
        keep = (t - K.hub_grant_t(:, s)) < k.grant_ttl & K.hub_grant(:, s) > 0 & K.hub_pend(:, s) > 0.5;
        g(keep) = 1; free = free - sum(keep);
        add = cand(~keep(cand));
        g(add(1:min(max(free, 0), numel(add)))) = 1;
        K.hub_grant(:, s) = g; K.hub_grant_t(g > 0, s) = t;
        % downlink broadcast: Class C always listening; Class A only after its own uplink
        rxw = ~F.classA(ii) | ul(ii);
        dl = hubMeth(ii) & rxw & F.isCoord(ii);
        okd = dl & (rand(rs, N, 1) < F.p_ul(ii) .* (1 - F.ploss(ii)));
        K.n_dl(ii) = K.n_dl(ii) + dl; K.n_dl_ok(ii) = K.n_dl_ok(ii) + okd;
        K.grant(ii(okd)) = g(okd); K.grant_age(ii(okd)) = 0; K.hub_age(ii(okd)) = 0;
    end
end
K.grant_age = K.grant_age + Ts; K.hub_age = K.hub_age + Ts;
ops = ops + hubMeth .* 8;

%% 3 connectivity FSM (with hysteresis) --------------------------------------------------------
fresh_peers = zeros(R, 1);
for s = 1:S
    ii = find(run == s);
    fresh_peers(ii) = sum(K.peer_age(:, :, s) < k.peer_to, 1)';
end
cand_t = zeros(R, 1);
cand_t(F.tierMax >= 1 & in.valid > 0.5) = 1;
cand_t(F.tierMax >= 2 & fresh_peers >= k.peer_min) = 2;
cand_t(F.tierMax >= 3 & K.hub_age < k.hub_to) = 3;
cand_t(F.oracle) = 3;
cand_t(~F.isCoord) = 0;
upm = cand_t > K.tier;
K.up_t = (K.up_t + Ts) .* upm;
newt = K.tier;
dn = cand_t < K.tier; newt(dn) = cand_t(dn);
go = upm & K.up_t >= k.T_up; newt(go) = cand_t(go); K.up_t(go) = 0;
newt(F.oracle) = 3;
K.tier_sw = K.tier_sw + (newt ~= K.tier);
fb = isnan(K.fallback_t) & K.tier == 3 & newt < 3 & ~isnan(K.hub_down_t(run));
K.fallback_t(fb) = t - K.hub_down_t(run(fb));
K.tier = newt;
idx = sub2ind([R 4], (1:R)', K.tier + 1); K.tier_s(idx) = K.tier_s(idx) + Ts;

%% 4 permits ------------------------------------------------------------------------------------
permit = ones(R, 1);
% T3 hub grant
t3 = K.tier == 3 & ~F.oracle;
permit(t3) = K.grant(t3) > 0.5 & K.grant_age(t3) < k.grant_ttl;
% oracle: exact information, zero latency, every tick
if any(F.oracle)
    for s = 1:S
        ii = find(run == s & F.oracle);
        if isempty(ii), continue; end
        n_on = sum(truth.on(ii));
        free = floor(F.nmax(ii(1)) - n_on);
        cand = find(truth.pend(ii) > 0.5);
        [~, oi] = sort(truth.ttf(ii(cand)));
        g = zeros(numel(ii), 1); g(cand(oi(1:min(max(free, 0), numel(cand))))) = 1;
        permit(ii) = g;
    end
end
% T2 mesh: rank among fresh pending peers by urgency, against free capacity seen by peers
t2 = find(K.tier == 2);
for a = 1:numel(t2)
    i = t2(a); s = run(i); n = node(i);
    fr = K.peer_age(:, n, s) < k.peer_to;
    n_on_seen = sum(K.peer_on(fr, n, s)) + on(i);
    n_on_est = n_on_seen * N / (sum(fr) + 1);
    free = floor(F.nmax(i) - n_on_est);
    rank = sum(fr & K.peer_pend(:, n, s) > 0.5 & K.peer_ttf(:, n, s) < ttf(i));
    permit(i) = rank < free;
end
ops = ops + (K.tier == 2) .* (6 + 4 * N);
% T1 autonomous Kantian lottery from local inlet pressure
t1 = K.tier == 1;
n_on_loc = sqrt(max(C.src.L2.H_supply - in.src, 0) ./ F.kpos) / C.fleet.q_nom_est;
free_loc = max(F.nmax - n_on_loc, 0);
pstart = min(max(w .* free_loc / N, 0), 1);
slot = floor(t / k.T_slot);
lot = hash_u(idg, slot) < pstart;
permit(t1) = lot(t1);
ops = ops + t1 .* 30;
% F2 random start jitter (existing desynchronisation method)
K.pend_t = (K.pend_t + Ts) .* (pend > 0.5);
st_rise = (on > 0.5) & (K.prev_cmd < 0.5); K.nst = K.nst + st_rise; K.prev_cmd = on;
J = hash_u(idg, K.nst) * cc.jitter_max;
jt = F.jitter;
permit(jt) = K.pend_t(jt) >= J(jt);
ops = ops + jt .* 14;
permit(~F.isCoord & ~F.oracle) = 1;
K.ops = ops; K.permit = permit;
end
