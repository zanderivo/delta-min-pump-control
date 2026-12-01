function C = pump_config()
%PUMP_CONFIG Frozen parameter set (node L1 + fleet L2).
%   Every value is either taken from a cited data source (see data/PROVENANCE.md)
%   or is a labelled engineering assumption. Parameters were frozen on tuning
%   seeds 101-110 before the evaluation seeds 1-20 were run.

p = project_paths();
C.version = '1.0.0';

%% Simulation
C.sim.dt        = 0.1;          % plant integration step (s)
C.sim.dt_fleet  = 0.1;          % fleet plant step (s). The trunk-pressure/pump-flow loop is explicit
                                % (pressure from the previous step's flows), so coarse steps chatter near
                                % the availability limit: 0.5 s and 0.25 s gave biased starts and low-pressure
                                % time (step-size study, FX_dt). 0.1 s matches 0.05 s within seed spread.
C.sim.horizon   = 86400;        % evaluated horizon (s) = 24 h
C.sim.warmup    = 3600;         % discarded warm-up (s); simulation starts at clock 23:00
C.sim.t0_clock  = 23*3600;      % wall-clock time of simulation t=0 (s after midnight)
C.sim.chunk     = 3000;         % evaluator chunk (base steps)

%% Pump (D5: Pedrollo PKm 60 datasheet, 50 Hz, HS = 0 m)
pm = pump_model_fit(fullfile(p.data, 'D5_pump_curve_pkm60.csv'));
C.pump = pm;
C.pp.H0 = pm.H0; C.pp.c1 = pm.c1; C.pp.c2 = pm.c2;
C.pp.k_pipe   = 0.0015;         % discharge pipe loss coefficient m/(L/min)^2 (assumption)
C.pp.H_lift   = 7.0;            % static lift pump -> roof-tank inlet (m) (assumption, 2-storey)
C.pp.Q_cap    = 40.0;           % datasheet maximum flow (L/min)
C.pp.tau      = 2.0;            % flow build-up time constant (s) (assumption)
C.pp.V_supply = 230;            % V
C.pp.I_nom    = 2.3;            % A, datasheet absorption (single-phase)
C.pp.pf       = 0.90;           % power factor (assumption)
C.pp.P_run    = C.pp.V_supply * C.pp.I_nom * C.pp.pf;   % W electrical input (~476 W)
C.pp.dry_frac = 0.40;           % input power fraction when running without water (assumption)
C.pp.P_idle   = 3.0;            % controller + sensors standby (W) (assumption)
C.pp.vfd_eta  = 0.96;           % VFD efficiency for B2 (assumption)
C.pp.vfd_exp  = 3;              % power ~ n^3 (affinity law, optimistic for static-head systems)
Qn_ = pump_flow(1.5, 1.15, 1, C.pp);
C.pp.eta_ww = 9.81 * (Qn_ / 60) * (C.pp.H_lift + 1.15 - 1.5 + C.pp.k_pipe * Qn_^2) / C.pp.P_run;   % wire-to-water efficiency at nominal point
C.pp.E_start  = (5 - 1) * C.pp.P_run * 0.3;  % J: 5x inrush for 0.3 s (assumption) ~571 J
C.pp.E_start_sweep = [0, 1, 3];              % multipliers of E_start for sensitivity
C.pp.flow_on_thresh = 5.0;      % L/min, above which pump is considered delivering

%% Tank / building (node)
C.tank.area      = 1.0;         % m^2 (2 m3 roof tank, 2.0 m tall)
C.tank.h_overflow= 2.0;
C.tank.h0_range  = [0.9, 1.4];  % random initial level per seed (m)
C.tank.h_service = 0.60;        % service floor (m)
C.tank.h_ref     = 1.15;        % reference level for MAE/IAE (m)

%% Source / supply
% L1: source head = sump/main head profile (m). L2: main pressure head at node (m).
C.src.L1.avail_P0 = 0.20; C.src.L1.avail_Pf = 0.35;     % pressure-driven availability (m)
C.src.L1.nominal  = 1.50;
C.src.L2.avail_P0 = 0.50; C.src.L2.avail_Pf = 3.00;
C.src.L2.H_supply = 12.0;       % DMA inlet head when supply is on (m); MWSS min 7 psi = 4.9 m

%% Demand (D1). Node = small residential building (approx. 10 units).
C.dem.base_L1   = 8.0;          % mean L/min for the L1 node (assumption: ~11.5 m3/day)
C.dem.base_L2   = 6.0;          % mean L/min per fleet building (assumption)
C.dem.morning   = [7.75, 1.0, 0.90];  % [clock h, width h, amplitude] (peak shape from D1)
C.dem.evening   = [20.5, 1.3, 1.05];
C.dem.night_min = 0.25;         % fraction of mean at the 03:00 trough

%% Sensors (12-bit ADC, noise sigma)
C.sen.bits = 12;
C.sen.level_rng = [0 2];   C.sen.level_sig = 0.002;
C.sen.flow_rng  = [0 50];  C.sen.flow_sig  = 0.2;   C.sen.qout_rng = [0 80];
C.sen.src_rng_L1 = [0 2];  C.sen.src_sig_L1 = 0.002;
C.sen.src_rng_L2 = [0 20]; C.sen.src_sig_L2 = 0.02;
C.sen.cur_rng   = [0 5];   C.sen.cur_sig   = 0.02;

%% Controller (all methods share the same supervisor values)
c.dwell        = 30;      % s minimum ON and OFF dwell
c.h_on_fixed   = 0.80;    c.h_off = 1.50;  c.h_stop = 1.90;  c.h_emerg = 0.20;
c.tau_fast     = 60;      c.tau_slow = 900;      % demand filters (s)
c.trend_win    = 60;      c.trend_max = 0.5;     % s, L/min/s
c.t_look       = 60;      c.t_res = 600;  c.margin = 0.05;
c.h_on_min     = 0.65;    c.h_on_max = 1.10;  c.min_gap = 0.30;
c.band_target  = 1.10;    c.h_off_max = 1.75;   % [band tuned, T03]   % component A: reserve-shifted band (h_off follows h_on)
c.vfd_band     = 0.15;    % B2 sleep/wake band around h_ref (m)
c.hon_rate     = 0.0002;  % m/s rate limit on demand-driven h_on (component C) [tuned, T03]
c.prefill_h_on = 1.45;    c.prefill_h_off = 1.80; c.t_prefill = 2700; % component B [tuned, T03]
c.src_trend_tau= 120;     c.src_fall_rate = -0.0005; % m/s source fall detection
c.leak_win     = 300;     c.leak_on = 1.5;  c.leak_off = 0.8;
c.leak_confirm = 60;      c.leak_clear = 30;  c.leak_h_on = 0.90;
c.dry_flow     = 5.0;     c.dry_cur_frac = 0.60;  c.dry_grace = 5;  c.dry_confirm = 10;
c.src_recover  = 30;
c.stale_sec    = 30;      c.stale_min_n = 6;  c.sf_clear = 30;
c.q_high       = 15.0;    c.q_low = 3.5;   % L/min demand-mode thresholds
c.init_sec     = 60;
c.pi_kp = 2.0; c.pi_ki = 0.002; c.vfd_nmin = 0.55; c.vfd_non = 0.62;   % B2
c.defer_max    = 1800;    c.coord_floor = 0.65;   % invariant I2: deferral bounded in time and never below 0.65 m
c.h_service    = 0.60;    c.h_ref = 1.15;  c.lf_tau = 30;   % service floor, IAE reference, level filter
c.dry_retry    = 600;     % s auto-retry after a dry-run trip (all protected methods)
c.jitter_max   = 300;     % F2 random start jitter (s)
c.area_model   = 1.0;     % controller's assumed tank area (m^2)
C.ctrl = c;
C.ctrl.L1 = struct('src_dry', 0.30, 'src_restart', 0.60, 'src_warn', 0.50);
C.ctrl.L2 = struct('src_dry', 1.00, 'src_restart', 2.00, 'src_warn', 3.00);

%% Fleet (L2)
C.fleet.N          = 25;
C.fleet.spacing    = 40;       % m between buildings along the trunk
C.fleet.lateral    = 30;       % m max lateral offset
C.fleet.r_total    = 2.6e-4;   % m/(L/min)^2 total trunk resistance (assumption, calibrated
                               % so ~8 pumps keep the far end above 3 m head)
C.fleet.P_target   = 3.0;      % m, head the hub keeps at the far end
C.fleet.area_set   = [1.0, 1.5, 2.0];
C.fleet.scale_rng  = [0.7, 1.3];
C.fleet.phase_rng  = [-0.5, 0.5];   % h demand phase shift
C.fleet.q_nom_est  = 38.0;     % L/min per pump assumed by the coordinators

%% Coordination
k.T_slot     = 30;     % s, Kantian hash slot (T1)
k.T_ref      = 3600;   % s, urgency reference
k.w_rng      = [0.5, 2.0];
k.T_hub      = 10;     % s hub allocation cycle
k.grant_ttl  = 30;     % s
k.hub_to     = 60;     % s hub-loss timeout
k.peer_to    = 1500;   % s peer entry freshness (> heartbeat)
k.peer_min   = 3;      % fresh peers needed for T2
k.T_up       = 60;     % s hysteresis for moving up a tier
k.T_hb       = 900;    % s heartbeat
k.T_periodic = 10;     % s periodic reporting (H-F5 comparison)
k.urg_band   = 600;    % s urgency quantization band
C.coord = k;

%% Radio (D6)
r.freq_MHz   = 916.6;   % AS923-3 (915-918 MHz band, NTC WDN)
r.tx_dBm     = 14;      % 25 mW, below the 250 mW EIRP indoor limit
r.g_node_dBi = 2;  r.g_gw_dBi = 3;
r.PL0        = 20*log10(4*pi/(299.792458/r.freq_MHz));   % FSPL at 1 m (dB)
r.n_exp      = 3.0;     % urban path-loss exponent (assumption)
r.sigma_sh   = 6.0;     % dB log-normal shadowing
r.pen_dB     = 10;      % building penetration at node side
r.NF         = 6;       % dB receiver noise figure
r.snr_req    = [-7.5 -10 -12.5 -15 -17.5 -20];   % SF7..SF12 demod SNR (SX1276 datasheet)
r.sf_margin  = 10;      % dB margin for SF selection (ADR-like)
r.bw_star    = 125e3;   r.cr = 1; r.preamble = 8;
r.lorawan_ovh= 13;      % bytes MAC overhead
r.payload    = 12;      % bytes application payload (STATUS)
r.grant_bytes= 4 + 4;   % slot id + 25-bit bitmap padded
r.mesh_sf    = 11;  r.mesh_bw = 250e3;   % Meshtastic LongFast preset
r.mesh_ovh   = 16;      % bytes Meshtastic header (approx.)
r.mesh_hops  = 3;
r.mesh_supp  = 0.5;     % managed-flood rebroadcast suppression factor (assumption)
r.channels   = 8;       % uplink channels at the gateway
r.duty_frac  = 0.01;    % self-imposed 1 % duty cycle per node
r.I_tx = 0.120; r.I_rx = 0.010; r.V = 3.3;   % A, A, V (module typical)
C.radio = r;

%% Tariff (D3)
C.tariff_php_kwh = 15.0615;
end
