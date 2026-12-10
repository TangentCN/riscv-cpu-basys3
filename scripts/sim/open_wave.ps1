# open_wave.ps1 —— 打开 XSim 波形窗口,显示上一次仿真跑出来的波形。
#
# 依赖 sim.tcl 的产物:xelab 编出的快照(sim/run/<TB>/xsim.dir/)和 xsim
# 写出的波形库(sim/waves/<TB>.wdb)。缺哪样就报哪样,不静默退出。
# <TB> 默认是 config.tcl 的 TB_TOP，也可以用 -Tb 指定任意单元测试。
#
# 启动前写一个临时 tcl 到 sim/temp/,交给 xsim 的 -tclbatch 执行(-tclbatch 只收
# 文件路径,不收内联字符串)。三件事:
#   1. open_wave_database 加载波形库。不加载的话窗口里只有设计元数据,一个信号
#      值都没有,看着就是个空窗口;
#   2. 清空已加载的波形列表。xsim 默认带 -autoloadwcfg,会把运行目录里上次存下的
#      波形列表自动恢复进来,不清就会每次启动再叠一组(实测重复行逐次线性增长);
#   3. add_wave * 只加 TB 顶层作用域的信号。不要改成 -recursive,它会递归进 DUT
#      实例把同名信号再加一遍(实测 -recursive 一次加 16 条,不递归加 8 条)。
#
# 关掉波形窗口后本脚本才返回。Open 模式由 select_tb.ps1 调用时，返回后继续选择
# （看过的项下移淡化，全部看过一轮后恢复）；RunAndView 模式下关闭窗口后任务结束。
#
# 用法：open_wave.ps1 [-Tb <模块名>]
#   -Tb 为空时打开 config.tcl 的 TB_TOP；指定后打开 sim/waves/<Tb>.wdb。

param(
    [string]$Tb = ''
)

$ErrorActionPreference = 'Stop'

$ScriptsRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$ProjectRoot = [System.IO.Path]::GetFullPath((Join-Path $ScriptsRoot '..'))
$ConfigPath = Join-Path $ScriptsRoot 'config.tcl'


function Resolve-ProjectPath([string]$PathText) {
    if ([System.IO.Path]::IsPathRooted($PathText)) {
        return [System.IO.Path]::GetFullPath($PathText)
    }
    return [System.IO.Path]::GetFullPath(
        (Join-Path $ProjectRoot $PathText)
    )
}

function Get-ExecutablePath([string]$ExecutableName) {
    $command = Get-Command $ExecutableName -ErrorAction Stop
    if ($command.Path) {
        return $command.Path
    }
    if ($command.Source) {
        return $command.Source
    }
    throw "Could not resolve executable path for '$ExecutableName'."
}

# 从 config.tcl 里读一条简单的 `set <Name> <Value>` 设置。
# 只认单行、值里不含空白的赋值,够覆盖 TOP / PART / TB_TOP / TB_FILE。
function Get-ConfigTclSetting([string]$ConfigPath, [string]$SettingName) {
    if (-not (Test-Path -LiteralPath $ConfigPath -PathType Leaf)) {
        throw "Config file not found: $ConfigPath"
    }
    $pattern = '^\s*set\s+' + [regex]::Escape($SettingName) + '\s+(\S+)\s*(?:#.*)?$'
    $match = Select-String -LiteralPath $ConfigPath -Pattern $pattern |
        Select-Object -First 1
    if (-not $match) {
        throw "Could not find a simple 'set $SettingName <value>' setting in: $ConfigPath"
    }
    $value = $match.Matches[0].Groups[1].Value
    if ($value.StartsWith('$')) {
        throw "Setting '$SettingName' in $ConfigPath is a Tcl expression, not a plain value; this helper cannot resolve it."
    }
    return $value
}

# 主 TB 名以 config.tcl 为准；指定 -Tb 时不需要读 TB_TOP。
if ([string]::IsNullOrWhiteSpace($Tb)) {
    $TargetTb = Get-ConfigTclSetting $ConfigPath 'TB_TOP'
}
else {
    $TargetTb = $Tb.Trim()
}

if ($TargetTb -notmatch '^[A-Za-z_][A-Za-z0-9_$]*$') {
    throw "Testbench name '$TargetTb' does not look like a valid Verilog module identifier."
}

