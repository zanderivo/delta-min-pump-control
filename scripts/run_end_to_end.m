function run_end_to_end()
%RUN_END_TO_END Complete results pipeline in one MATLAB session (serial).
%   For faster runs, scripts/run_all.ps1 splits the campaigns over parallel MATLAB processes.
%   Order: tests -> P2 tuning (tuning seeds) -> node campaign -> fleet campaign
%          -> statistics -> parameter tables -> paper MATLAB figures
addpath(fullfile(fileparts(mfilename('fullpath')), '..', 'src', 'common'));
project_paths();
t0 = tic;
run_unit_tests();
tune_p2();                     % writes T03; selected values are frozen in config/pump_config.m
run_node_campaign('QEAFRLM');
for part = {'core1', 'core2', 'conn', 'adoptN'}, run_fleet_campaign(part{1}); end
finalize_results();
fprintf('Pipeline complete in %.1f min\n', toc(t0) / 60);
end
