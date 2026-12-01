function run_fleet_campaign(part)
%RUN_FLEET_CAMPAIGN Layer-2 (fleet) campaign. part selects a slice so slices run in parallel processes.
%   part 'core1'/'core2' : 8 methods x FS1-FS4 x CS1 x 20 seeds (N = 25, Ts = 5 s)
%   part 'conn'          : FS2 connectivity cases CS2/CS3/CS4/CS6/CS7, Class A, periodic reporting
%   part 'adoptN'        : partial adoption, fleet size N = 10/50, Ts = 1/10 s, dt check
addpath(fullfile(fileparts(mfilename('fullpath')), '..', 'src', 'common'));
p = project_paths(); C = pump_config();
mk = @(m, fs, cs, a, N, sd, Ts, rep, dc, pl) struct('method', m, 'fs', fs, 'cs', cs, 'adopt', a, 'N', N, ...
    'seed', sd, 'Ts', Ts, 'report', rep, 'dclass', dc, 'ploss', pl);
allm = {'F0','F1','F1nB','F2','F3T1','F3T2','F3T3','F4'};
out = {};
switch part
    case {'core1', 'core2'}
        fsl = {'FS1','FS2'}; if strcmp(part, 'core2'), fsl = {'FS3','FS4'}; end
        for f = 1:2
            for g = 0:3
                runs = [];
                for sd = g*5+1:g*5+5, for m = 1:numel(allm)
                    runs = [runs, mk(allm{m}, fsl{f}, 'CS1', 1, 25, sd, 5, 'event', 'C', 0)]; %#ok<AGROW>
                end, end
                t0 = tic; r = run_fleet_batch(runs, C, struct()); out{end+1} = r.metrics; %#ok<AGROW>
                fprintf('%s seeds %d-%d: %.0f s\n', fsl{f}, g*5+1, g*5+5, toc(t0));
            end
        end
    case 'conn'
        specs = {};
        for cs = {'CS2','CS4','CS6','CS7'}, for m = {'F3T1','F3T2','F3T3'}
            specs{end+1} = {m{1}, cs{1}, 'event', 'C', 0}; end, end %#ok<AGROW>
        for pl = [0.1 0.3 0.5], for m = {'F3T2','F3T3'}, specs{end+1} = {m{1}, 'CS3', 'event', 'C', pl}; end, end %#ok<AGROW>
        specs{end+1} = {'F3T3', 'CS1', 'event', 'A', 0};
        for m = {'F3T2','F3T3'}, specs{end+1} = {m{1}, 'CS1', 'periodic', 'C', 0}; end %#ok<AGROW>
        for g = 0:3
            runs = [];
            for q = 1:numel(specs), for sd = g*5+1:g*5+5
                sp = specs{q}; runs = [runs, mk(sp{1}, 'FS2', sp{2}, 1, 25, sd, 5, sp{3}, sp{4}, sp{5})]; %#ok<AGROW>
            end, end
            t0 = tic; r = run_fleet_batch(runs, C, struct()); out{end+1} = r.metrics; %#ok<AGROW>
            fprintf('conn seeds %d-%d: %.0f s\n', g*5+1, g*5+5, toc(t0));
        end
    case 'adoptN'
        for g = 0:1
            runs = [];
            for a = [0.25 0.5 0.75], for m = {'F3T1','F3T3'}, for sd = g*10+1:g*10+10
                runs = [runs, mk(m{1}, 'FS2', 'CS1', a, 25, sd, 5, 'event', 'C', 0)]; %#ok<AGROW>
            end, end, end
            r = run_fleet_batch(runs, C, struct()); out{end+1} = r.metrics; %#ok<AGROW>
        end
        for N = [10 50]
            for g = 0:1
                runs = [];
                for m = {'F1','F2','F3T1','F3T3','F4'}, for sd = g*10+1:g*10+10
                    runs = [runs, mk(m{1}, 'FS2', 'CS1', 1, N, sd, 5, 'event', 'C', 0)]; %#ok<AGROW>
                end, end
                r = run_fleet_batch(runs, C, struct()); out{end+1} = r.metrics; %#ok<AGROW>
                fprintf('N=%d group %d done\n', N, g);
            end
        end
        for Ts = [1 10]
            runs = [];
            for m = {'F1','F3T1','F3T3'}, for sd = 1:20
                runs = [runs, mk(m{1}, 'FS2', 'CS1', 1, 25, sd, Ts, 'event', 'C', 0)]; %#ok<AGROW>
            end, end
            r = run_fleet_batch(runs, C, struct()); out{end+1} = r.metrics; %#ok<AGROW>
            fprintf('Ts=%g done\n', Ts);
        end
        % plant step convergence study (long format matching campaign_jobs FX_dt)
        runs = [];
        for sd = 1:5, for m = {'F0','F1','F2','F3T1','F3T3'}
            runs = [runs, mk(m{1}, 'FS2', 'CS1', 1, 25, sd, 5, 'event', 'C', 0)]; %#ok<AGROW>
        end, end
        cols = {'method','seed','peak_Lmin','coinc_frac','kuramoto','Plow_pct','Plow_worst_pct','starts_node_day', ...
                'src_trips_node_day','kWh_per_m3','jain_P','below_pct_worst','unmet_L_total'};
        DT = table();
        for dt = unique([0.5 0.25 C.sim.dt_fleet 0.05], 'stable')
            r = run_fleet_batch(runs, C, struct('dt', dt));
            M = r.metrics(:, cols); M.dt = repmat(dt, height(M), 1);
            DT = [DT; M]; %#ok<AGROW>
        end
        writetable(DT, fullfile(p.stats, 'dt_convergence_fleet.csv'));
end
T = vertcat(out{:});
writetable(T, fullfile(p.raw, sprintf('fleet_runs_%s.csv', part)));
end
