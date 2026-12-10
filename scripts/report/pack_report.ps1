# pack_report.ps1 —— 按实验要求里的「文件提交格式」把项目打包到项目根目录的 REPORT/ 下。
#
# 只做拷贝和组装,不生成任何东西 —— 实验报告 PDF 要导出好,本脚本不负责转格式。
# 缺件不中断执行,最后统一汇总
#
# 产物结构:
#
#   REPORT/
#   ├── syn_counter/                    要求里的「工程」占位符 → 项目根目录名
#   │   ├── syn_counter.xpr             Vivado 工程文件
#   │   ├── syn_counter.srcs/
#   │   │   ├── sources_1/new/*.v       ← src/rtl        (「sources 文件夹」)
#   │   │   ├── sim_1/new/*.sv          ← src/testbench  (「sim 文件夹」)
#   │   │   └── constrs_1/new/*.xdc     ← src/constraints(「constrs 文件夹」)
#   │   └── supporting-data/            ← 要求里的「其余文件夹」,放支撑材料
#   │       ├── images/                 报告里引用的插图
#   │       ├── simulation/             波形库、波形配置、仿真日志
#   │       ├── implementation-reports/ 时序/资源/功耗/DRC 报告
#   │       └── bitstream/              比特流（有就拷）
#   └── <报告文件名>.pdf                ← LabReport/ 顶层的 PDF,文件名照搬不做重命名
#
# GUI 工程由 scripts/report/make_gui_project.tcl 现造(见该文件头部的说明),每次打包都从src/ 重新生成。
#
# 关于覆盖:REPORT/ 整个是本脚本的产物,每次运行无条件清掉重建,不询问。
#

$ErrorActionPreference = 'Stop'

$ScriptsRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$ProjectRoot = [System.IO.Path]::GetFullPath((Join-Path $ScriptsRoot '..'))
# 工程名取项目文件夹名,不写死 —— 复制 scripts/ 到别的项目照样能用。
$ProjectName = Split-Path -Leaf $ProjectRoot
$ReportRoot = Join-Path $ProjectRoot 'REPORT'
$PackageRoot = Join-Path $ReportRoot $ProjectName
$DataRoot = Join-Path $PackageRoot 'supporting-data'


# 支撑材料的拷贝单元:From 是项目内相对路径,To 是 supporting-data/ 下的子目录,
# Match 限定只拷这些通配符(留空表示整个目录原样搬)。
# Required 为真表示一个都没匹配到就记警告。
# PreserveTree 为真时保留 From 下的子目录结构(比如自己按类别整理的插图)。
$DataUnits = @(
    @{ From = 'LabReport/resource/image'; To = 'images';                 Label = '报告插图'; Required = $true;  Match = @(); PreserveTree = $true }
    @{ From = 'sim/waves';                To = 'simulation';             Label = '仿真波形库'; Required = $true;  Match = @('*.wdb') }
    @{ From = 'sim/waves';                To = 'simulation';             Label = '波形窗口配置'; Required = $false; Match = @('*.wcfg') }
    @{ From = 'sim/run';                  To = 'simulation';             Label = '波形窗口配置'; Required = $false; Match = @('*.wcfg') }
    @{ From = 'sim/logs';                 To = 'simulation';             Label = '仿真日志'; Required = $true;  Match = @('sim.log', 'sim_summary.log', '*_xvlog.log', '*_xvlog_sv.log', '*_xvlog_ip.log', '*_xvlog_ip_sv.log', '*_xvhdl_ip.log', '*_tb_compile.log', '*_xelab.log', '*_xsim.log') }
    @{ From = 'build/reports';            To = 'implementation-reports'; Label = '实现报告'; Required = $true;  Match = @('*.rpt') }
    @{ From = 'build/bitstream';          To = 'bitstream';              Label = '比特流';   Required = $false; Match = @('*.bit') }
)

# 工程骨架:判断标准是"目录里有该类文件",不是"目录存在" —— 空目录照样造不出工程,
# 真让它跑到 make_gui_project.tcl 里才报错的话,会先建出一个空壳 .xpr 再退出。
# BlocksProject 为真表示缺了就不去调 tcl(那两项 tcl 自己也会 error 拒绝);
# testbench 缺了只是交付不完整,tcl 仍能建出一个 sim_1 为空的工程,所以不拦。
$ProjectSkeleton = @(
    @{ Path = 'src/rtl';         Label = 'RTL 源文件'; Extensions = @('.v', '.sv'); BlocksProject = $true }
    @{ Path = 'src/testbench';   Label = 'testbench';  Extensions = @('.v', '.sv'); BlocksProject = $false }
    @{ Path = 'src/constraints'; Label = '引脚约束';   Extensions = @('.xdc');     BlocksProject = $true }
)

# 交付目录顶层的实验报告:只认 LabReport/ 第一层的 PDF,拷过去保持原文件名。
$ReportSourceDirectory = 'LabReport'
$ReportPattern = '*.pdf'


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
    $prefix = $root + '\'
    if ($FullPath.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $FullPath.Substring($prefix.Length)
    }
    return $FullPath
}

