# Full results pipeline using parallel MATLAB worker processes (no Parallel Computing Toolbox needed).
# Usage:  powershell -ExecutionPolicy Bypass -File scripts\run_all.ps1 [-Workers 6]
# Jobs are checkpointed in results/raw/ckpt; rerunning the script resumes where it stopped.
param([int]$Workers = 6)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$logs = Join-Path $here '..\results\logs'
New-Item -ItemType Directory -Force -Path $logs | Out-Null
function Run-Matlab([string]$name, [string]$cmd, [switch]$Wait) {
    $c = "try, $cmd, catch e, disp(getReport(e)), exit(1), end"
    $a = @('-batch', "`"$c`"", '-logfile', (Join-Path $logs "$name.txt"))
    if ($Wait) { Start-Process matlab -ArgumentList $a -WorkingDirectory $here -Wait -NoNewWindow }
    else { Start-Process matlab -ArgumentList $a -WorkingDirectory $here -WindowStyle Hidden -PassThru }
}
Run-Matlab 'unit_tests' 'run_unit_tests' -Wait
Run-Matlab 'build_model' "addpath('../src/common'); project_paths(); build_node_model" -Wait
# P2 tuning (tuning seeds 101-110) is run once with tune_p2; its selection is frozen in config/pump_config.m.
$p = @(); 1..$Workers | ForEach-Object { $p += Run-Matlab "worker_$_" "run_worker($_)" }
$p | Wait-Process
Run-Matlab 'collect' 'collect_checkpoints' -Wait
Run-Matlab 'finalize' 'finalize_results' -Wait
Write-Output 'MATLAB results pipeline finished. Next run python paper/build_diagrams.py, python paper/build_figures.py, and python paper/build_pdf.py.'
