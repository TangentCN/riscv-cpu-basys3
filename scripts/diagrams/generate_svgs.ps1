# generate_svgs.ps1 —— 生成报告插图。
#
#   端口图     : src/rtl 下每个 .v 文件一张,由 teros-module-diagram.cjs(node) 生成
#   综合网表图 : 顶层模块一张,由 yosys prep 保留层次后交给 netlistsvg
#                IP（src/ip）与手写黑盒（src/blackbox）以 Yosys blackbox 入图,不展开内部
#   实现网表图 : 从 Vivado 的 build/checkpoints/post_route.dcp 导出布线后门级
#                网表,顶层扁平一张 + 每个子模块内部一张,均交给 netlistsvg
#   产物       : 全部在 LabReport/resource/image/
#
# 用法：generate_svgs.ps1
# 实现网表图要求先跑过 Build: Route；dcp 缺失时只跳过这一组图并给出警告。
#

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

# 运行时从 config.tcl 读 TOP（见 Get-ConfigTclSetting）。
$SourceDirectories = @(
    'src/rtl'
)
$ScriptsRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$ProjectRoot = [System.IO.Path]::GetFullPath((Join-Path $ScriptsRoot '..'))
$PortSvgDirectory      = 'LabReport/resource/image'
$SchematicSvgDirectory = 'LabReport/resource/image'
$IntermediateDirectory = 'build/temp'

$FlattenSchematic = $false

$YosysExecutable       = 'yowasp-yosys'
$NodeExecutable        = 'node'
$TerosDiagramScript    = Join-Path $PSScriptRoot 'teros-module-diagram.cjs'
$NetlistSvgExecutable  = 'netlistsvg'
$VivadoExecutable      = 'vivado'
$XilinxSkinFile        = Join-Path $PSScriptRoot 'netlistsvg-xilinx-skin.svg'
$ImplementationDcp     = 'build/checkpoints/post_route.dcp'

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

