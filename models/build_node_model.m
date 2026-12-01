function mdlFile = build_node_model()
%BUILD_NODE_MODEL Programmatically build node_system.slx (authoritative node model).
%   Subsystems: Scenario | Plant (fault injector + tank/pump physics, dt)
%               Sensors (12-bit ADC + noise, Ts) | Processor (MCU tick, Ts)
%               Actuator (ZOH + one-step transport + contactor feedback) | Logging
%   The MATLAB Function blocks call the same functions as the batch harness.
%   Workspace variables used: SIMP (struct: P, tr, h0, S, pr, c, Ts), EXO, NOISE, DT, TS.
p = project_paths();
mdl = 'node_system';
mdlFile = fullfile(p.models, [mdl '.slx']);
if bdIsLoaded(mdl), close_system(mdl, 0); end
if isfile(mdlFile), delete(mdlFile); end
new_system(mdl);
set_param(mdl, 'SolverType', 'Fixed-step', 'Solver', 'FixedStepDiscrete', 'FixedStep', 'DT', ...
    'StopTime', 'TSTOP', 'EnableMultiTasking', 'off', 'SaveTime', 'off', 'SaveOutput', 'off', ...
    'SignalLogging', 'off', 'ReturnWorkspaceOutputs', 'on', 'SaveFormat', 'Array');

sub = {'Scenario', [30 60 150 160]; 'Plant', [230 40 370 180]; 'Sensors', [450 40 590 180]; ...
       'Processor', [670 40 810 180]; 'Actuator', [450 240 590 340]; 'Logging', [890 40 1010 180]};
for i = 1:size(sub, 1)
    b = [mdl '/' sub{i, 1}];
    add_block('simulink/Ports & Subsystems/Subsystem', b, 'Position', sub{i, 2});
    delete_line(b, 'In1/1', 'Out1/1'); delete_block([b '/In1']); delete_block([b '/Out1']);
end

%% Scenario: exogenous truth signals (demand, leak, source head, loss of prime, reset, clock, t)
s = [mdl '/Scenario'];
add_block('simulink/Sources/From Workspace', [s '/EXO'], 'VariableName', 'EXO', 'SampleTime', 'DT', ...
    'Interpolate', 'off', 'OutputAfterFinalValue', 'Holding final value', 'Position', [30 40 140 70]);
add_block('simulink/Ports & Subsystems/Out1', [s '/exo'], 'Position', [200 45 230 65]);
add_line(s, 'EXO/1', 'exo/1');

%% Plant
s = [mdl '/Plant'];
inport(s, 'exo', 1, [20 30]); inport(s, 'cmd', 2, [20 80]); inport(s, 'speed', 3, [20 130]);
mfb(s, 'PlantDynamics', [120 30 280 150], ...
    sprintf(['function y = PlantDynamics(exo, cmd, speed)\n%%#codegen\n' ...
    '%% Fault injector + tank mass balance + pump curve + motor current/power\n' ...
    'y = sl_plant(exo(1:6), cmd, speed, exo(7), SIMP.P, SIMP.tr, SIMP.h0);\n']), {'SIMP'}, 'DT');
outport(s, 'y', 1, [340 80]);
add_line(s, 'exo/1', 'PlantDynamics/1'); add_line(s, 'cmd/1', 'PlantDynamics/2');
add_line(s, 'speed/1', 'PlantDynamics/3'); add_line(s, 'PlantDynamics/1', 'y/1');

%% Sensors (sampled at Ts)
s = [mdl '/Sensors'];
inport(s, 'y', 1, [20 40]);
add_block('simulink/Signal Attributes/Rate Transition', [s '/Sample'], 'OutPortSampleTime', 'TS', ...
    'Integrity', 'on', 'Deterministic', 'on', 'Position', [80 30 120 60]);
add_block('simulink/Sources/From Workspace', [s '/NOISE'], 'VariableName', 'NOISE', 'SampleTime', 'TS', ...
    'Interpolate', 'off', 'OutputAfterFinalValue', 'Holding final value', 'Position', [60 100 160 130]);
mfb(s, 'ADC', [200 30 340 140], ...
    sprintf(['function meas = ADC(y, nz)\n%%#codegen\n' ...
    '%% Virtual sensors: noise, bias, 12-bit quantisation, freeze/invalid faults\n' ...
    'meas = sl_sensors(y, nz, SIMP.S, SIMP.h0);\n']), {'SIMP'}, 'TS');
outport(s, 'meas', 1, [400 80]);
add_line(s, 'y/1', 'Sample/1'); add_line(s, 'Sample/1', 'ADC/1'); add_line(s, 'NOISE/1', 'ADC/2');
add_line(s, 'ADC/1', 'meas/1');

%% Processor (MCU tick at Ts)
s = [mdl '/Processor'];
inport(s, 'meas', 1, [20 30]); inport(s, 'pfb', 2, [20 80]); inport(s, 'exo', 3, [20 130]);
add_block('simulink/Signal Attributes/Rate Transition', [s '/RTpfb'], 'OutPortSampleTime', 'TS', ...
    'Integrity', 'on', 'Deterministic', 'on', 'Position', [70 70 100 95]);
add_block('simulink/Signal Attributes/Rate Transition', [s '/RTexo'], 'OutPortSampleTime', 'TS', ...
    'Integrity', 'on', 'Deterministic', 'on', 'Position', [70 120 100 145]);
