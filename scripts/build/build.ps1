# build.ps1 —— 顺序跑 synth → place → route → bitstream（可选 program）。
#
# 用法：
#   build.ps1                              # 只构建到 bitstream
#   build.ps1 -OnlyProgram                 # 从 build/bitstream 选一个 .bit 下载
#   build.ps1 -OnlyProgram -BitFile <path> # 直接下载指定 .bit
#   build.ps1 -ListBitstreams              # 只列出 build/bitstream 下的 .bit
#
# -OnlyProgram 不带 -BitFile 时用终端菜单选择：↑/↓ 移动、Enter 确认、Esc 取消；
# 只有一个候选时直接使用；输入被重定向时回退为输入编号。
# 选中路径通过 tclargs 传给 program.tcl；不传时仍用 config.tcl 的 BIT_FILE。
#
# 日志统一写在 build/logs/{synth,place,route,bitstream,program}.log。
# 本脚本只做编排；每个阶段的 Tcl 脚本仍然可以单独运行。

[CmdletBinding()]
param(
    [switch]$OnlyProgram,
    [string]$BitFile = '',
    [switch]$ListBitstreams
)

$ErrorActionPreference = 'Stop'

$ScriptsRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$ProjectRoot = [System.IO.Path]::GetFullPath((Join-Path $ScriptsRoot '..'))
$BitstreamDir = Join-Path $ProjectRoot 'build/bitstream'

# 终端菜单与 select_tb.ps1 共用同一套样式和行为。
$MenuLib = Join-Path $ScriptsRoot 'lib/terminal_menu.ps1'
if (-not (Test-Path -LiteralPath $MenuLib -PathType Leaf)) {
    throw "Shared menu script not found: $MenuLib (scripts/lib/terminal_menu.ps1 must be tracked in git)."
}
. $MenuLib


# 只扫 build/bitstream 顶层；标签就是文件名，附带大小和修改时间方便区分阶段产物。
function Get-BitstreamCandidates {
    if (-not (Test-Path -LiteralPath $BitstreamDir -PathType Container)) {
        return @()
    }
    return @(
        Get-ChildItem -LiteralPath $BitstreamDir -Filter '*.bit' -File |
            Sort-Object Name |
            ForEach-Object {
                [pscustomobject]@{
                    Name  = $_.Name
                    Path  = $_.FullName
                    Label = ('{0}  ({1:N2} MB, {2})' -f $_.Name, ($_.Length / 1MB), $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm'))
                }
            }
    )
}

# -BitFile 支持绝对路径和相对项目根的路径；相对路径找不到时再按 build/bitstream 解析。
function Resolve-BitFile {
    param([string]$PathText)

    $paths = @()
    if ([System.IO.Path]::IsPathRooted($PathText)) {
        $paths += [System.IO.Path]::GetFullPath($PathText)
    }
    else {
        $paths += [System.IO.Path]::GetFullPath((Join-Path $ProjectRoot $PathText))
        $paths += [System.IO.Path]::GetFullPath((Join-Path $BitstreamDir $PathText))
    }

    $full = $paths | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } |
        Select-Object -First 1
    if (-not $full) {
        throw "Bitstream not found: $PathText"
    }
    if ([System.IO.Path]::GetExtension($full) -ne '.bit') {
        throw "Not a .bit file: $full"
    }
    return [System.IO.Path]::GetFullPath($full)
}


# 列表模式是纯查询，忽略 -BitFile，也不要求 Vivado。
if ($ListBitstreams) {
    $candidates = @(Get-BitstreamCandidates)
    if ($candidates.Count -eq 0) {
        Write-Host "No .bit file found in $BitstreamDir." -ForegroundColor Yellow
        exit 0
    }
    Write-Host 'Bitstreams in build/bitstream:' -ForegroundColor Cyan
    foreach ($candidate in $candidates) {
        Write-Host ("  {0}" -f $candidate.Label)
    }
    exit 0
}

if ($BitFile -and -not $OnlyProgram) {
    throw '-BitFile requires -OnlyProgram.'
}

