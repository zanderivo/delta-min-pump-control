# Reproduction Guide

Requirements:
- MATLAB R2026a (or compatible) with Simulink and the Statistics and Machine Learning Toolbox, plus a C compiler for MATLAB Function blocks (MSVC 2022 was used). The Parallel Computing Toolbox is not needed.
- Python 3.10+ with `matplotlib`, `numpy`, `pymupdf`, and `pillow`.
- LaTeX (`tectonic` or `pdflatex` + `bibtex`) for compiling the TikZ diagrams (Fig. 1, Fig. 2) and `paper/paper.pdf`.

## Quick reproduction of all paper figures and PDF (from precomputed tables)
```powershell
matlab -batch "addpath('src/common'); project_paths(); make_paper_figures()"
python paper/build_diagrams.py
python paper/build_figures.py
python paper/build_pdf.py
```
This regenerates the MATLAB trace figures (`results/figures/`), builds all 6 figures (`paper/figures/`), and compiles `paper/paper.pdf`.

## Full simulation pipeline (parallel MATLAB processes, ~1.5 h on 6 cores)
```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_all.ps1
python paper/build_diagrams.py
python paper/build_figures.py
python paper/build_pdf.py
```

## Single MATLAB session (serial, several hours)
```matlab
cd scripts
run_end_to_end
```

## Individual steps
```matlab
addpath('src/common'); project_paths();
run_unit_tests                 % T00
tune_p2                        % T03 (tuning seeds 101-110 only)
build_node_model               % models/node_system.slx
run_node_campaign('Q')         % Simulink qualification + equivalence (T05)
run_node_campaign('E', 1)      % evaluation, scenarios 1-8 (or 2 for 9-16; 0 for all)
run_node_campaign('ARFLM')     % ablation, robustness, Pareto, leak ROC, accuracy
run_fleet_campaign('core1')    % also 'core2', 'conn', 'adoptN'
finalize_results               % tables (T01-T40) and MATLAB paper figures
```

## Opening the Simulink model interactively
Open `models/node_system.slx` after running `make_sim_input` for a case (it defines `SIMP`, `EXO`, `NOISE`, `DT`, `TS`, `TSTOP`):
```matlab
addpath('src/common'); project_paths();
C = pump_config(); [si, B] = make_sim_input(struct('scen','S4','method','P2','Ts',5,'seed',1), C);
for k = 1:numel(si.Variables), assignin('base', si.Variables(k).Name, si.Variables(k).Value); end
open_system('node_system'); sim('node_system');
```
