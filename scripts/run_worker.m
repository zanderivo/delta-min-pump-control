function run_worker(wid)
%RUN_WORKER Claim and run campaign jobs until the queue is empty (crash/sleep safe).
addpath(fullfile(fileparts(mfilename('fullpath')), '..', 'src', 'common'));
p = project_paths();
ck = fullfile(p.raw, 'ckpt'); if ~isfolder(ck), mkdir(ck); end
J = campaign_jobs();
fprintf('worker %d: %d jobs in queue\n', wid, numel(J));
for i = 1:numel(J)
    f = fullfile(ck, [J(i).name '.mat']); lk = fullfile(ck, [J(i).name '.lock']);
    if isfile(f), continue; end
    [ok, ~, id] = mkdir(lk); %#ok<ASGLU>
    if ~strcmp(id, '') , continue; end          % lock already existed: another worker owns it
    t0 = tic;
    try
        out = J(i).fn(); %#ok<NASGU>
        save([f '.tmp.mat'], 'out', '-v7.3');
        movefile([f '.tmp.mat'], f);
        fprintf('[%s] worker %d done %s (%.0f s)\n', datestr(now, 'HH:MM:SS'), wid, J(i).name, toc(t0));
    catch e
        fprintf('[%s] worker %d FAILED %s: %s\n', datestr(now, 'HH:MM:SS'), wid, J(i).name, getReport(e, 'basic'));
    end
    rmdir(lk);
end
fprintf('worker %d: queue empty\n', wid);
end