$vivado = Get-Command vivado -ErrorAction SilentlyContinue
if (-not $vivado) {
    throw 'vivado not found on PATH.'
}

$LogDir = Join-Path $ProjectRoot 'build/logs'
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null

# vivado 在 source tcl 之前就会往"当前工作目录"落 .Xil / dfx_runtime.txt 等运行时
# 文件，config.tcl 里的 cd 管不到这批。所以所有阶段都从 build/temp 启动 vivado
# （与 pack_report.ps1、generate_svgs.ps1 的处理一致）。传给 tcl 的路径全是绝对的，
# 换工作目录不影响任何东西。
$BuildTempDir = Join-Path $ProjectRoot 'build/temp'
New-Item -ItemType Directory -Force -Path $BuildTempDir | Out-Null

function Invoke-BuildStage {
    param(
        [string]$StageName,
        [string]$TclScript,
        [string[]]$TclArgs = @()
    )

    $scriptPath = Join-Path $PSScriptRoot $TclScript
    $logPath = Join-Path $LogDir "$StageName.log"
    $journalPath = Join-Path $LogDir "$StageName.jou"

    Write-Host "[BUILD] $StageName ..."

    $arguments = @(
        '-mode', 'batch',
        '-source', $scriptPath,
        '-log', $logPath,
        '-journal', $journalPath
    )
    if ($TclArgs.Count -gt 0) {
        $arguments += @('-tclargs') + $TclArgs
    }

    $previousLocation = Get-Location
    try {
        Set-Location $BuildTempDir
        & $vivado.Source @arguments
    }
    finally {
        Set-Location $previousLocation
    }

    if ($LASTEXITCODE -ne 0) {
        Write-Host "[BUILD] FAILED at $StageName (exit $LASTEXITCODE). Log: $logPath" -ForegroundColor Red
        exit $LASTEXITCODE
    }
}

# IP 阶段只在 ip_defs.tcl 里确有定义时运行；仅有 .xci（临时生成的 IP）不需要再跑。
function Test-IpStageNeeded {
    $defsPath = Join-Path $ProjectRoot 'scripts/ip_defs.tcl'
    if (Test-Path -LiteralPath $defsPath) {
        $defLines = Select-String -LiteralPath $defsPath -Pattern '\[dict\s+create' |
            Where-Object { $_.Line -notmatch '^\s*#' }
        if ($defLines) {
            return $true
        }
    }
    return $false
}

if (-not $OnlyProgram) {
    if (Test-IpStageNeeded) {
        Invoke-BuildStage -StageName 'ip' -TclScript 'ip.tcl'
    }
    Invoke-BuildStage -StageName 'synth' -TclScript 'synth.tcl'
    Invoke-BuildStage -StageName 'place' -TclScript 'place.tcl'
    Invoke-BuildStage -StageName 'route' -TclScript 'route.tcl'
    Invoke-BuildStage -StageName 'bitstream' -TclScript 'bitstream.tcl'
}

if ($OnlyProgram) {
    if ($BitFile) {
        $selectedPath = Resolve-BitFile $BitFile
    }
    else {
        $candidates = @(Get-BitstreamCandidates)
        if ($candidates.Count -eq 0) {
            throw "No .bit file found in $BitstreamDir. Run a build first, or pass -BitFile <path>."
        }
        $selected = Read-MenuSelection -Items $candidates -Title 'Select a bitstream to program' `
            -EmptyMessage '[PROGRAM] No bitstream to select.' `
            -SingleMessage '[PROGRAM] Only one bitstream found'
        if ($null -eq $selected) {
            Write-Host '[PROGRAM] Cancelled.' -ForegroundColor Yellow
            exit 0
        }
        $selectedPath = $selected.Path
    }

    Write-Host ("[PROGRAM] Bitstream: {0}" -f $selectedPath) -ForegroundColor Green
    Invoke-BuildStage -StageName 'program' -TclScript 'program.tcl' -TclArgs @($selectedPath)
}

Write-Host '[BUILD] done.' -ForegroundColor Green
exit 0