function Convert-ToYosysPath([string]$PathText) {
    return $PathText.Replace('\', '/')
}

# Vivado 的 write_verilog 输出是 IEEE 1364-2001 网表,但有两处写法 Yosys 前端
# 不接受,这里做最小规范化:
#
#   1. 模块端口表里的 `.out(internal_net)` 端口别名。Vivado 用在端口被优化改名
#      的模块上;Yosys 不认这种语法。这里把外部端口名留在端口表里,把内部网
#      的方向声明改成外部端口名,再补一条 assign 把两者接起来。
#   2. 转义标识符紧贴标点。Verilog 规定转义标识符以空白结束,Vivado 却会写出
#      `\name[3]_0,` 这种形式,在 SystemVerilog 模式下会让 Yosys 的词法分析
#      把逗号吞进标识符。这里统一在标点前补一个空格。
function Convert-VivadoNetlistForYosys([string]$InputPath, [string]$OutputPath) {
    $text = [System.IO.File]::ReadAllText($InputPath)

    $text = [regex]::Replace($text, '(\\[^\s,;()]+)([,);])', '$1 $2')

    $result = [regex]::Replace(
        $text,
        '(?ms)^module\s+(\S+)\s*\((.*?)\);(.*?)^endmodule',
        {
            param($match)

            $moduleName = $match.Groups[1].Value
            $portList   = $match.Groups[2].Value
            $body       = $match.Groups[3].Value

            $aliases = @{}
            $ports = foreach ($entry in $portList -split ',') {
                $port = $entry.Trim()
                if ($port -match '^\.(\w+)\s*\(\s*([^)]+?)\s*\)$') {
                    $external = $Matches[1]
                    $internal = $Matches[2].Trim()
                    $aliases[$internal] = $external
                    $external
                }
                else {
                    $port
                }
            }

            foreach ($internal in $aliases.Keys) {
                $external = $aliases[$internal]
                $pattern = '(?m)^(\s*)(output|input|inout)(\s+(?:wire\s+|reg\s+)?(?:\[[^\]]*\]\s*)?)' +
                    [regex]::Escape($internal) + '\s*;'

                if (-not [regex]::IsMatch($body, $pattern)) {
                    Write-Warning "Module '$moduleName': no declaration found for port alias target '$internal'."
                    continue
                }

                $body = [regex]::Replace($body, $pattern, {
                    param($declaration)
                    $direction = $declaration.Groups[2].Value
                    if ($direction -eq 'input') {
                        "$($declaration.Value)`r`n  assign $internal = $external ;"
                    }
                    else {
                        "$($declaration.Groups[1].Value)$direction$($declaration.Groups[3].Value)$external ;" +
                        "`r`n  assign $external = $internal ;"
                    }
                })
            }

            # 端口之间用 ' , ' 和 ' );' 拼接: 转义标识符后面必须有空白。
            "module $moduleName (" + ($ports -join ' , ') + " );" + $body + "endmodule"
        }
    )

    [System.IO.File]::WriteAllText(
        $OutputPath,
        $result,
        [System.Text.UTF8Encoding]::new($false)
    )
}

# 从 config.tcl 里读一条简单的 `set <Name> <Value>` 设置。
# 只认单行、值里不含空白的赋值,够覆盖 TOP / PART / TB_TOP / TB_FILE;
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

# 顶层模块名以 config.tcl 为准。
$TopModule = Get-ConfigTclSetting $ConfigPath 'TOP'

$portOut = Resolve-ProjectPath $PortSvgDirectory
$schematicOut = Resolve-ProjectPath $SchematicSvgDirectory
$intermediateOut = Resolve-ProjectPath $IntermediateDirectory

$OutputDirectories = @(
    $portOut
    $schematicOut
    $intermediateOut
) | Sort-Object -Unique

Write-Host "`n[PREPARE] Output directories:"

foreach ($directory in $OutputDirectories) {
    if (Test-Path -LiteralPath $directory -PathType Leaf) {
        throw "Output path exists but is a file, not a directory: $directory"
    }
    if (Test-Path -LiteralPath $directory -PathType Container) {
        Write-Host "  exists : $directory"
        continue
    }
    New-Item -ItemType Directory -Force -Path $directory | Out-Null
    if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
        throw "Failed to create output directory: $directory"
    }
    Write-Host "  created: $directory"
}


$discoveredFiles = foreach ($directory in $SourceDirectories) {
    $searchRoot = Resolve-ProjectPath $directory
    if (-not (Test-Path -LiteralPath $searchRoot -PathType Container)) {
        throw "Source directory not found: $searchRoot"
    }
    Get-ChildItem -LiteralPath $searchRoot -Recurse -File |
        Where-Object {
            $_.Extension -in @('.v', '.sv')
        } |
        Select-Object -ExpandProperty FullName
}

$SourceFiles = @(
    $discoveredFiles | Sort-Object -Unique
)

Write-Host "`n[rtl DISCOVERY] Found $($SourceFiles.Count) source files:"

foreach ($source in $SourceFiles) {
    Write-Host "  $source"
}


if ($TopModule -notmatch '^[A-Za-z_][A-Za-z0-9_$]*$') {
    throw "TopModule '$TopModule' does not look like a valid Verilog module identifier."
}
if (-not $SourceFiles -or $SourceFiles.Count -eq 0) {
    throw 'SourceFiles is empty. Add the rtl source files in the project configuration section.'
}


$resolvedSources = @()
foreach ($source in $SourceFiles) {
    $candidate = Resolve-ProjectPath $source
    if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) {
        throw "rtl source file not found: $candidate`nCheck the source configuration in generate_svgs.ps1."
    }
    $resolvedSources += (Resolve-Path -LiteralPath $candidate).Path
}

$duplicates = $resolvedSources |
    Group-Object { $_.ToLowerInvariant() } |
    Where-Object { $_.Count -gt 1 }

