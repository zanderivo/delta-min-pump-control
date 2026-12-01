function finalize_results()
%FINALIZE_RESULTS Post-processing after all campaigns: tables and MATLAB paper figures.
addpath(fullfile(fileparts(mfilename('fullpath')), '..', 'src', 'common'));
p = project_paths();
if ~isfile(fullfile(p.raw, 'node_eval_runs.csv')) && ~isfile(fullfile(p.raw, 'node_eval_runs_part1.csv'))
    error('finalize:missing', 'Missing node evaluation raw CSVs in %s', p.raw);
end
make_parameter_tables();
run_statistics();
make_paper_figures();
end
