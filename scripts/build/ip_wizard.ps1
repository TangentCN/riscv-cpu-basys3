# ip_wizard.ps1 —— 终端向导：选 IP → 浏览参数 → 改参数 → 生成并保存
#
# 用法：
#   pwsh scripts/build/ip_wizard.ps1
#
# 流程：
#   1. 选择预置配方，或手动输入 VLNV；
#   2. 指定实例名（Verilog 模块名）；
#   3. 在 build/temp/ip_wizard 下建一个临时实例，导出全部 CONFIG 参数和当前值；
#   4. 参数浏览器：默认只列当前适用参数并编号；a=全部、e=仅适用、f=过滤，
#      输入编号或参数名修改；* 标记已改；q/回车结束；
#   5. 生成到 src/ip/<实例名>/，并把定义写入 scripts/ip_defs.tcl。
#
# 底层调用 ip.tcl 的 -DumpRecipes / -DumpParams / -Save 模式；
# 所有 Vivado 会话都从 build/temp 启动，避免运行时文件落到项目根。

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$ProjectRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$IpTcl = Join-Path $PSScriptRoot 'ip.tcl'
$LogDir = Join-Path $ProjectRoot 'build/logs'
$WorkDir = Join-Path $ProjectRoot 'build/temp'

$vivado = Get-Command vivado -ErrorAction SilentlyContinue
if (-not $vivado) {
    throw 'vivado not found on PATH.'
}

New-Item -ItemType Directory -Force -Path $LogDir, $WorkDir | Out-Null

$script:InvokeCount = 0

function Invoke-IpTcl {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$TclArgs,
        [switch]$Stream
    )

    $script:InvokeCount++
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $logPath = Join-Path $LogDir "ip_wizard_${stamp}_$($script:InvokeCount).log"
    $journalPath = Join-Path $LogDir "ip_wizard_${stamp}_$($script:InvokeCount).jou"

    $arguments = @(
        '-mode', 'batch',
        '-source', $IpTcl,
        '-log', $logPath,
        '-journal', $journalPath,
        '-tclargs'
    ) + $TclArgs

    $exitCode = 1
    $previousLocation = Get-Location
    try {
        Set-Location $WorkDir
        if ($Stream) {
            # 只显示脚本自己的 [IP] 行和错误，过滤 Vivado 回显的源码。
            & $vivado.Source @arguments 2>&1 | ForEach-Object {
                $line = "$_"
                if ($line -match '^\[IP\]' -or $line -match '^ERROR' -or $line -match '^CRITICAL WARNING') {
                    Write-Host $line
                }
            }
            $exitCode = $LASTEXITCODE
            $text = ''
        }
        else {
            $output = & $vivado.Source @arguments 2>&1 | ForEach-Object { "$_" }
            $exitCode = $LASTEXITCODE
            $text = $output -join "`n"
        }
    }
    finally {
        Set-Location $previousLocation
    }

    return [pscustomobject]@{
        ExitCode = $exitCode
        Output   = $text
        Log      = $logPath
    }
}

function ConvertTo-TclWord {
    param([string]$Value)

    if ($Value -match '[{}]') {
        throw "参数值不能包含花括号：$Value"
    }
    # 含空白、反斜杠或其他 Tcl 列表元字符时用花括号包起来，避免列表解析错位。
    if ($Value -notmatch '^[A-Za-z0-9_.:+/%-]+$') {
        return "{$Value}"
    }
    return $Value
}


# ===== 1. 选择 IP =====

Write-Host ''
Write-Host '================ IP Wizard ================' -ForegroundColor Cyan
Write-Host '选择 IP、查看/修改参数，生成后写入 scripts/ip_defs.tcl'
Write-Host ''

$dump = Invoke-IpTcl -TclArgs @('-DumpRecipes')
if ($dump.ExitCode -ne 0) {
    Write-Host $dump.Output
    throw "读取配方失败（exit $($dump.ExitCode)）。日志：$($dump.Log)"
}

$recipes = @()
foreach ($line in ($dump.Output -split "`r?`n")) {
    if ($line -match '^RECIPE\t([^\t]+)\t(.+)$') {
        $recipes += [pscustomobject]@{ Name = $Matches[1]; Vlnv = $Matches[2] }
    }
}
if ($recipes.Count -eq 0) {
    throw '没有找到预置配方。'
}