if ($duplicates) {
    $dupText = (
        $duplicates |
        ForEach-Object { $_.Group[0] }
    ) -join "`n"

    throw "The same source file appears more than once:`n$dupText"
}


# ---------------------------------------------------------------------------
# IP stub: 综合图里把 IP 当黑盒
# ---------------------------------------------------------------------------
# IP 的 RTL 不在 src/rtl 里，Yosys 的 prep 又要求被例化的模块都有定义。
# Vivado 生成 IP 时会在 src/ip/<例化名>/ 下写 <例化名>_stub.v，只有端口声明；
# 用 read_verilog -lib 读入后 Yosys 把它当黑盒单元，netlistsvg 照常画成带端口的方块。
# 端口图只覆盖 src/rtl，这里补的 stub 只进综合图。

$IpDirectory = 'src/ip'
$BlackboxDirectory = 'src/blackbox'
$IpStubPattern = '*_stub.v'

# IP 目录：Vivado 生成 <例化名>/<例化名>_stub.v，只取 stub 进图。
$ipRoot = Resolve-ProjectPath $IpDirectory
$IpStubFiles = @()
$IpXciFiles = @()
if (Test-Path -LiteralPath $ipRoot -PathType Container) {
    $ipFiles = @(Get-ChildItem -LiteralPath $ipRoot -Recurse -File)
    $IpStubFiles = @(
        $ipFiles |
            Where-Object { $_.Name -like $IpStubPattern } |
            Select-Object -ExpandProperty FullName
    )
    $IpXciFiles = @(
        $ipFiles |
            Where-Object { $_.Extension -eq '.xci' } |
            Select-Object -ExpandProperty FullName
    )
}

# 手写黑盒（XPM、厂商原语等）放 src/blackbox/。该目录不受 .gitignore 对 src/ip
# 派生产物的忽略规则影响，能随仓库一起走；只进图，不参与综合和仿真。
$blackboxRoot = Resolve-ProjectPath $BlackboxDirectory
$HandwrittenBlackboxFiles = @()
if (Test-Path -LiteralPath $blackboxRoot -PathType Container) {
    $HandwrittenBlackboxFiles = @(
        Get-ChildItem -LiteralPath $blackboxRoot -Recurse -File |
            Where-Object { $_.Extension -in @('.v', '.sv') } |
            Select-Object -ExpandProperty FullName
    )
}

$BlackboxFiles = @(
    (@($IpStubFiles) + @($HandwrittenBlackboxFiles)) |
        Sort-Object -Unique
)

# 每个 .xci 应有同名 stub：<例化名>/<例化名>_stub.v。缺了不一定是错误——顶层
# 没例化该 IP 就不受影响；只提示缺哪些，避免 Yosys 真正例化时报
# "module ... is not part of the design"。
$missingStubs = @()
foreach ($xci in $IpXciFiles) {
    $ipName = [System.IO.Path]::GetFileNameWithoutExtension($xci)
    $expectedStub = Join-Path ([System.IO.Path]::GetDirectoryName($xci)) "${ipName}_stub.v"
    if (-not (Test-Path -LiteralPath $expectedStub -PathType Leaf)) {
        $missingStubs += $expectedStub
    }
}
if ($missingStubs.Count -gt 0) {
    Write-Warning (
        "IP stub file(s) missing. Regenerate with 'pwsh scripts/build/gen_ip.ps1' " +
        "if the design instantiates them:`n  " + ($missingStubs -join "`n  ")
    )
}