$warnings = @()
$notes = @()
$copiedFiles = @()

function Add-Warning([string]$Message) {
    $script:warnings += $Message
}

# 往 supporting-data/ 下搬一个拷贝单元。
function Copy-DataUnit($Unit) {
    $source = Resolve-ProjectPath $Unit.From
    $destination = Assert-InsideProject (Join-Path $DataRoot $Unit.To)

    if (-not (Test-Path -LiteralPath $source -PathType Container)) {
        if ($Unit.Required) {
            Add-Warning "$($Unit.Label): 缺少 $($Unit.From)/"
        }
        return
    }

    $items = @(Get-ChildItem -LiteralPath $source -Recurse -File -Force)
    if ($Unit.Match.Count -gt 0) {
        $items = @($items | Where-Object {
                $name = $_.Name
                @($Unit.Match | Where-Object { $name -like $_ }).Count -gt 0
            })
    }

    if ($items.Count -eq 0) {
        if ($Unit.Required) {
            Add-Warning "$($Unit.Label): $($Unit.From)/ 下没有可交付的文件"
        }
        return
    }

    New-Item -ItemType Directory -Force -Path $destination | Out-Null
    foreach ($item in $items) {
        if ($Unit.ContainsKey('PreserveTree') -and $Unit.PreserveTree) {
            $relative = $item.FullName.Substring($source.Length).TrimStart(
                [System.IO.Path]::DirectorySeparatorChar,
                [System.IO.Path]::AltDirectorySeparatorChar
            )
            $target = Join-Path $destination $relative
            $parent = Split-Path -Parent $target
            if ($parent) {
                New-Item -ItemType Directory -Force -Path $parent | Out-Null
            }
        }
        else {
            $target = Join-Path $destination $item.Name
        }
        Copy-Item -LiteralPath $item.FullName -Destination $target -Force
        $script:copiedFiles += $target
    }
}


# ===== 1/5 盘点:上次的产物有哪些 =====

if (-not (Test-Path -LiteralPath $ProjectRoot -PathType Container)) {
    throw "Project root not found: $ProjectRoot"
}

$staleFiles = @()
if (Test-Path -LiteralPath $ReportRoot -PathType Container) {
    $staleFiles = @(Get-ChildItem -LiteralPath $ReportRoot -Recurse -File -Force |
            Sort-Object FullName -Unique)
}

$missingSkeleton = @()
foreach ($item in $ProjectSkeleton) {
    $skeletonPath = Resolve-ProjectPath $item.Path
    $skeletonFiles = @()
    if (Test-Path -LiteralPath $skeletonPath -PathType Container) {
        $skeletonFiles = @(Get-ChildItem -LiteralPath $skeletonPath -File -Force |
                Where-Object { $item.Extensions -contains $_.Extension.ToLowerInvariant() })
    }
    if ($skeletonFiles.Count -eq 0) {
        $missingSkeleton += $item
    }
}
$blockedSkeleton = @($missingSkeleton | Where-Object { $_.BlocksProject })


# ===== 2/5 覆盖确认 =====

Write-Host ''
Write-Host '[PACK] Project root : ' -NoNewline -ForegroundColor Cyan
Write-Host $ProjectRoot
Write-Host '[PACK] Output root  : ' -NoNewline -ForegroundColor Cyan
Write-Host $ReportRoot
Write-Host "[PACK] Project name : $ProjectName  (.xpr 与工程目录都用它)"

if ($staleFiles.Count -gt 0) {
    Write-Host ''
    Write-Host "[PACK] REPORT/ already holds $($staleFiles.Count) file(s); rebuilding it from scratch" -ForegroundColor Yellow
}


# ===== 3/5 清掉上次的产物 =====

if (Test-Path -LiteralPath $ReportRoot -PathType Container) {
    [void](Assert-InsideProject $ReportRoot)
    Remove-Item -LiteralPath $ReportRoot -Recurse -Force -Confirm:$false
    if (Test-Path -LiteralPath $ReportRoot) {
        throw "Failed to clear $ReportRoot. Close anything holding files under it and retry."
    }
}

New-Item -ItemType Directory -Force -Path $ReportRoot | Out-Null


# ===== 4/5 造 Vivado GUI 工程 =====

if ($missingSkeleton.Count -gt 0) {
    foreach ($missing in $missingSkeleton) {
        Add-Warning "$($missing.Label): $($missing.Path)/ 下没有 $($missing.Extensions -join ' / ') 文件"
    }
}

