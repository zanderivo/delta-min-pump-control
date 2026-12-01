function T = run_unit_tests()
%RUN_UNIT_TESTS Run all unit/subsystem tests and save T00_unit_tests.csv.
addpath(fullfile(fileparts(mfilename('fullpath')), '..', 'src', 'common'));
p = project_paths();
T = run_tests();
writetable(T, fullfile(p.tables, 'T00_unit_tests.csv'));
fprintf('%d/%d tests passed\n', sum(T.pass), height(T));
end
