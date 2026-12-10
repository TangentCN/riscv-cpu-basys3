# run_tb.ps1 —— 跑测试平台，不打开波形。
#
# 用法：
#   run_tb.ps1                 # 按 sim.tcl 的默认集合跑（全部 TB / TB_RUN_LIST）
#   run_tb.ps1 -Tb <模块名>    # 只跑指定 TB
#
# 只跑仿真，失败时返回非零退出码，不启动波形窗口。
# 日志写在 sim/logs/sim.log / sim.jou（与 Simulation: Run Tests 共用）。
#
# vivado 在 source tcl 之前就会往当前工作目录落 .Xil / dfx_runtime.txt，
# config.tcl 里的 cd 管不到这批。所以这里统一从 sim/run 启动 vivado，
# 与 build 侧从 build/temp 启动是同一个处理方式。

[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [AllowEmptyString()]
    [string]$Tb = ''
)

$ErrorActionPreference = 'Stop'

$ProjectRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$SimTcl = Join-Path $PSScriptRoot 'sim.tcl'
$LogDir = Join-Path $ProjectRoot 'sim/logs'
$RunDir = Join-Path $ProjectRoot 'sim/run'

$Tb = $Tb.Trim()
if ($Tb -and $Tb -notmatch '^[A-Za-z_][A-Za-z0-9_$]*$') {
    throw "Testbench name '$Tb' does not look like a valid Verilog module identifier."
}

$vivado = Get-Command vivado -ErrorAction SilentlyContinue
if (-not $vivado) {
    throw 'vivado not found on PATH.'
}

New-Item -ItemType Directory -Force -Path $LogDir, $RunDir | Out-Null

$tb_label = if ($Tb) { $Tb } else { '<all>' }
Write-Host "[RUN] Testbench : $tb_label"
Write-Host "[RUN] Vivado    : $($vivado.Source)"
Write-Host "[RUN] Log       : $(Join-Path $LogDir 'sim.log')"

$arguments = @(
    '-mode', 'batch',
    '-source', $SimTcl,
    '-log', (Join-Path $LogDir 'sim.log'),
    '-journal', (Join-Path $LogDir 'sim.jou')
)
if ($Tb) {
    $arguments += '-tclargs'
    $arguments += $Tb
}

$previousLocation = Get-Location
$exitCode = 0
try {
    Set-Location $RunDir
    & $vivado.Source @arguments
    $exitCode = $LASTEXITCODE
}
finally {
    Set-Location $previousLocation
}

if ($exitCode -ne 0) {
    Write-Host "[RUN] Simulation failed (exit $exitCode)." -ForegroundColor Red
    exit $exitCode
}

Write-Host "[RUN] Simulation passed: $tb_label" -ForegroundColor Green
exit 0