# 黑盒与 RTL 同名时 Yosys 会报 Re-definition of module；预检把两个来源一起列出来。
# 只做静态识别，不替代 Yosys 的解析。
function Remove-VerilogComments([string]$Text) {
    $sb = [System.Text.StringBuilder]::new($Text.Length)
    $i = 0
    while ($i -lt $Text.Length) {
        $c = $Text[$i]
        $next = if ($i + 1 -lt $Text.Length) { $Text[$i + 1] } else { [char]0 }

        if ($c -eq '/' -and $next -eq '/') {
            $i += 2
            while ($i -lt $Text.Length -and $Text[$i] -ne "`n") { $i++ }
            continue
        }
        if ($c -eq '/' -and $next -eq '*') {
            $i += 2
            while ($i -lt $Text.Length) {
                if ($Text[$i] -eq '*' -and ($i + 1) -lt $Text.Length -and $Text[$i + 1] -eq '/') {
                    $i += 2
                    break
                }
                if ($Text[$i] -eq "`n") { [void]$sb.Append("`n") }
                $i++
            }
            continue
        }
        if ($c -eq [char]'"') {
            [void]$sb.Append(' ')
            $i++
            while ($i -lt $Text.Length) {
                $ch = $Text[$i]
                if ($ch -eq [char]'\' -and ($i + 1) -lt $Text.Length) {
                    if ($Text[$i + 1] -eq "`n") { [void]$sb.Append("`n") } else { [void]$sb.Append('  ') }
                    $i += 2
                    continue
                }
                if ($ch -eq [char]'"') {
                    [void]$sb.Append(' ')
                    $i++
                    break
                }
                if ($ch -eq "`n") { [void]$sb.Append("`n") } else { [void]$sb.Append(' ') }
                $i++
            }
            continue
        }
        [void]$sb.Append($c)
        $i++
    }
    return $sb.ToString()
}

function Get-VerilogModuleNames([string]$PathText) {
    $text = Remove-VerilogComments ([System.IO.File]::ReadAllText($PathText))
    $names = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $pattern = '(?m)^\s*(?:\(\*.*?\*\)\s*)*(?:module|macromodule)\s+' +
        '(?:(?:automatic|static)\s+)?([A-Za-z_][A-Za-z0-9_$]*)'
    foreach ($match in [regex]::Matches($text, $pattern)) {
        $name = $match.Groups[1].Value
        if ($seen.Add($name)) {
            $names.Add($name)
        }
    }
    return $names
}


$yosysPath = Get-ExecutablePath $YosysExecutable
$nodePath = Get-ExecutablePath $NodeExecutable
$netlistsvgPath = Get-ExecutablePath $NetlistSvgExecutable

# Yosys 默认把 yosys.log 写到当前工作目录。统一从日志所在目录启动，
# 让这类运行时文件落进 build/temp，而不是项目根。
function Invoke-YosysRaw {
    param(
        [string]$Script,
        [string]$LogPath,
        [switch]$Append
    )
    $fullLog = [System.IO.Path]::GetFullPath($LogPath)
    Push-Location (Split-Path -Parent $fullLog)
    try {
        if ($Append) {
            & $yosysPath -p $Script 2>&1 | Tee-Object -FilePath $fullLog -Append
        }
        else {
            & $yosysPath -p $Script 2>&1 | Tee-Object -FilePath $fullLog
        }
    }
    finally {
        Pop-Location
    }
}

if (-not (Test-Path -LiteralPath $TerosDiagramScript -PathType Leaf)) {
    throw "Terosrtl module diagram script not found: $TerosDiagramScript"
}
$TerosDiagramScript = (Resolve-Path -LiteralPath $TerosDiagramScript).Path

Write-Host "Project root : $ProjectRoot"
Write-Host "Top module   : $TopModule"
Write-Host "Source files : $($resolvedSources.Count)"
Write-Host "Blackboxes   : $($BlackboxFiles.Count)"
foreach ($blackbox in $BlackboxFiles) {
    Write-Host "  $blackbox (blackbox)"
}

foreach ($source in $resolvedSources) {
    Write-Host "`n[PORT SVG] $source"
    & $nodePath $TerosDiagramScript --out-dir $portOut $source
    if ($LASTEXITCODE -ne 0) {
        throw "Terosrtl module SVG generation failed for '$source' (exit code $LASTEXITCODE)."
    }
}