$WaveDatabase     = Resolve-ProjectPath (Join-Path 'sim/waves' "$TargetTb.wdb")
$WaveViewerLog    = Resolve-ProjectPath (Join-Path 'sim/logs' "xsim_wave_viewer_$TargetTb.log")
$WaveViewerScript = Resolve-ProjectPath (Join-Path 'sim/temp' "open_wave_viewer_$TargetTb.tcl")
$WaveRunDirectory = Resolve-ProjectPath (Join-Path 'sim/run' $TargetTb)
$XsimDirectory    = Join-Path $WaveRunDirectory 'xsim.dir'

# 快照名不去重新推导 config.tcl 里的 "${TB_TOP}_snapshot" 公式,而是从 xsim.dir 里认:
# 每个由 xelab 生成的快照目录里都有一个 xsim_script.tcl,以此为准不会和 config.tcl 走岔。
if (-not (Test-Path -LiteralPath $XsimDirectory -PathType Container)) {
    throw "Simulation run directory not found: $XsimDirectory`nRun the 'Simulation: Run Tests' or 'Simulation: Run and View Selected Test' task first."
}

$SnapshotNames = @(
    Get-ChildItem -LiteralPath $XsimDirectory -Directory -Force |
        Where-Object {
            Test-Path -LiteralPath (Join-Path $_.FullName 'xsim_script.tcl') -PathType Leaf
        } |
        Select-Object -ExpandProperty Name
)

if ($SnapshotNames.Count -eq 0) {
    throw "No compiled snapshot found in: $XsimDirectory`nRun the 'Simulation: Run Tests' or 'Simulation: Run and View Selected Test' task first."
}
if ($SnapshotNames.Count -gt 1) {
    $Preferred = "${TargetTb}_snapshot"
    if ($SnapshotNames -contains $Preferred) {
        $SnapshotNames = @($Preferred)
    }
    else {
        throw "More than one snapshot in the run directory ($($SnapshotNames -join ', ')); cannot decide which one to open."
    }
}

$SnapshotName = $SnapshotNames[0]

if (-not (Test-Path -LiteralPath $WaveDatabase -PathType Leaf)) {
    $AvailableWaves = @(
        Get-ChildItem -LiteralPath (Resolve-ProjectPath 'sim/waves') -Filter '*.wdb' -File -Force -ErrorAction SilentlyContinue |
            Select-Object -ExpandProperty BaseName
    )
    $Hint = if ($AvailableWaves.Count -gt 0) {
        "Available: $($AvailableWaves -join ', ')"
    }
    else {
        "No .wdb files found. Run the 'Simulation: Run Tests' or 'Simulation: Run and View Selected Test' task first."
    }
    throw "Waveform database not found: $WaveDatabase`n$Hint"
}

$xsimPath = Get-ExecutablePath 'xsim'

foreach ($directory in @(
        (Split-Path -Parent $WaveViewerLog)
        (Split-Path -Parent $WaveViewerScript)
    )) {
    New-Item -ItemType Directory -Force -Path $directory | Out-Null
}

$OpenWaveCommands = @(
    "open_wave_database {$($WaveDatabase.Replace('\', '/'))}"
    'if {[llength [get_wave_configs]] > 0} {'
    '    foreach wave [get_waves *] { remove_wave $wave }'
    '}'
    'add_wave *'
)

# 无 BOM 的 UTF-8。
[System.IO.File]::WriteAllText(
    $WaveViewerScript,
    (($OpenWaveCommands -join "`n") + "`n"),
    (New-Object System.Text.UTF8Encoding($false))
)

$WaveViewerArguments = @(
    $SnapshotName
    '-gui'
    '-log', $WaveViewerLog
    '-tclbatch', $WaveViewerScript.Replace('\', '/')
)

Write-Host "`n[XSIM] Opening waveform viewer..."
Write-Host "  Executable    : $xsimPath"
Write-Host "  Snapshot      : $SnapshotName"
Write-Host "  Run directory : $WaveRunDirectory"
Write-Host "  Wave database : $WaveDatabase"
Write-Host "  Viewer log    : $WaveViewerLog"
Write-Host "  Viewer script : $WaveViewerScript"
Write-Host '  Wave window   : top-level TB signals (reset on every launch)'
Write-Host '  Close the XSim GUI when done.'

# 同步执行:任务一直等到你关掉波形窗口才结束。
$PreviousLocation = Get-Location
$xsimExitCode = 0
try {
    Set-Location $WaveRunDirectory
    & $xsimPath @WaveViewerArguments
    $xsimExitCode = $LASTEXITCODE
}
finally {
    Set-Location $PreviousLocation
}

if ($xsimExitCode -ne 0) {
    throw "XSim waveform viewer exited with code $xsimExitCode. See: $WaveViewerLog"
}

Write-Host '[XSIM] Waveform viewer closed.'