add_block('simulink/Signal Routing/Selector', [s '/rst'], 'InputPortWidth', '7', 'Indices', '5', 'Position', [120 115 150 135]);
add_block('simulink/Signal Routing/Selector', [s '/clk'], 'InputPortWidth', '7', 'Indices', '6', 'Position', [120 145 150 165]);
mfb(s, 'MCU', [200 20 360 180], ...
    sprintf(['function u = MCU(meas, pfb, rst, clk)\n%%#codegen\n' ...
    '%% acquire/validate -> estimate -> leak/source/dry supervision -> thresholds -> arbitration -> FSM\n' ...
    'u = sl_processor(meas, pfb, rst, clk, SIMP.pr, SIMP.c, SIMP.Ts);\n']), {'SIMP'}, 'TS');
outport(s, 'u', 1, [420 100]);
add_line(s, 'meas/1', 'MCU/1'); add_line(s, 'pfb/1', 'RTpfb/1'); add_line(s, 'RTpfb/1', 'MCU/2');
add_line(s, 'exo/1', 'RTexo/1'); add_line(s, 'RTexo/1', 'rst/1'); add_line(s, 'RTexo/1', 'clk/1');
add_line(s, 'rst/1', 'MCU/3'); add_line(s, 'clk/1', 'MCU/4'); add_line(s, 'MCU/1', 'u/1');

%% Actuator: hold command between ticks, one-step transport, contactor status feedback
s = [mdl '/Actuator'];
inport(s, 'u', 1, [20 50]);
add_block('simulink/Signal Routing/Selector', [s '/cmdsel'], 'InputPortWidth', '14', 'Indices', '[1 2]', 'Position', [70 40 100 60]);
% plain zero-order hold (single-tasking): the new command is visible at the tick instant
add_block('simulink/Signal Attributes/Rate Transition', [s '/ZOH'], 'OutPortSampleTime', 'DT', ...
    'Integrity', 'off', 'Deterministic', 'off', 'Position', [130 35 170 65]);
add_block('simulink/Discrete/Unit Delay', [s '/Contactor'], 'SampleTime', 'DT', 'InitialCondition', '[0;0]', 'Position', [200 35 240 65]);
add_block('simulink/Signal Routing/Demux', [s '/split'], 'Outputs', '2', 'Position', [270 30 275 70]);
outport(s, 'cmd', 1, [330 30]); outport(s, 'speed', 2, [330 60]); outport(s, 'pfb', 3, [330 100]);
add_line(s, 'u/1', 'cmdsel/1'); add_line(s, 'cmdsel/1', 'ZOH/1'); add_line(s, 'ZOH/1', 'Contactor/1');
add_line(s, 'Contactor/1', 'split/1'); add_line(s, 'split/1', 'cmd/1'); add_line(s, 'split/2', 'speed/1');
add_line(s, 'split/1', 'pfb/1');

%% Logging
s = [mdl '/Logging'];
inport(s, 'y', 1, [20 30]); inport(s, 'cmd', 2, [20 80]); inport(s, 'u', 3, [20 130]);
add_block('simulink/Signal Routing/Mux', [s '/mux'], 'Inputs', '2', 'Position', [80 30 85 90]);
add_block('simulink/Sinks/To Workspace', [s '/fast'], 'VariableName', 'log_fast', 'SaveFormat', 'Array', ...
    'SampleTime', 'DT', 'MaxDataPoints', 'inf', 'Position', [120 45 200 75]);
add_block('simulink/Sinks/To Workspace', [s '/tick'], 'VariableName', 'log_tick', 'SaveFormat', 'Array', ...
    'SampleTime', 'TS', 'MaxDataPoints', 'inf', 'Position', [120 115 200 145]);
add_line(s, 'y/1', 'mux/1'); add_line(s, 'cmd/1', 'mux/2'); add_line(s, 'mux/1', 'fast/1'); add_line(s, 'u/1', 'tick/1');

%% top-level wiring
L = @(a, b) add_line(mdl, a, b, 'autorouting', 'on');
L('Scenario/1', 'Plant/1'); L('Actuator/1', 'Plant/2'); L('Actuator/2', 'Plant/3');
L('Plant/1', 'Sensors/1'); L('Sensors/1', 'Processor/1'); L('Actuator/3', 'Processor/2');
L('Scenario/1', 'Processor/3'); L('Processor/1', 'Actuator/1');
L('Plant/1', 'Logging/1'); L('Actuator/1', 'Logging/2'); L('Processor/1', 'Logging/3');
annot = Simulink.Annotation([mdl '/Adaptive pump node model']);
annot.Position = [30 380];
annot.Text = sprintf(['Node model: plant integrates at DT; Sensors+Processor execute at TS (sampled MCU);\n' ...
    'Actuator holds the command (ZOH) and delays it one plant step (contactor), closing the loop.']);
save_system(mdl, mdlFile);
close_system(mdl, 0);
end

function inport(s, n, k, xy)
add_block('simulink/Ports & Subsystems/In1', [s '/' n], 'Port', num2str(k), 'Position', [xy(1) xy(2) xy(1)+30 xy(2)+14]);
end
function outport(s, n, k, xy)
add_block('simulink/Ports & Subsystems/Out1', [s '/' n], 'Port', num2str(k), 'Position', [xy(1) xy(2) xy(1)+30 xy(2)+14]);
end
function mfb(s, name, pos, code, params, ts)
b = [s '/' name];
add_block('simulink/User-Defined Functions/MATLAB Function', b, 'Position', pos);
rt = sfroot;
ch = rt.find('-isa', 'Stateflow.EMChart', 'Path', b);
ch.Script = code;
for k = 1:numel(params)
    d = ch.find('-isa', 'Stateflow.Data', 'Name', params{k});
    if isempty(d), d = Stateflow.Data(ch); d.Name = params{k}; end
    d.Scope = 'Parameter'; d.Tunable = true;
end
ch.ChartUpdate = 'DISCRETE';
ch.SampleTime = ts;
end