if ($blockedSkeleton.Count -gt 0) {
    $notes += 'GUI 工程: 未生成(RTL 或约束缺失,建出来也是个空壳)。补齐后重跑本脚本'
}
else {
    $guiProjectScript = Join-Path $PSScriptRoot 'make_gui_project.tcl'
    if (-not (Test-Path -LiteralPath $guiProjectScript -PathType Leaf)) {
        Add-Warning "GUI 工程: 找不到 $guiProjectScript"
    }
    else {
        $packLogDirectory = Resolve-ProjectPath 'build/logs'
        New-Item -ItemType Directory -Force -Path $packLogDirectory | Out-Null

        $vivado = Get-Command vivado -ErrorAction SilentlyContinue
        if (-not $vivado) {
            Add-Warning 'GUI 工程: 没找到 vivado 命令,无法生成 .xpr —— 请把 Vivado 的 bin 加进 PATH'
        }
        else {
            Write-Host ''
            Write-Host '[PACK] Creating Vivado GUI project...' -ForegroundColor Cyan

            # vivado 会往"当前工作目录"扔运行时文件:实测 create_project 会在那里留下
            # dfx_runtime.txt,而 -log / -journal 只管得住日志和 journal。所以把它的
            # 工作目录从项目根挪到 build/temp/,让这类零碎落进本来就随时可清的临时区。
            # 传给它的路径都是绝对的(config.tcl 用 [info script] 算出 PROJECT_DIR),
            # 换工作目录不影响任何东西。
            $vivadoWorkingDirectory = Resolve-ProjectPath 'build/temp'
            New-Item -ItemType Directory -Force -Path $vivadoWorkingDirectory | Out-Null

            Push-Location $vivadoWorkingDirectory
            try {
                & $vivado.Source -mode batch `
                    -source $guiProjectScript `
                    -log (Join-Path $packLogDirectory 'pack_report.log') `
                    -journal (Join-Path $packLogDirectory 'pack_report.jou')
                $vivadoExitCode = $LASTEXITCODE
            }
            finally {
                Pop-Location
            }

            if ($vivadoExitCode -ne 0) {
                Add-Warning "GUI 工程: vivado 退出码 $vivadoExitCode,工程可能没建完 —— 看 build/logs/pack_report.log"
            }
        }
    }
}


# ===== 5/5 搬支撑材料与实验报告,然后汇总 =====

New-Item -ItemType Directory -Force -Path $DataRoot | Out-Null

Write-Host ''
Write-Host '[PACK] Copying supporting material...'
foreach ($unit in $DataUnits) {
    Copy-DataUnit $unit
}

# 实验报告:要求里写的是「实验报告.pdf」,放在交付目录顶层,文件名保持源文件的样子。
$reportSource = Resolve-ProjectPath $ReportSourceDirectory

if (-not (Test-Path -LiteralPath $reportSource -PathType Container)) {
    Add-Warning "实验报告: 找不到 $ReportSourceDirectory/ —— 报告文件无处可取"
}
else {
    $reportFiles = @(Get-ChildItem -LiteralPath $reportSource -Filter $ReportPattern -File -Force |
            Where-Object { $_.Length -gt 0 -and $_.Name -notlike '.render_*' })

    if ($reportFiles.Count -eq 0) {
        Add-Warning "实验报告: $ReportSourceDirectory/ 顶层没有 .pdf —— 要求里交的是 实验报告.pdf,先把报告导出成 PDF 再重跑一次"
    }
    else {
        foreach ($file in $reportFiles) {
            $target = Join-Path $ReportRoot $file.Name
            Copy-Item -LiteralPath $file.FullName -Destination $target -Force
            $copiedFiles += $target
        }
        if ($reportFiles.Count -gt 1) {
            $notes += "实验报告: $ReportSourceDirectory/ 顶层有 $($reportFiles.Count) 个 pdf,都拷进去了 —— 只想要一个的话把多余的先挪走"
        }
    }
}

$notes += '「其余文件夹」: 要求原文指的是 GUI 工程里 .cache/.runs 这类目录,本项目不含;这里改为放支撑材料(报告插图、仿真波形与日志、实现报告、比特流)'
$notes += '演示视频: 不在本脚本职责内'


Write-Host ''
Write-Host ("[PACK] Copied {0} file(s) into {1}" -f $copiedFiles.Count, (Get-DisplayPath $ReportRoot)) -ForegroundColor Green

if (Test-Path -LiteralPath $ReportRoot -PathType Container) {
    $allFiles = @(Get-ChildItem -LiteralPath $ReportRoot -Recurse -File -Force)
    $byDirectory = $allFiles | Group-Object { Split-Path -Parent $_.FullName } | Sort-Object Name
    foreach ($group in $byDirectory) {
        Write-Host ''
        Write-Host "  [$(Get-DisplayPath $group.Name)]" -ForegroundColor Cyan
        foreach ($file in ($group.Group | Sort-Object Name)) {
            Write-Host "    $($file.Name)"
        }
    }
}

if ($notes.Count -gt 0) {
    Write-Host ''
    Write-Host '[PACK] Notes:' -ForegroundColor DarkGray
    foreach ($note in $notes) {
        Write-Host "  - $note" -ForegroundColor DarkGray
    }
}

if ($warnings.Count -gt 0) {
    Write-Host ''
    Write-Host "[PACK] $($warnings.Count) item(s) missing or incomplete:" -ForegroundColor Red
    foreach ($warning in $warnings) {
        Write-Host "  ! $warning" -ForegroundColor Red
    }
    Write-Host ''
    Write-Host '[PACK] The package was still produced; the items above are what a grader would find missing.' -ForegroundColor Yellow
    exit 0
}

Write-Host ''
Write-Host '[PACK] Done. Nothing is missing.' -ForegroundColor Green
