# STARTOVER —— 菜单选择清理分组，删除该组产物并补齐目录骨架。
#
#   运行后出现方向键菜单：
#     Build       build/、根目录游离文件、image/*.svg 与 *.jpg
#     Simulation  sim/、image/*.png
#     Report      REPORT/（pack_report.ps1 的产物）
#     All         以上三组
#     Exit        不做任何修改
#
#   选择后先列出完整清单，再要求输入 Y 确认；直接回车取消。
#   本脚本只有一个交互入口，不接受 -Group 参数。
#
#   LabReport/resource/image/ 按扩展名分工:*.svg 是 generate_svgs.ps1 从 RTL 静态
#   生成的端口图与网表图,*.jpg 是下板实拍图,都归 Build 组;*.png 是仿真波形的截图,
#   归 Sim 组。这条分界靠的是约定而不是结构 —— 以后真出现"仿真侧产出的 svg"(比如手画
#   的时序图),它会被误归到 Build 组。注意挪进 image/ 的子目录躲不掉:清理是 -Recurse 的,
#   子目录里的同名后缀文件照样会被删。真要留例外,得在下面分组表的 PurgePatterns 里加排除名单。
#
#   实拍图另说一句:它们不在版本控制里(/LabReport/resource/image/ 被 .gitignore 忽略),删掉找不回来。
#   好在本脚本每次都会列出完整清单并要 Y 确认,不会静默删。
#
#   从不触碰:src/、scripts/、.vscode/、.gitignore、README.md、LabReport/*.md、LabReport/resource/css/
#
#   执行前完整列出清单并要 Y 确认;直接回车即取消(取消则什么都不做,也不补骨架)。
#
# 为什么保留并补齐目录树:vivado 的 -log / -journal 是命令行参数,在 source tcl 之前
# 就要打开对应文件。目录不存在时 vivado 不会自建,只报 CRITICAL WARNING 然后以退出码
# 0 继续跑 —— 任务看起来成功,那一轮的日志却整个丢失。config.tcl 的 file mkdir 跑在
# 之后,救不了。根级通配只在项目根这一层匹配,不递归,不会误伤 src/ 或 build/ 内的
# 同名后缀文件。

param()

if ($args.Count -gt 0) {
    throw 'STARTOVER 不接受参数；请运行后从菜单选择清理分组。'
}

$ErrorActionPreference = 'Stop'

$ProjectRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))


# 每个分组的清理清单。三张表语义不同,分开写:
#   PurgeAllDirectories 清空目录内的全部文件,保留目录树
#   PurgePatterns       只清匹配指定通配符的文件,保留目录树
#   PurgeTrees          整棵删除
#   RootStrays          仅在项目根这一层匹配的文件名通配符
#   Skeleton            本组跑完后必须存在的目录骨架
function Get-GroupSpec([string]$Name) {
    switch ($Name) {
        'Build' {
            return @{
                PurgeAllDirectories = @('build')
                PurgePatterns       = @(
                    @{ Path = 'LabReport/resource/image'; Pattern = '*.svg' }
                    @{ Path = 'LabReport/resource/image'; Pattern = '*.jpg' }
                )
                PurgeTrees          = @('.Xil')
                RootStrays          = @(
                    'clockInfo.txt'
                    'dfx_runtime.txt'
                    'webtalk.*'
                    'vivado_pid*.str'
                    'hs_err_pid*.log'
                    '*.jou'
                    '*.log'
                    '*.str'
                    '*.rpt'
                    '*.dcp'
                )
                Skeleton            = @(
                    'build'
                    'LabReport/resource/image'
                )
            }
        }
        'Sim' {
            return @{
                PurgeAllDirectories = @('sim')
                PurgePatterns       = @(
                    @{ Path = 'LabReport/resource/image'; Pattern = '*.png' }
                )
                PurgeTrees          = @()
                RootStrays          = @()
                Skeleton            = @(
                    'sim'
                    'sim/logs'
                    'sim/run'
                    'sim/waves'
                    'sim/temp'
                    'LabReport/resource/image'
                )
            }
        }
        'Report' {
            # REPORT/ 整棵都是 pack_report.ps1 的产物,整棵删掉。
            # 这里必须用 PurgeTrees 而不是 PurgeAllDirectories —— 后者只删文件、保留
            # 目录树,而本分组的 Skeleton 是空的(没什么要补的),空目录就会一直杵在
            # 那儿,看起来像没清干净。
            return @{
                PurgeAllDirectories = @()
                PurgePatterns       = @()
                PurgeTrees          = @('REPORT')
                RootStrays          = @()
                Skeleton            = @()
            }
        }
        default {
            throw "Unknown group '$Name'; expected Build, Sim, Report or All."
        }
    }
}


