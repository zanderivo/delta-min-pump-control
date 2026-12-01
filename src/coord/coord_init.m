function K = coord_init(F)
%COORD_INIT Coordination-layer state (per node, per run, peer tables).
R = F.R; N = F.N; S = F.S; z = zeros(R, 1);
K.tier = double(F.tierMax > 0) .* 0;      % start standalone; tiers are earned
K.up_t = z; K.hub_age = z + 1e9; K.grant = z; K.grant_age = z + 1e9;
K.peer_age = 1e9 * ones(N, N, S);         % age(j,i): time since node i last heard node j
K.peer_pend = zeros(N, N, S); K.peer_ttf = 1e9 * ones(N, N, S); K.peer_on = zeros(N, N, S);
K.hub_pend = zeros(N, S); K.hub_ttf = 1e9 * ones(N, S); K.hub_age_tbl = 1e9 * ones(N, S);
K.hub_grant = zeros(N, S); K.hub_grant_t = -1e9 * ones(N, S); K.hub_next = 0;
K.last_pend = z - 1; K.last_on = z - 1; K.last_band = z - 1; K.last_tx = z - 1e9;
K.air_h = z; K.hour = 0;
K.pend_t = z; K.nst = z; K.prev_cmd = z; K.permit = ones(R, 1);
% counters
K.n_tx = z; K.n_supp = z; K.air_s = z; K.n_ul_ok = z; K.n_dl = z; K.n_dl_ok = z;
K.n_mesh_tx = z; K.mesh_air = zeros(S, 1); K.ops = z; K.tier_s = zeros(R, 4); K.tier_sw = z;
K.fallback_t = nan(R, 1); K.hub_down_t = nan(S, 1);
end
