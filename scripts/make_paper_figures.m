function make_paper_figures()
%MAKE_PAPER_FIGURES Generate the MATLAB-sourced figures and panels used in the paper.
%   Outputs vector PDF (and 600 dpi PNG for Fig. 4) into results/figures/:
%     - panel_s1_sensors.pdf      (left panel of Fig. 3)
%     - panel_s4_leak.pdf         (right panel of Fig. 3)
%     - fig4_s1_overlay.{pdf,png} (Fig. 4)
addpath(fullfile(fileparts(mfilename('fullpath')), '..', 'src', 'common'));
p = project_paths(); C = pump_config();
set(groot, 'defaultAxesFontName', 'Times New Roman', 'defaultTextFontName', 'Times New Roman', ...
    'defaultAxesFontSize', 8, 'defaultLegendFontSize', 7, 'defaultLineLineWidth', 0.9, ...
    'defaultAxesLineWidth', 0.6, 'defaultFigureColor', 'w', 'defaultAxesBox', 'on', ...
    'defaultAxesXGrid', 'on', 'defaultAxesYGrid', 'on', 'defaultAxesGridAlpha', 0.15, 'defaultFigureVisible', 'off');
col = struct('B0', [0.45 0.45 0.45], 'B1', [0 0.30 0.70], 'P2', [0.80 0.20 0.10], 'B2', [0.10 0.55 0.25]);
hr = @(t) (t - C.sim.warmup) / 3600;

%% Time-series traces (seed 1, Ts = 5 s) from the batch harness (identical to Simulink, T05)
mk = @(s, m) struct('scen', s, 'method', m, 'Ts', 5, 'seed', 1);
rows = [mk('S1','B0'), mk('S1','B1'), mk('S1','P2'), mk('S1','B2'), mk('S4','P2')];
key = @(s, m) find(strcmp({rows.scen}, s) & strcmp({rows.method}, m));
r = run_node_batch(rows, C, struct('log', true(numel(rows), 1)));
L = r.L; t = hr(L.t);
win = @(a, b) t >= a & t <= b;

% Fig. 3(a) panel: virtual sensor inputs vs truth (S1, P2)
f = fig(3.5, 3.2); i = key('S1', 'P2'); w = win(6, 10);
subplot(3, 1, 1); plot(t(w), L.h(i, w), 'k'); hold on; plot(t(w), L.h_meas(i, w), '.', 'MarkerSize', 3, 'Color', col.P2); ylabel('Level (m)');
legend('true h', 'sampled h_{meas} (12-bit, \sigma=2 mm)', 'Location', 'best'); title('S1 normal demand, P2, T_s = 5 s');
subplot(3, 1, 2); plot(t(w), L.qdem(i, w), 'k'); hold on; plot(t(w), L.qhat(i, w), 'Color', col.P2); ylabel('Demand (L/min)'); legend('true q_{dem}', 'MCU estimate q_{est}', 'Location', 'best');
subplot(3, 1, 3); stairs(t(w), L.qin(i, w), 'k'); hold on; stairs(t(w), L.cmd(i, w) * 40, ':', 'Color', col.P2); ylabel('Inflow (L/min)'); xlabel('Time of day (h)');
legend('q_{in}', 'pump command (x40)', 'Location', 'best');
save_pdf(f, p, 'panel_s1_sensors');

% Fig. 3(b) panel: S4 leak residual & 0.90-m leak gating
f = fig(3.5, 2.6); i = key('S4', 'P2'); w = win(4, 20);
subplot(2, 1, 1); plot(t(w), L.qloss(i, w), 'Color', col.P2); hold on; plot(t(w), L.qleak(i, w), 'k--'); yline(C.ctrl.leak_on, 'k:');
ylabel('Residual (L/min)'); legend('q_{loss} estimate (300-s balance)', 'true leak', 'threshold', 'Location', 'best'); title('S4 unmetered 3 L/min leak, P2'); xlim([4 20]);
subplot(2, 1, 2); stairs(t(w), L.leak(i, w), 'Color', col.P2); hold on; plot(t(w), L.h(i, w), 'k'); ylim([-0.1 2]); xlabel('Time of day (h)'); legend('LEAK alarm', 'level (m)', 'Location', 'best'); xlim([4 20]);
save_pdf(f, p, 'panel_s4_leak');

% Fig. 4: S1 24-h overlay of methods with P2 adaptive thresholds
f = fig(7.16, 3.4); tl = tiledlayout(f, 2, 1, 'TileSpacing', 'compact', 'Padding', 'compact');
title(tl, 'S1 normal residential demand (seed 1, T_s = 5 s)', 'FontSize', 8, 'FontWeight', 'bold', 'FontName', 'Times New Roman');
nexttile(tl); hold on;
for m = ["B0","B1","P2","B2"], i = key('S1', char(m)); plot(t, L.h(i, :), 'Color', col.(m)); end
i = key('S1', 'P2'); plot(t, L.h_on(i, :), '--', 'Color', col.P2, 'LineWidth', 0.6); plot(t, L.h_off(i, :), '--', 'Color', col.P2, 'LineWidth', 0.6);
yline(0.6, 'k:'); ylabel('Tank level (m)'); xlim([0 24]);
lg = legend('B0 (same as B1 in S1)', 'B1', 'P2', 'B2 (PI/VFD)', 'P2 h_{on}', 'P2 h_{off}', 'service floor', 'NumColumns', 4); lg.Layout.Tile = 'north';
nexttile(tl); hold on; k = 0;
for m = ["B0","B1","P2","B2"], i = key('S1', char(m)); stairs(t, L.speed(i, :) * 0.8 + k, 'Color', col.(m)); k = k + 1; end
yticks(0.4:1:3.4); yticklabels({'B0','B1','P2','B2'}); xlabel('Time of day (h)'); ylabel('Pump'); xlim([0 24]); ylim([-0.2 4]);
save_fig(f, p, 'fig4_s1_overlay');

fprintf('paper MATLAB figures written to %s\n', p.figures);
end

function f = fig(w, h)
f = figure('Units', 'inches', 'Position', [1 1 w h], 'PaperPositionMode', 'auto');
try, f.Theme = 'light'; catch, end
end

function save_pdf(f, p, name)
exportgraphics(f, fullfile(p.figures, [name '.pdf']), 'ContentType', 'vector', 'BackgroundColor', 'white');
close(f);
end

function save_fig(f, p, name)
exportgraphics(f, fullfile(p.figures, [name '.pdf']), 'ContentType', 'vector', 'BackgroundColor', 'white');
exportgraphics(f, fullfile(p.figures, [name '.png']), 'Resolution', 600, 'BackgroundColor', 'white');
close(f);
end