# 重名预检只影响 Yosys 综合图，放在端口图之后，避免误报挡住端口图。
$moduleOwners = [System.Collections.Generic.Dictionary[string, string]]::new(
    [System.StringComparer]::Ordinal
)
$moduleConflicts = @()
foreach ($file in (@($resolvedSources) + @($BlackboxFiles))) {
    foreach ($moduleName in (Get-VerilogModuleNames $file)) {
        if ($moduleOwners.ContainsKey($moduleName)) {
            $moduleConflicts += (
                "  '$moduleName' is defined in both:`n" +
                "    $($moduleOwners[$moduleName])`n" +
                "    $file"
            )
        }
        else {
            $moduleOwners[$moduleName] = $file
        }
    }
}
if ($moduleConflicts.Count -gt 0) {
    throw (
        "Duplicate module definitions in the sources read by Yosys:`n" +
        ($moduleConflicts -join "`n")
    )
}


$jsonFile = Join-Path $intermediateOut "$TopModule.json"
$yosysLog = Join-Path $intermediateOut "$TopModule-yosys.log"
$schematicFile = Join-Path $schematicOut "$TopModule.svg"

$readCommands = @()

foreach ($source in $resolvedSources) {
    $sourceForYosys = Convert-ToYosysPath $source
    $readCommands += "read_verilog -sv `"$sourceForYosys`""
}

# -lib 把黑盒模块标成 blackbox，Yosys 不会试图展开或优化它。
foreach ($blackbox in $BlackboxFiles) {
    $blackboxForYosys = Convert-ToYosysPath $blackbox
    $libFlag = if ([System.IO.Path]::GetExtension($blackbox) -eq '.sv') { '-sv -lib' } else { '-lib' }
    $readCommands += "read_verilog $libFlag `"$blackboxForYosys`""
}

$prepCommand = "prep -top $TopModule"

if ($FlattenSchematic) {
    $prepCommand += ' -flatten'
}

$jsonForYosys = Convert-ToYosysPath $jsonFile

