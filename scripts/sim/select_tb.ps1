# select_tb.ps1 —— 从 src/testbench 自动发现测试平台，用终端菜单选择。
#
# 用法：
#   select_tb.ps1 -Action Run          # 选择后只跑该 TB
#   select_tb.ps1 -Action RunAndView   # 选择后跑该 TB，随后打开波形
#   select_tb.ps1 -Action Open         # 查看波形（默认）
#
# Open 模式记住本次看过的 TB：看过的项移到列表底部并淡化，仍可再次选择；
# 关闭波形窗口后回到菜单；全部看过一轮后恢复原样；只有 Exit（或 Esc）退出。
# RunAndView 跑完打开一次波形，关闭窗口后任务结束。
#
# 发现规则与 sim.tcl 保持一致：
#   - src/testbench 顶层每个 .v/.sv 是一个 TB，文件名（去扩展名）即模块名；
#   - TB_FILE 对应的文件映射为 TB_TOP；
#   - TB_EXCLUDE 排除辅助文件，TB_NAME_OVERRIDES 覆盖文件名到模块名的映射。
#
# 菜单支持 ↑/↓ + Enter，Esc 取消；只有一个候选时直接使用。
# 如果标准输入被重定向（非交互环境），回退为输入编号。

[CmdletBinding()]
param(
    [ValidateSet('Run', 'RunAndView', 'Open')]
    [string]$Action = 'Open'
)

$ErrorActionPreference = 'Stop'

$ScriptsRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$ProjectRoot = [System.IO.Path]::GetFullPath((Join-Path $ScriptsRoot '..'))
$ConfigPath = Join-Path $ScriptsRoot 'config.tcl'
$TestbenchDir = Join-Path $ProjectRoot 'src/testbench'

# 终端菜单与 build.ps1 共用同一套样式和行为。
$MenuLib = Join-Path $ScriptsRoot 'lib/terminal_menu.ps1'
if (-not (Test-Path -LiteralPath $MenuLib -PathType Leaf)) {
    throw "Shared menu script not found: $MenuLib (scripts/lib/terminal_menu.ps1 must be tracked in git)."
}
. $MenuLib


function Get-ConfigTclRawSetting([string]$SettingName) {
    if (-not (Test-Path -LiteralPath $ConfigPath -PathType Leaf)) {
        throw "Config file not found: $ConfigPath"
    }
    $pattern = '^\s*set\s+' + [regex]::Escape($SettingName) + '\s+(\S+)\s*(?:#.*)?$'
    $match = Select-String -LiteralPath $ConfigPath -Pattern $pattern |
        Select-Object -First 1
    if (-not $match) {
        throw "Could not find a simple 'set $SettingName <value>' setting in: $ConfigPath"
    }
    return $match.Matches[0].Groups[1].Value
}

function Get-ConfigTclPlainSetting([string]$SettingName) {
    $value = Get-ConfigTclRawSetting $SettingName
    if ($value.StartsWith('$')) {
        throw "Setting '$SettingName' in $ConfigPath is a Tcl expression, not a plain value; this helper cannot resolve it."
    }
    return $value
}

# 解析 `set NAME {a b c}`；空花括号返回空数组。
function Get-ConfigTclBraceList([string]$SettingName) {
    $pattern = '^\s*set\s+' + [regex]::Escape($SettingName) + '\s+\{(.*?)\}\s*(?:#.*)?$'
    $match = Select-String -LiteralPath $ConfigPath -Pattern $pattern |
        Select-Object -First 1
    if (-not $match) {
        return @()
    }
    $text = $match.Matches[0].Groups[1].Value.Trim()
    if ([string]::IsNullOrWhiteSpace($text)) {
        return @()
    }
    return @($text -split '\s+' | Where-Object { $_ })
}