Write-Host '预置 IP：'
for ($i = 0; $i -lt $recipes.Count; $i++) {
    Write-Host ('  [{0}] {1,-8} {2}' -f ($i + 1), $recipes[$i].Name, $recipes[$i].Vlnv)
}
Write-Host '  [m] 手动输入 VLNV'
Write-Host ''

$recipe = ''
$vlnv = ''
while ($true) {
    $choice = (Read-Host '请选择').Trim()
    if ($choice -match '^\d+$') {
        $idx = [int]$choice - 1
        if ($idx -ge 0 -and $idx -lt $recipes.Count) {
            $recipe = $recipes[$idx].Name
            break
        }
    }
    elseif ($choice -match '^[mM]$') {
        $vlnv = (Read-Host 'VLNV（vendor:library:name[:version]）').Trim()
        if ($vlnv -match '^[^:\s]+:[^:\s]+:[^:\s]+(:[^:\s]+)?$') {
            break
        }
        Write-Host 'VLNV 格式不对。' -ForegroundColor Yellow
        $vlnv = ''
    }
    Write-Host '选择无效。' -ForegroundColor Yellow
}

$defaultName = if ($recipe) {
    "${recipe}_0"
}
else {
    (($vlnv -split ':')[2]) + '_0'
}

$name = (Read-Host "实例名（Verilog 模块名）[$defaultName]").Trim()
if ([string]::IsNullOrWhiteSpace($name)) {
    $name = $defaultName
}
if ($name -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
    throw "实例名不合法：$name"
}


# ===== 2. 读取参数 =====

Write-Host ''
Write-Host '正在读取参数（Vivado 运行中，请稍候）...' -ForegroundColor DarkGray

$dumpArgs = @('-DumpParams', '-DumpXci', '-Name', $name)
if ($recipe) {
    $dumpArgs += @('-Recipe', $recipe)
}
else {
    $dumpArgs += @('-Vlnv', $vlnv)
}

$dump = Invoke-IpTcl -TclArgs $dumpArgs
if ($dump.ExitCode -ne 0) {
    Write-Host $dump.Output
    throw "读取参数失败（exit $($dump.ExitCode)）。日志：$($dump.Log)"
}

$rawParams = [ordered]@{}
$ipName = ''
$resolvedVlnv = ''
$dumpXci = ''
foreach ($line in ($dump.Output -split "`r?`n")) {
    if ($line -match '^PARAM\t([^\t]+)\t(.*)$') {
        $rawParams[$Matches[1]] = $Matches[2]
    }
    elseif ($line -match '^DUMP_IPNAME\t(.+)$') {
        $ipName = $Matches[1]
    }
    elseif ($line -match '^DUMP_VLNV\t(.+)$') {
        $resolvedVlnv = $Matches[1]
    }
    elseif ($line -match '^DUMP_XCI\t(.+)$') {
        $dumpXci = $Matches[1]
    }
}
if ($rawParams.Count -eq 0) {
    Write-Host $dump.Output
    throw '没有读到任何 CONFIG 参数。'
}

# PARAM 行是当前 IP 对象上的全部 CONFIG.*（真正的全集）；XCI 的
# component_parameters 只用来补充 enabled 状态。这样 `a` 能看到全部参数，
# 同时能识别哪些参数在当前配置下未启用（例如接口/VIP 参数）。
$xciEntries = @{}
$xciParsed = $false
if ($dumpXci -and (Test-Path -LiteralPath $dumpXci -PathType Leaf)) {
    try {
        $xci = Get-Content -Raw -LiteralPath $dumpXci | ConvertFrom-Json
        $componentParams = $xci.ip_inst.parameters.component_parameters
        foreach ($pname in @($componentParams.PSObject.Properties.Name)) {
            $entry = @($componentParams.$pname)[0]
            $enabled = $true
            if ($null -ne $entry.enabled) {
                if ($entry.enabled -is [bool]) {
                    $enabled = $entry.enabled
                }
                else {
                    $enabled = -not ([string]$entry.enabled -match '^(false|0)$')
                }
            }
            $value = if ($null -ne $entry.value) { [string]$entry.value } else { '' }
            $xciEntries[$pname] = [pscustomobject]@{ Value = $value; Enabled = $enabled }
        }
        $xciParsed = $true
    }
    catch {
        Write-Host "读取 XCI 的 enabled 状态失败，按全部参数处理：$($_.Exception.Message)" -ForegroundColor Yellow
    }
}
else {
    Write-Host '未能获取探针 XCI，enabled 状态未知，按全部参数处理。' -ForegroundColor Yellow
}