$yosysScript = (
    ($readCommands -join '; ') +
    "; $prepCommand; write_json `"$jsonForYosys`"; stat"
)

Write-Host "`n[YOSYS] Creating JSON for '$TopModule'"

Invoke-YosysRaw $yosysScript $yosysLog

if ($LASTEXITCODE -ne 0) {
    throw "Yosys failed (exit code $LASTEXITCODE). See log: $yosysLog"
}

if (-not (Test-Path -LiteralPath $jsonFile -PathType Leaf)) {
    throw "Yosys did not create the expected JSON file: $jsonFile"
}

Write-Host "`n[NETLISTSVG] Creating $schematicFile"

& $netlistsvgPath $jsonFile -o $schematicFile

if ($LASTEXITCODE -ne 0) {
    throw "Netlistsvg failed (exit code $LASTEXITCODE). JSON kept at: $jsonFile"
}

if (-not (Test-Path -LiteralPath $schematicFile -PathType Leaf)) {
    throw "Netlistsvg did not create the expected SVG file: $schematicFile"
}


# ---------------------------------------------------------------------------
# 实现后门级网表图(来自 Vivado 的 post_route.dcp)
# ---------------------------------------------------------------------------

$implementationCheckpoint = Resolve-ProjectPath $ImplementationDcp
$implFlatSvg = $null
$implModuleSvgCount = 0

if (-not (Test-Path -LiteralPath $XilinxSkinFile -PathType Leaf)) {
    throw "netlistsvg Xilinx skin file not found: $XilinxSkinFile"
}

if (-not (Test-Path -LiteralPath $implementationCheckpoint -PathType Leaf)) {
    Write-Warning "Implementation checkpoint not found: $implementationCheckpoint"
    Write-Warning "Skipping post-implementation netlist diagrams. Run 'Build: Route' first."
}
else {
    $vivadoPath = Get-ExecutablePath $VivadoExecutable

    $implNetlistFile   = Join-Path $intermediateOut "$TopModule-post-route.v"
    $implTclFile       = Join-Path $intermediateOut 'export-post-route.tcl'
    $implVivadoLog     = Join-Path $intermediateOut 'export-post-route-vivado.log'
    $implVivadoJournal = Join-Path $intermediateOut 'export-post-route-vivado.jou'

    $implCheckpointForTcl = Convert-ToYosysPath $implementationCheckpoint
    $implNetlistForTcl = Convert-ToYosysPath $implNetlistFile
    $implTcl = @(
        "open_checkpoint {$implCheckpointForTcl}"
        "write_verilog -force {$implNetlistForTcl}"
    ) -join "`n"

    Set-Content -LiteralPath $implTclFile -Value $implTcl -Encoding utf8

    Write-Host "`n[IMPL] Exporting post-route netlist from $implementationCheckpoint"

    # Vivado 会往当前工作目录写 dfx_runtime.txt / .Xil 等运行时文件；
    # 切到 build/temp，避免污染项目根。
    Push-Location $intermediateOut
    try {
        & $vivadoPath -mode batch -notrace -source $implTclFile -log $implVivadoLog -journal $implVivadoJournal
    }
    finally {
        Pop-Location
    }

    if ($LASTEXITCODE -ne 0) {
        throw "Vivado failed to export the post-route netlist (exit code $LASTEXITCODE). See log: $implVivadoLog"
    }
    if (-not (Test-Path -LiteralPath $implNetlistFile -PathType Leaf)) {
        throw "Vivado did not create the expected netlist: $implNetlistFile"
    }

    # Yosys 前端不能直接吃 Vivado 的端口别名和紧贴标点的转义标识符。
    $implNetlistYosys = Join-Path $intermediateOut "$TopModule-post-route-yosys.v"
    Convert-VivadoNetlistForYosys -InputPath $implNetlistFile -OutputPath $implNetlistYosys

    $implModuleNames = [regex]::Matches(
        [System.IO.File]::ReadAllText($implNetlistYosys),
        '(?m)^module\s+(\S+)'
    ) | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique

    $implYosysLog = Join-Path $intermediateOut 'impl-yosys.log'
    $implNetlistForYosys = Convert-ToYosysPath $implNetlistYosys

    # 顶层扁平门级网表: 一张图,所有 LUT/FF/IO 都展开。
    $implFlatJson = Join-Path $intermediateOut "$TopModule-impl-flat.json"
    $implFlatSvg = Join-Path $schematicOut "${TopModule}_impl.svg"
    $implFlatJsonForYosys = Convert-ToYosysPath $implFlatJson

    $flatYosysScript = (
        "read_verilog -sv `"$implNetlistForYosys`"; " +
        "hierarchy -top $TopModule; flatten; delete t:`$scopeinfo; opt_clean; " +
        "write_json `"$implFlatJsonForYosys`"; stat"
    )

    Write-Host "`n[YOSYS] Flattening post-route netlist for '$TopModule'"
    Invoke-YosysRaw $flatYosysScript $implYosysLog

    if ($LASTEXITCODE -ne 0) {
        throw "Yosys failed to flatten the post-route netlist (exit code $LASTEXITCODE). See log: $implYosysLog"
    }
    if (-not (Test-Path -LiteralPath $implFlatJson -PathType Leaf)) {
        throw "Yosys did not create the expected JSON file: $implFlatJson"
    }

    # 提醒 skin 未覆盖的单元类型: netlistsvg 会把它们画成没有引脚的空框。
    $skinAliases = [System.Collections.Generic.HashSet[string]]::new()
    foreach ($aliasMatch in [regex]::Matches(
        [System.IO.File]::ReadAllText($XilinxSkinFile),
        '<s:alias\s+val="([^"]+)"'
    )) {
        [void]$skinAliases.Add($aliasMatch.Groups[1].Value)
    }

    $flatJsonData = Get-Content -LiteralPath $implFlatJson -Raw | ConvertFrom-Json
    $usedCellTypes = $flatJsonData.modules.$TopModule.cells.PSObject.Properties.Value.type |
        Sort-Object -Unique
    $missingCellTypes = @(
        $usedCellTypes |
            Where-Object { -not $_.StartsWith('$') -and -not $skinAliases.Contains($_) }
    )

    if ($missingCellTypes.Count -gt 0) {
        Write-Warning (
            "Cell types without a symbol in the Xilinx skin " +
            "(they will be drawn without pins): " + ($missingCellTypes -join ', ')
        )
    }

    Write-Host "`n[NETLISTSVG] Creating $implFlatSvg"
    & $netlistsvgPath $implFlatJson -o $implFlatSvg --skin $XilinxSkinFile

    if ($LASTEXITCODE -ne 0) {
        throw "Netlistsvg failed on the flattened implementation netlist (exit code $LASTEXITCODE)."
    }
    if (-not (Test-Path -LiteralPath $implFlatSvg -PathType Leaf)) {
        throw "Netlistsvg did not create the expected SVG file: $implFlatSvg"
    }

    # 每个子模块内部一张门级图,顶层已由上面的扁平图覆盖。
    foreach ($moduleName in $implModuleNames) {
        if ($moduleName -eq $TopModule) {
            continue
        }
        if ($moduleName -notmatch '^[A-Za-z_][A-Za-z0-9_$]*$') {
            Write-Warning "Skipping module with unsupported name: $moduleName"
            continue
        }

        $moduleJson = Join-Path $intermediateOut "${moduleName}-impl.json"
        $moduleSvg = Join-Path $schematicOut "${moduleName}_impl.svg"
        $moduleJsonForYosys = Convert-ToYosysPath $moduleJson

        $moduleYosysScript = (
            "read_verilog -sv `"$implNetlistForYosys`"; " +
            "hierarchy -top $moduleName; " +
            "write_json `"$moduleJsonForYosys`"; stat"
        )

        Write-Host "`n[YOSYS] Extracting implementation netlist for '$moduleName'"
        Invoke-YosysRaw $moduleYosysScript $implYosysLog -Append

        if ($LASTEXITCODE -ne 0) {
            throw "Yosys failed on module '$moduleName' (exit code $LASTEXITCODE). See log: $implYosysLog"
        }
        if (-not (Test-Path -LiteralPath $moduleJson -PathType Leaf)) {
            throw "Yosys did not create the expected JSON file: $moduleJson"
        }

        Write-Host "[NETLISTSVG] Creating $moduleSvg"
        & $netlistsvgPath $moduleJson -o $moduleSvg --skin $XilinxSkinFile

        if ($LASTEXITCODE -ne 0) {
            throw "Netlistsvg failed on module '$moduleName' (exit code $LASTEXITCODE)."
        }
        if (-not (Test-Path -LiteralPath $moduleSvg -PathType Leaf)) {
            throw "Netlistsvg did not create the expected SVG file: $moduleSvg"
        }

        $implModuleSvgCount++
    }
}


Write-Host "`nDone. Generated files:"
Write-Host "  Port symbols : $portOut"
Write-Host "  Schematic    : $schematicFile"
Write-Host "  Yosys JSON   : $jsonFile"
Write-Host "  Yosys log    : $yosysLog"
if ($implFlatSvg) {
    Write-Host "  Impl flat    : $implFlatSvg"
    Write-Host "  Impl modules : $schematicOut/<module>_impl.svg ($implModuleSvgCount submodules)"
}
else {
    Write-Host '  Impl netlist : skipped (no post_route.dcp)'
}
Write-Host '  (waveform viewer is no longer part of this task; see scripts/sim/open_wave.ps1)'