# 解析 `set NAME [dict create k1 v1 k2 v2]`；空 dict 返回空哈希表。
function Get-ConfigTclDict([string]$SettingName) {
    $map = @{}
    $pattern = '^\s*set\s+' + [regex]::Escape($SettingName) + '\s+\[dict\s+create\s*(.*?)\]\s*(?:#.*)?$'
    $match = Select-String -LiteralPath $ConfigPath -Pattern $pattern |
        Select-Object -First 1
    if (-not $match) {
        return $map
    }
    $text = $match.Matches[0].Groups[1].Value.Trim()
    if ([string]::IsNullOrWhiteSpace($text)) {
        return $map
    }
    $tokens = @($text -split '\s+' | Where-Object { $_ })
    if ($tokens.Count % 2 -ne 0) {
        throw "Setting '$SettingName' in $ConfigPath has an odd number of dict entries: $text"
    }
    for ($i = 0; $i -lt $tokens.Count; $i += 2) {
        $map[$tokens[$i]] = $tokens[$i + 1]
    }
    return $map
}

# ===== 1. 读取配置 =====

$TbTop = Get-ConfigTclPlainSetting 'TB_TOP'
$Exclude = @(Get-ConfigTclBraceList 'TB_EXCLUDE')
$Overrides = Get-ConfigTclDict 'TB_NAME_OVERRIDES'

# TB_FILE 可能是 Tcl 表达式（如 $TESTBENCH_DIR/tb_top.sv），只取末尾的文件名。
$TbFileValue = Get-ConfigTclRawSetting 'TB_FILE'
$TbFileName = if ($TbFileValue -match '([^\\/\s]+\.(?:sv|v))$') {
    $Matches[1]
}
else {
    $null
}

if ($TbTop -notmatch '^[A-Za-z_][A-Za-z0-9_$]*$') {
    throw "TB_TOP '$TbTop' does not look like a valid Verilog module identifier."
}
if (-not (Test-Path -LiteralPath $TestbenchDir -PathType Container)) {
    throw "Testbench directory not found: $TestbenchDir"
}


# ===== 2. 发现测试平台 =====

$entries = @()
foreach ($file in (Get-ChildItem -LiteralPath $TestbenchDir -File |
            Where-Object { $_.Extension -in @('.v', '.sv') } |
            Sort-Object Name)) {
    $root = $file.BaseName

    if ($Exclude -contains $root) {
        continue
    }

    $module = if ($TbFileName -and $file.Name -ieq $TbFileName) {
        $TbTop
    }
    elseif ($Overrides.ContainsKey($root)) {
        $Overrides[$root]
    }
    else {
        $root
    }

    $entries += [pscustomobject]@{
        Module = $module
        File   = $file.FullName
    }
}

# TB_FILE 不在 src/testbench 顶层时，把它补进来（与 sim.tcl 的行为一致）。
if ($TbFileName -and -not ($entries | Where-Object { $_.Module -eq $TbTop })) {
    $entries += [pscustomobject]@{
        Module = $TbTop
        File   = $TbFileName
    }
}

if ($entries.Count -eq 0) {
    throw "No testbench found in $TestbenchDir"
}

$duplicates = $entries |
    Group-Object Module |
    Where-Object { $_.Count -gt 1 }
if ($duplicates) {
    $names = ($duplicates | ForEach-Object { $_.Name }) -join ', '
    throw "Duplicate testbench module name(s): $names"
}

$modules = @($entries.Module | Sort-Object -Unique)