$paramList = @()
$paramMap = @{}
foreach ($pname in @($rawParams.Keys | Sort-Object)) {
    $enabled = $true
    if ($xciEntries.ContainsKey($pname)) {
        $enabled = $xciEntries[$pname].Enabled
    }
    elseif ($pname -match '\.INSERT_VIP$') {
        # 接口/VIP 参数不在 component_parameters 里；默认按未启用显示。
        $enabled = $false
    }
    $item = [pscustomobject]@{ Name = $pname; Value = $rawParams[$pname]; Enabled = $enabled }
    $paramList += $item
    $paramMap[$pname] = $item
}
foreach ($pname in @($xciEntries.Keys | Sort-Object)) {
    if ($paramMap.ContainsKey($pname)) {
        continue
    }
    $entry = $xciEntries[$pname]
    $item = [pscustomobject]@{ Name = $pname; Value = $entry.Value; Enabled = $entry.Enabled }
    $paramList += $item
    $paramMap[$pname] = $item
}
if ($paramList.Count -eq 0) {
    Write-Host $dump.Output
    throw '没有读到任何 CONFIG 参数。'
}

$enabledCount = @($paramList | Where-Object { $_.Enabled }).Count
Write-Host ''
Write-Host ("IP：{0}（{1}）" -f $ipName, $resolvedVlnv) -ForegroundColor Green
if ($xciParsed) {
    Write-Host ("CONFIG 参数：{0} 个，其中当前适用 {1} 个" -f $paramList.Count, $enabledCount)
}
else {
    Write-Host ("CONFIG 参数：{0} 个（enabled 状态未知，按全部参数处理）" -f $paramList.Count) -ForegroundColor Yellow
}


# ===== 3. 参数浏览器 =====

$overrides = [ordered]@{}

function Show-ParameterTable {
    param(
        [object[]]$List,
        [string]$Filter,
        [bool]$ShowAll
    )

    $visible = @($List | Where-Object { $ShowAll -or $_.Enabled })
    if ($Filter) {
        $visible = @($visible | Where-Object {
                $name = $_.Name
                $effective = if ($overrides.Contains($name)) { $overrides[$name] } else { $_.Value }
                $name -match [regex]::Escape($Filter) -or
                $effective -match [regex]::Escape($Filter)
            })
    }

    $mode = if ($ShowAll) { '全部' } else { '适用' }
    $filterText = if ($Filter) { "，过滤 '$Filter'" } else { '' }
    Write-Host ('--- {0}参数（{1} 项{2}）---' -f $mode, $visible.Count, $filterText) -ForegroundColor DarkGray
    for ($i = 0; $i -lt $visible.Count; $i++) {
        $item = $visible[$i]
        $value = if ($overrides.Contains($item.Name)) { $overrides[$item.Name] } else { $item.Value }
        $state = if (-not $item.Enabled) { ' [off]' } else { '' }
        $changed = if ($overrides.Contains($item.Name)) { ' *' } else { '' }
        Write-Host ('  [{0,2}] {1} = {2}{3}{4}' -f ($i + 1), $item.Name, $value, $state, $changed)
    }
    return $visible
}

$showAll = $false
$filter = ''
$visible = @(Show-ParameterTable -List $paramList -Filter $filter -ShowAll $showAll)
if ($visible.Count -eq 0) {
    $showAll = $true
    $visible = @(Show-ParameterTable -List $paramList -Filter $filter -ShowAll $showAll)
}

Write-Host ''
Write-Host '输入编号选择参数；a=全部, e=仅适用, f=过滤, q=结束；也可直接输入参数名。' -ForegroundColor Cyan