function Resolve-ProjectPath([string]$PathText) {
    if ([System.IO.Path]::IsPathRooted($PathText)) {
        return [System.IO.Path]::GetFullPath($PathText)
    }
    return [System.IO.Path]::GetFullPath(
        (Join-Path $ProjectRoot $PathText)
    )
}

# 所有操作目标必须严格落在项目根之内,且不能是项目根本身。
function Assert-InsideProject([string]$PathText) {
    $full = [System.IO.Path]::GetFullPath($PathText)
    $rootWithSeparator = $ProjectRoot.TrimEnd('\') + '\'
    if (-not $full.StartsWith($rootWithSeparator, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to touch a path outside the project root.`n  path: $full`n  root: $ProjectRoot"
    }
    return $full
}

function Get-DisplayPath([string]$FullPath) {
    $root = $ProjectRoot.TrimEnd('\')
    if ($FullPath.Equals($root, [System.StringComparison]::OrdinalIgnoreCase)) {
        return '(project root)'
    }
    $prefix = $root + '\'
    if ($FullPath.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $FullPath.Substring($prefix.Length)
    }
    return $FullPath
}

function Initialize-OutputSkeleton {
    $created = @()
    $existed = @()

    foreach ($relative in $SkeletonDirectories) {
        $path = Assert-InsideProject (Resolve-ProjectPath $relative)
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            throw "Skeleton path exists but is a file, not a directory: $path"
        }
        if (Test-Path -LiteralPath $path -PathType Container) {
            $existed += $relative
            continue
        }
        New-Item -ItemType Directory -Force -Path $path | Out-Null
        if (-not (Test-Path -LiteralPath $path -PathType Container)) {
            throw "Failed to create skeleton directory: $path"
        }
        $created += $relative
    }

    Write-Host ''
    if ($SkeletonDirectories.Count -eq 0) {
        Write-Host "[STARTOVER/$ActiveGroup] This group needs no skeleton directories." -ForegroundColor Green
    }
    elseif ($created.Count -gt 0) {
        Write-Host "[STARTOVER/$ActiveGroup] Skeleton directories created: $($created.Count)" -ForegroundColor Green
        foreach ($relative in $created) {
            Write-Host "  + $relative"
        }
    }
    else {
        Write-Host "[STARTOVER/$ActiveGroup] All $($existed.Count) skeleton directories already existed." -ForegroundColor Green
    }
}


# ===== 1/3 选择分组并汇总清单 =====

# 菜单只负责选组；删除逻辑仍走下面的统一定义，选完还会列清单并要 Y 确认。
$menuItems = @(
    [pscustomobject]@{ Group = 'Build';  Name = 'Build';      Description = 'build/, root strays, image/*.svg and *.jpg' }
    [pscustomobject]@{ Group = 'Sim';    Name = 'Simulation'; Description = 'sim/, image/*.png' }
    [pscustomobject]@{ Group = 'Report'; Name = 'Report';     Description = 'REPORT/ delivery directory' }
    [pscustomobject]@{ Group = 'All';    Name = 'All';        Description = 'Build + Simulation + Report' }
    [pscustomobject]@{ Group = 'Exit';   Name = 'Exit';       Description = 'change nothing' }
)

function Read-CleanGroupNumbered {
    param([object[]]$Items)

    Write-Host 'STARTOVER cleanup groups:' -ForegroundColor Cyan
    for ($i = 0; $i -lt $Items.Count; $i++) {
        Write-Host ('  [{0}] {1,-11} {2}' -f ($i + 1), $Items[$i].Name, $Items[$i].Description)
    }

    while ($true) {
        $answer = Read-Host "Select a group (1-$($Items.Count)), or press Enter to cancel"
        if ([string]::IsNullOrWhiteSpace($answer)) {
            return $null
        }
        $index = 0
        if ([int]::TryParse($answer.Trim(), [ref]$index) -and
            $index -ge 1 -and $index -le $Items.Count) {
            return $Items[$index - 1]
        }
        Write-Host 'Invalid selection.' -ForegroundColor Yellow
    }
}

function Read-CleanGroupMenu {
    param([object[]]$Items)

    # 输入或输出被重定向时（管道、日志文件、无控制台宿主）用编号输入，
    # 避免 ReadKey / Clear-Host 在非交互环境里失败。
    if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) {
        return Read-CleanGroupNumbered -Items $Items
    }

    $index = 0
    while ($true) {
        Clear-Host
        Write-Host '================ STARTOVER ================' -ForegroundColor Cyan
        Write-Host 'Select a group to clean; the file list and a Y confirmation follow.'
        Write-Host ''
        for ($i = 0; $i -lt $Items.Count; $i++) {
            $line = '{0,-11} {1}' -f $Items[$i].Name, $Items[$i].Description
            if ($i -eq $index) {
                Write-Host "  > $line" -ForegroundColor Black -BackgroundColor Cyan
            }
            else {
                Write-Host "    $line"
            }
        }
        Write-Host ''
        Write-Host 'Up/Down to move, Enter to confirm, Esc to cancel.' -ForegroundColor DarkGray

        try {
            $key = [Console]::ReadKey($true)
        }
        catch {
            # 某些宿主没有可用控制台；退回编号输入，保证仍能选组。
            return Read-CleanGroupNumbered -Items $Items
        }
        switch ($key.Key) {
            ([ConsoleKey]::UpArrow) {
                $index = ($index - 1 + $Items.Count) % $Items.Count
            }
            ([ConsoleKey]::DownArrow) {
                $index = ($index + 1) % $Items.Count
            }
            ([ConsoleKey]::Enter) {
                Clear-Host
                return $Items[$index]
            }
            ([ConsoleKey]::Escape) {
                Clear-Host
                return $null
            }
        }
    }
}

$selection = Read-CleanGroupMenu -Items $menuItems
if (-not $selection -or $selection.Group -eq 'Exit') {
    Write-Host '[STARTOVER] Cancelled. Nothing was deleted and no directory was changed.' -ForegroundColor Green
    exit 0
}

$GroupNames = if ($selection.Group -eq 'All') { @('Build', 'Sim', 'Report') } else { @($selection.Group) }
$ActiveGroup = if ($selection.Group -eq 'All') { 'ALL' } else { $selection.Group.ToUpperInvariant() }

$PurgeAllDirectories = @()
$PurgePatternTargets = @()
$PurgeTreeDirectories = @()
$RootStrayPatterns = @()
$SkeletonDirectories = @()

foreach ($name in $GroupNames) {
    $spec = Get-GroupSpec $name
    $PurgeAllDirectories += $spec.PurgeAllDirectories
    $PurgePatternTargets += $spec.PurgePatterns
    $PurgeTreeDirectories += $spec.PurgeTrees
    $RootStrayPatterns += $spec.RootStrays
    $SkeletonDirectories += $spec.Skeleton
}

# 两组都含 LabReport/resource/image,去重;顺序无所谓,断言里会按路径处理。
# 注意 image 目录本身不会被清空,只有各组认领的扩展名被删,所以它出现在两组的骨架里是对的。
$PurgeAllDirectories = @($PurgeAllDirectories | Select-Object -Unique)
$PurgeTreeDirectories = @($PurgeTreeDirectories | Select-Object -Unique)
$RootStrayPatterns = @($RootStrayPatterns | Select-Object -Unique)
$SkeletonDirectories = @($SkeletonDirectories | Select-Object -Unique)

$PatternKeys = @{}
$DedupedPatternTargets = @()
foreach ($target in $PurgePatternTargets) {
    $key = "$($target.Path)|$($target.Pattern)".ToLowerInvariant()
    if (-not $PatternKeys.ContainsKey($key)) {
        $PatternKeys[$key] = $true
        $DedupedPatternTargets += $target
    }
}
$PurgePatternTargets = $DedupedPatternTargets

# ===== 2/3 只读盘点:算出完整待删清单 =====

$fileTargets = @{}      # FullName(小写)-> FileInfo,跨通配符去重
$treeTargets = @{}      # FullName(小写)-> DirectoryInfo
$missingTargets = @()

foreach ($relative in $PurgeAllDirectories) {
    $target = Assert-InsideProject (Resolve-ProjectPath $relative)
    if (Test-Path -LiteralPath $target -PathType Leaf) {
        throw "Expected a directory but found a file: $target"
    }
    if (-not (Test-Path -LiteralPath $target -PathType Container)) {
        $missingTargets += $relative
        continue
    }
    Get-ChildItem -LiteralPath $target -Recurse -File -Force | ForEach-Object {
        $fileTargets[$_.FullName.ToLowerInvariant()] = $_
    }
}

foreach ($patternTarget in $PurgePatternTargets) {
    $relative = $patternTarget.Path
    $target = Assert-InsideProject (Resolve-ProjectPath $relative)
    if (Test-Path -LiteralPath $target -PathType Leaf) {
        throw "Expected a directory but found a file: $target"
    }
    if (-not (Test-Path -LiteralPath $target -PathType Container)) {
        $missingTargets += $relative
        continue
    }
    # 这里刻意不用 -Filter:它由文件系统提供者实现,会把 8.3 短名一并拿来匹配,
    # '*.svg' 有可能命中长名里扩展名被截断的文件(比如 *.svgz)。-like 是 PowerShell
    # 侧对文件名的严格后缀匹配,才是"只看扩展名"的本意。
    Get-ChildItem -LiteralPath $target -Recurse -File -Force |
        Where-Object { $_.Name -like $patternTarget.Pattern } |
        ForEach-Object {
            $fileTargets[$_.FullName.ToLowerInvariant()] = $_
        }
}

foreach ($relative in $PurgeTreeDirectories) {
    $target = Assert-InsideProject (Resolve-ProjectPath $relative)
    if (Test-Path -LiteralPath $target -PathType Leaf) {
        throw "Expected a directory but found a file: $target"
    }
    if (-not (Test-Path -LiteralPath $target -PathType Container)) {
        $missingTargets += $relative
        continue
    }
    $item = Get-Item -LiteralPath $target -Force
    $treeTargets[$item.FullName.ToLowerInvariant()] = $item
}

foreach ($pattern in $RootStrayPatterns) {
    Get-ChildItem -LiteralPath $ProjectRoot -Filter $pattern -File -Force | ForEach-Object {
        $fileTargets[$_.FullName.ToLowerInvariant()] = $_
    }
}

$filesToDelete = @($fileTargets.Values | Sort-Object FullName)
$treesToDelete = @($treeTargets.Values | Sort-Object FullName)
# All 时 LabReport/resource/image 同时是 *.svg 和 *.png 两条 pattern 的 Path,
# 目录不存在的话会被登记两遍,这里去重,免得清单里打印两行一样的。
$missingTargets = @($missingTargets | Select-Object -Unique)


# ===== 3/3 列出清单,交给你确认 =====

$totalBytes = ($filesToDelete | Measure-Object -Property Length -Sum).Sum
if (-not $totalBytes) { $totalBytes = 0 }

Write-Host ''
Write-Host "[STARTOVER/$ActiveGroup] Selected group(s): $($GroupNames -join ', ')" -ForegroundColor Cyan
Write-Host '[STARTOVER] Project root' -ForegroundColor Cyan
Write-Host "  $ProjectRoot"
Write-Host ''
Write-Host "[STARTOVER/$ActiveGroup] Files to delete: $($filesToDelete.Count) ($([math]::Round($totalBytes / 1KB, 1)) KB total)"

foreach ($directoryGroup in ($filesToDelete | Group-Object { Split-Path -Parent $_.FullName } | Sort-Object Name)) {
    Write-Host ''
    Write-Host "  [$(Get-DisplayPath $directoryGroup.Name)]" -ForegroundColor Yellow
    foreach ($file in ($directoryGroup.Group | Sort-Object Name)) {
        Write-Host ('    {0,-44} {1,10} B' -f $file.Name, $file.Length)
    }
}

if ($treesToDelete.Count -gt 0) {
    Write-Host ''
    Write-Host '[STARTOVER] Directory trees to delete entirely:' -ForegroundColor Yellow
    foreach ($tree in $treesToDelete) {
        Write-Host "  $(Get-DisplayPath $tree.FullName)\  (session cache only; vivado recreates it)" -ForegroundColor Yellow
    }
}

if ($missingTargets.Count -gt 0) {
    Write-Host ''
    Write-Host '[STARTOVER] Skipped (not present):' -ForegroundColor DarkGray
    foreach ($missing in $missingTargets) {
        Write-Host "  $missing" -ForegroundColor DarkGray
    }
}

Write-Host ''
Write-Host '[STARTOVER] Never touched: src/, scripts/, .vscode/, .gitignore, README.md, LabReport/*.md, LabReport/resource/css/' -ForegroundColor DarkGray

if ($filesToDelete.Count -eq 0 -and $treesToDelete.Count -eq 0) {
    Write-Host ''
    Write-Host "[STARTOVER/$ActiveGroup] Nothing to delete; this group is already clean." -ForegroundColor Green
    Initialize-OutputSkeleton
    exit 0
}

Write-Host ''
$answer = Read-Host "[STARTOVER/$ActiveGroup] Delete the items listed above? Type Y to continue, any other input cancels"

$normalized = ''
if ($null -ne $answer) {
    $normalized = $answer.Trim().ToLowerInvariant()
}
if ($normalized -ne 'y' -and $normalized -ne 'yes') {
    Write-Host ''
    Write-Host '[STARTOVER] Cancelled. Nothing was deleted and no directory was changed.' -ForegroundColor Green
    exit 0
}


# ===== 删除前最后一次路径校验,执行,再回文件系统确认 =====

foreach ($file in $filesToDelete) { [void](Assert-InsideProject $file.FullName) }
foreach ($tree in $treesToDelete) { [void](Assert-InsideProject $tree.FullName) }

$failures = @()

foreach ($file in $filesToDelete) {
    try {
        Remove-Item -LiteralPath $file.FullName -Force -Confirm:$false -ErrorAction Stop
    }
    catch {
        $failures += "file  $($file.FullName)`n        $($_.Exception.Message)"
    }
}

foreach ($tree in $treesToDelete) {
    try {
        Remove-Item -LiteralPath $tree.FullName -Recurse -Force -Confirm:$false -ErrorAction Stop
    }
    catch {
        $failures += "dir   $($tree.FullName)`n        $($_.Exception.Message)"
    }
}

$survivors = @()
$survivors += @($filesToDelete | Where-Object { Test-Path -LiteralPath $_.FullName } | ForEach-Object { $_.FullName })
$survivors += @($treesToDelete | Where-Object { Test-Path -LiteralPath $_.FullName } | ForEach-Object { $_.FullName })

Write-Host ''
if ($survivors.Count -gt 0) {
    Write-Host "[STARTOVER/$ActiveGroup] $($survivors.Count) item(s) still exist after deletion:" -ForegroundColor Red
    foreach ($survivor in $survivors) {
        Write-Host "  $survivor" -ForegroundColor Red
    }
    if ($failures.Count -gt 0) {
        Write-Host ''
        Write-Host '[STARTOVER] Failure details:' -ForegroundColor Red
        foreach ($failure in $failures) {
            Write-Host "  $failure" -ForegroundColor Red
        }
    }
    Write-Host ''
    Write-Host '[STARTOVER] Cleanup incomplete; skeleton not created. Common cause: vivado still running and holding a log file.' -ForegroundColor Red
    exit 1
}

Write-Host "[STARTOVER/$ActiveGroup] Done. Deleted $($filesToDelete.Count) file(s) ($([math]::Round($totalBytes / 1KB, 1)) KB) and $($treesToDelete.Count) directory tree(s)." -ForegroundColor Green

Initialize-OutputSkeleton
