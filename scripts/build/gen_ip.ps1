# gen_ip.ps1 —— 调用 Vivado 运行 ip.tcl，生成 / 更新 IP 核。
#
# 用法：
#   gen_ip.ps1                                   # 按 scripts/ip_defs.tcl 生成
#   gen_ip.ps1 -List                             # 查看预置配方与已生成的 IP
#   gen_ip.ps1 -Name fifo_0 -Recipe fifo -Config "Input_Data_Width 32 Input_Depth 2048"
#   gen_ip.ps1 -Name my_ip -Vlnv xilinx.com:ip:mult_gen:12.0 -Config "PortAWidth 16 PortBWidth 16"
#   gen_ip.ps1 ... -Save                         # 生成并把定义写进 scripts/ip_defs.tcl
#   gen_ip.ps1 -DumpRecipes                      # 机器可读的配方列表
#   gen_ip.ps1 -DumpParams -Recipe fifo          # 列出该 IP 的全部 CONFIG 参数与当前值
#
# 交互式配置用 pwsh scripts/build/ip_wizard.ps1。

[CmdletBinding()]
param(
    [string]$Name,
    [string]$Recipe,
    [string]$Vlnv,
    [string]$Config,
    [switch]$List,
    [switch]$DumpRecipes,
    [switch]$DumpParams,
    [switch]$Save
)

$ErrorActionPreference = 'Stop'

$ProjectRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$LogDir = Join-Path $ProjectRoot 'build/logs'
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null

# 与 build.ps1 / pack_report.ps1 一致：vivado 在 source tcl 之前就会往当前工作
# 目录落 .Xil / dfx_runtime.txt，从 build/temp 启动可以避免污染项目根。
$WorkDir = Join-Path $ProjectRoot 'build/temp'
New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null

$vivado = Get-Command vivado -ErrorAction SilentlyContinue
if (-not $vivado) {
    throw 'vivado not found on PATH.'
}

$tclArgs = @()
if ($List)        { $tclArgs += '-List' }
if ($DumpRecipes) { $tclArgs += '-DumpRecipes' }
if ($DumpParams)  { $tclArgs += '-DumpParams' }
if ($Name)        { $tclArgs += @('-Name', $Name) }
if ($Recipe)      { $tclArgs += @('-Recipe', $Recipe) }
if ($Vlnv)        { $tclArgs += @('-Vlnv', $Vlnv) }
if ($Config)      { $tclArgs += @('-Config', $Config) }
if ($Save)        { $tclArgs += '-Save' }

$arguments = @(
    '-mode', 'batch',
    '-source', (Join-Path $PSScriptRoot 'ip.tcl'),
    '-log', (Join-Path $LogDir 'ip.log'),
    '-journal', (Join-Path $LogDir 'ip.jou')
)
if ($tclArgs.Count -gt 0) {
    $arguments += '-tclargs'
    $arguments += $tclArgs
}

$previousLocation = Get-Location
try {
    Set-Location $WorkDir
    & $vivado.Source @arguments
}
finally {
    Set-Location $previousLocation
}

if ($LASTEXITCODE -ne 0) {
    Write-Host "[IP] FAILED (exit $LASTEXITCODE). Log: $(Join-Path $LogDir 'ip.log')" -ForegroundColor Red
    exit $LASTEXITCODE
}

exit 0