while ($true) {
    $answer = (Read-Host '选择').Trim()
    if ($answer -eq '' -or $answer -match '^(q|quit|done)$') {
        break
    }
    if ($answer -match '^a(ll)?$') {
        $showAll = $true
        $filter = ''
        $visible = @(Show-ParameterTable -List $paramList -Filter $filter -ShowAll $showAll)
        continue
    }
    if ($answer -match '^e(nabled)?$') {
        $showAll = $false
        $filter = ''
        $visible = @(Show-ParameterTable -List $paramList -Filter $filter -ShowAll $showAll)
        continue
    }
    if ($answer -match '^f(ilter)?$') {
        $filter = (Read-Host '过滤关键字（回车 = 清除）').Trim()
        $visible = @(Show-ParameterTable -List $paramList -Filter $filter -ShowAll $showAll)
        if ($visible.Count -eq 0) {
            Write-Host '没有匹配项；可输入 f 重新过滤，或 a/e 切换视图。' -ForegroundColor Yellow
        }
        continue
    }

    $item = $null
    $number = 0
    if ([int]::TryParse($answer, [ref]$number)) {
        if ($number -ge 1 -and $number -le $visible.Count) {
            $item = $visible[$number - 1]
        }
        else {
            Write-Host ("编号超出范围（1-{0}）。" -f $visible.Count) -ForegroundColor Yellow
            continue
        }
    }
    else {
        $key = $answer
        if ($key.StartsWith('CONFIG.')) {
            $key = $key.Substring(7)
        }
        if ($paramMap.ContainsKey($key)) {
            $item = $paramMap[$key]
        }
        else {
            $ok = (Read-Host "参数表中没有 '$key'，仍然设置？(y/N)").Trim()
            if ($ok -notmatch '^[yY]') {
                continue
            }
            $item = [pscustomobject]@{ Name = $key; Value = ''; Enabled = $true }
            $paramList += $item
            $paramMap[$key] = $item
        }
    }

    if (-not $item.Enabled) {
        Write-Host '  注意：该参数当前未启用，设置后可能不生效。' -ForegroundColor Yellow
    }
    $current = if ($paramMap.ContainsKey($item.Name)) { $paramMap[$item.Name].Value } else { '' }
    $already = if ($overrides.Contains($item.Name)) { "，已改为 $($overrides[$item.Name])" } else { '' }
    $value = (Read-Host "  $($item.Name)（当前: $current$already）=").Trim()
    if ($value -eq '') {
        Write-Host '  值为空，已跳过。' -ForegroundColor Yellow
        continue
    }

    $overrides[$item.Name] = $value
    Write-Host ('  已记录: {0} = {1}' -f $item.Name, $value) -ForegroundColor Green
    $visible = @(Show-ParameterTable -List $paramList -Filter $filter -ShowAll $showAll)
}


# ===== 5. 确认并生成 =====

Write-Host ''
Write-Host '即将执行：' -ForegroundColor Cyan
Write-Host ('  实例名 : {0}' -f $name)
Write-Host ('  IP     : {0}（{1}）' -f $ipName, $resolvedVlnv)
if ($overrides.Count -eq 0) {
    Write-Host '  参数   : 使用配方/默认值'
}
else {
    foreach ($key in $overrides.Keys) {
        Write-Host ('  参数   : {0} = {1}' -f $key, $overrides[$key])
    }
}
Write-Host '  保存到 : scripts/ip_defs.tcl'
Write-Host ''

$confirm = (Read-Host '生成并保存？(Y/n)').Trim()
if ($confirm -match '^[nN]') {
    Write-Host '已取消。'
    exit 0
}

$configWords = @()
foreach ($key in $overrides.Keys) {
    $configWords += $key
    $configWords += (ConvertTo-TclWord $overrides[$key])
}
$configText = $configWords -join ' '

$genArgs = @('-Name', $name)
if ($recipe) {
    $genArgs += @('-Recipe', $recipe)
}
else {
    $genArgs += @('-Vlnv', $vlnv)
}
if ($configText) {
    $genArgs += @('-Config', $configText)
}
$genArgs += '-Save'

Write-Host ''
Write-Host '正在生成（Vivado 运行中）...' -ForegroundColor DarkGray
$result = Invoke-IpTcl -TclArgs $genArgs -Stream
if ($result.ExitCode -ne 0) {
    throw "生成失败（exit $($result.ExitCode)）。日志：$($result.Log)"
}

Write-Host ''
Write-Host '完成。' -ForegroundColor Green
Write-Host ('  IP 目录 : src/ip/{0}/' -f $name)
Write-Host '  定义文件: scripts/ip_defs.tcl'
Write-Host ('  例化模板: src/ip/{0}/{0}.veo' -f $name)
Write-Host ''
Write-Host 'RTL 中例化，例如：'
Write-Host ('  {0} u_{0} ( ... );' -f $name)
