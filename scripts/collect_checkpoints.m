function collect_checkpoints()
%COLLECT_CHECKPOINTS Assemble job checkpoints into the raw files read by run_statistics.
addpath(fullfile(fileparts(mfilename('fullpath')), '..', 'src', 'common'));
p = project_paths(); ck = fullfile(p.raw, 'ckpt');
J = campaign_jobs(); names = {J.name};
miss = names(~cellfun(@(n) isfile(fullfile(ck, [n '.mat'])), names));
if ~isempty(miss), error('collect:missing', 'Missing %d checkpoints: %s', numel(miss), strjoin(miss, ', ')); end
ld = @(n) getfield(load(fullfile(ck, [n '.mat'])), 'out'); %#ok<GFLD>
cat_ = @(pre) vertcat_cells(cellfun(ld, names(startsWith(names, pre)), 'UniformOutput', false));
% node
EV = cat_('E_');
writetable(EV(1:floor(end/2), :), fullfile(p.raw, 'node_eval_runs_part1.csv'));
writetable(EV(floor(end/2)+1:end, :), fullfile(p.raw, 'node_eval_runs_part2.csv'));
Q = cellfun(ld, names(startsWith(names, 'Q_')), 'UniformOutput', false);
QS = vertcat_cells(cellfun(@(x) x.QS, Q, 'UniformOutput', false));
E = vertcat_cells(cellfun(@(x) x.E, Q, 'UniformOutput', false));
E.pass = E.cmd_mismatch == 0 & E.leak_mismatch == 0 & E.mode_mismatch == 0 & E.max_abs_dh_m <= 1e-6;
writetable(QS, fullfile(p.raw, 'node_qualification_simulink.csv'));
writetable(E, fullfile(p.tables, 'T05_simulink_harness_equivalence.csv'));
writetable(cat_('A_'), fullfile(p.raw, 'node_ablation_runs.csv'));
writetable(cat_('F_'), fullfile(p.raw, 'node_pareto_runs.csv'));
writetable(cat_('R_'), fullfile(p.raw, 'node_robustness_runs.csv'));
writetable(cat_('L_'), fullfile(p.raw, 'node_leak_roc_runs.csv'));
M = ld('M_accuracy');
writetable(M.DT, fullfile(p.stats, 'dt_convergence_node.csv'));
writetable(M.X, fullfile(p.stats, 'exec_time_proxy.csv'));
% fleet
FC = cat_('FC_');
writetable(FC(ismember(FC.fs, ["FS1","FS2"]), :), fullfile(p.raw, 'fleet_runs_core1.csv'));
writetable(FC(ismember(FC.fs, ["FS3","FS4"]), :), fullfile(p.raw, 'fleet_runs_core2.csv'));
writetable(cat_('FN_'), fullfile(p.raw, 'fleet_runs_conn.csv'));
writetable([cat_('FA_'); cat_('FS_'); cat_('FT_')], fullfile(p.raw, 'fleet_runs_adoptN.csv'));
writetable(ld('FX_dt'), fullfile(p.stats, 'dt_convergence_fleet.csv'));
fprintf('collected %d checkpoints\n', numel(names));
end

function T = vertcat_cells(c)
T = vertcat(c{:});
end
