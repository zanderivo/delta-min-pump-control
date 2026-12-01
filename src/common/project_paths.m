function p = project_paths()
%PROJECT_PATHS Project-local folders and MATLAB path setup.
here = fileparts(mfilename('fullpath'));          % .../src/common
root = fileparts(fileparts(here));                % repo root
p.root      = root;
p.config    = fullfile(root, 'config');
p.data      = fullfile(root, 'data');
p.src       = fullfile(root, 'src');
p.models    = fullfile(root, 'models');
p.harness   = fullfile(root, 'harness');
p.tests     = fullfile(root, 'tests');
p.scripts   = fullfile(root, 'scripts');
p.generated = fullfile(root, 'generated');
p.raw       = fullfile(root, 'results', 'raw');
p.tables    = fullfile(root, 'results', 'tables');
p.figures   = fullfile(root, 'results', 'figures');
p.stats     = fullfile(root, 'results', 'stats');
p.logs      = fullfile(root, 'results', 'logs');
f = {p.raw, p.tables, p.figures, p.stats, p.logs, p.generated};
for k = 1:numel(f), if ~isfolder(f{k}), mkdir(f{k}); end, end
addpath(p.config, p.harness, p.tests, p.scripts, p.models);
addpath(genpath(p.src));
try
    Simulink.fileGenControl('set', 'CacheFolder', fullfile(p.generated, 'slprj_cache'), ...
        'CodeGenFolder', fullfile(p.generated, 'slprj_codegen'), 'createDir', true);
catch
end
end