# ===== 3. Open 模式：反复选择并查看波形 =====
# 看过的项移到列表底部并淡化，仍可再次选择；全部看过一轮后恢复原样。
# 只有 Exit（或 Esc）退出；关闭波形窗口后回到菜单。
if ($Action -eq 'Open') {
    $ExitItem = [pscustomobject]@{ Name = '[ Exit ]'; Label = '[ Exit ]'; Dimmed = $false; IsExit = $true }
    $OpenWaveScript = Join-Path $PSScriptRoot 'open_wave.ps1'
    $viewed = @{}
    $viewOrder = @()

    while ($true) {
        $notice = ''
        $unviewed = @($modules | Where-Object { -not $viewed.ContainsKey($_) })
        $seen = @($viewOrder)

        if ($unviewed.Count -eq 0) {
            $notice = 'All testbenches viewed once; restoring the menu.'
            $viewed = @{}
            $viewOrder = @()
            $unviewed = @($modules)
            $seen = @()
        }

        $items = @()
        foreach ($module in $unviewed) {
            $items += [pscustomobject]@{ Name = $module; Label = $module; Dimmed = $false; IsExit = $false }
        }
        foreach ($module in $seen) {
            $items += [pscustomobject]@{ Name = $module; Label = $module; Dimmed = $true; IsExit = $false }
        }
        $items += $ExitItem

        $title = 'Select a testbench to view ({0}/{1} viewed)' -f $viewed.Count, $modules.Count
        $selected = Read-MenuSelection -Items $items -Title $title -AlwaysShow -Notice $notice `
            -DimmedSuffix ' (viewed)'

        if (-not $selected -or $selected.IsExit) {
            Write-Host '[SELECT] Exit.' -ForegroundColor Yellow
            break
        }

        $name = $selected.Name
        Write-Host "[SELECT] Testbench: $name" -ForegroundColor Green
        try {
            & $OpenWaveScript -Tb $name
            if ($viewed.ContainsKey($name)) {
                $viewOrder = @($viewOrder | Where-Object { $_ -ne $name })
            }
            else {
                $viewed[$name] = $true
            }
            $viewOrder += $name
        }
        catch {
            Write-Host "[SELECT] Failed to open '$name': $($_.Exception.Message)" -ForegroundColor Red
            Write-Host "[SELECT] '$name' keeps its current position." -ForegroundColor Yellow
        }
        Write-Host ''
    }

    exit 0
}


Write-Host "[SELECT] Available testbenches in src/testbench:"
foreach ($module in $modules) {
    Write-Host "  $module"
}
Write-Host ''

$selected = Read-MenuSelection -Items $modules -Title 'Select a testbench' `
    -EmptyMessage 'No testbench to select.' `
    -SingleMessage '[SELECT] Only one testbench found'
if (-not $selected) {
    Write-Host '[SELECT] Cancelled.' -ForegroundColor Yellow
    exit 0
}

Write-Host "[SELECT] Testbench: $selected" -ForegroundColor Green


# ===== 4. 执行（Open 已在上面处理，这里是 Run / RunAndView）=====

$runStarted = Get-Date
& (Join-Path $PSScriptRoot 'run_tb.ps1') -Tb $selected
$runExitCode = $LASTEXITCODE

if ($Action -eq 'RunAndView') {
    $waveDatabase = Join-Path $ProjectRoot (Join-Path 'sim/waves' "$selected.wdb")
    if (Test-Path -LiteralPath $waveDatabase -PathType Leaf) {
        $waveTime = (Get-Item -LiteralPath $waveDatabase).LastWriteTime
        if ($waveTime -ge $runStarted.AddSeconds(-2)) {
            try {
                & (Join-Path $PSScriptRoot 'open_wave.ps1') -Tb $selected
            }
            catch {
                Write-Host "[SELECT] Simulation finished, but the waveform viewer failed: $($_.Exception.Message)" -ForegroundColor Red
            }
        }
        else {
            Write-Host "[SELECT] Simulation exited with code $runExitCode and did not produce a new waveform database; not opening the stale one. Use 'Simulation: View Selected Wave' to inspect the previous waveform." -ForegroundColor Yellow
        }
    }
    else {
        Write-Host "[SELECT] Simulation exited with code $runExitCode and no waveform database was produced; skipping the viewer." -ForegroundColor Yellow
    }
}

exit $runExitCode
