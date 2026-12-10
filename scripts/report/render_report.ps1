# render_report.ps1 —— 把 LabReport 顶层的 Markdown 渲染为 HTML 和 PDF。
#
# 默认行为：
#   - 自动发现 LabReport/ 下所有顶层 .md（空文件跳过）；
#   - HTML：pandoc --standalone --embed-resources，套用 resource/css/<theme>.css；
#   - PDF ：pandoc + xelatex/lualatex + ctexart（A4），图片默认缩放到文本宽度；
#   - Markdown 里的 SVG 图片先用本机 Edge 无头模式转成 PDF，再交给 LaTeX；
#     没有 Edge 时回退 rsvg-convert / Inkscape。
#
# 用法：
#   render_report.ps1                                  # 全部 Markdown，HTML + PDF
#   render_report.ps1 -Markdown 报告.md -Theme one-light
#   render_report.ps1 -NoPdf                           # 只出 HTML
#   render_report.ps1 -Markdown 报告.md -NumberSections
#   render_report.ps1 -HighlightStyle kate             # 换 PDF 代码高亮配色
#                                                      # 默认 scripts/report/one-light.theme
#
# 样式分工：
#   - HTML 的字体与代码高亮色由 resource/css/<theme>.css 决定；
#   - PDF 的字体由 scripts/report/report-fonts.tex 决定，
#     PDF 的代码高亮色由 -HighlightStyle 决定（pandoc 内置主题或 .theme 文件）。
#
# 输出写在 LabReport 顶层：<name>.html / <name>.pdf。
# PDF 会被 Report: Package Submission 直接收集。

[CmdletBinding()]
param(
    [string]$Markdown = '',
    [string]$Theme = 'one-light',
    [string]$HighlightStyle = '',
    [switch]$NoHtml,
    [switch]$NoPdf,
    [switch]$NoToc,
    [switch]$NumberSections
)

$ErrorActionPreference = 'Stop'

if ($NoHtml -and $NoPdf) {
    throw 'Both -NoHtml and -NoPdf were given; nothing to render.'
}

$ScriptsRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$ProjectRoot = [System.IO.Path]::GetFullPath((Join-Path $ScriptsRoot '..'))
$LabReportDir = Join-Path $ProjectRoot 'LabReport'
$CssDir = Join-Path $LabReportDir 'resource/css'
$LuaFilter = Join-Path $PSScriptRoot 'pandoc-fit-images.lua'
$FloatHereFilter = Join-Path $PSScriptRoot 'pandoc-float-here.lua'
$FloatPreamble = Join-Path $PSScriptRoot 'float-preamble.tex'
$FontPreamble = Join-Path $PSScriptRoot 'report-fonts.tex'
$DefaultHighlightTheme = Join-Path $PSScriptRoot 'one-light.theme'

if (-not $HighlightStyle) {
    $HighlightStyle = $DefaultHighlightTheme
}
# -HighlightStyle 可以给 pandoc 内置样式名，也可以给 .theme 文件路径。
if ($HighlightStyle -match '[\\/]|\.theme$') {
    if (-not (Test-Path -LiteralPath $HighlightStyle -PathType Leaf)) {
        throw "Highlight theme file not found: $HighlightStyle"
    }
    $HighlightStyle = [System.IO.Path]::GetFullPath($HighlightStyle)
}

if (-not (Test-Path -LiteralPath $LabReportDir -PathType Container)) {
    throw "LabReport directory not found: $LabReportDir"
}
if (-not (Test-Path -LiteralPath $LuaFilter -PathType Leaf)) {
    throw "Pandoc Lua filter not found: $LuaFilter"
}
if (-not $NoPdf -and -not (Test-Path -LiteralPath $FontPreamble -PathType Leaf)) {
    throw "PDF font preamble not found: $FontPreamble"
}

if (-not $NoHtml) {
    if (-not (Test-Path -LiteralPath $CssDir -PathType Container)) {
        throw "CSS directory not found: $CssDir"
    }
    $cssPath = Join-Path $CssDir "$Theme.css"
    if (-not (Test-Path -LiteralPath $cssPath -PathType Leaf)) {
        $available = @(Get-ChildItem -LiteralPath $CssDir -File -Filter '*.css' |
                Select-Object -ExpandProperty BaseName)
        throw "CSS theme '$Theme' not found. Available: $($available -join ', ')"
    }
}

$pandoc = Get-Command pandoc -ErrorAction SilentlyContinue
if (-not $pandoc) {
    throw 'pandoc not found on PATH.'
}

# pandoc 3.6+ 把 --highlight-style 改名为 --syntax-highlighting，旧版本不认识新名字。
$HighlightFlag = '--highlight-style'
if ((& $pandoc.Source --help 2>$null) -match '--syntax-highlighting') {
    $HighlightFlag = '--syntax-highlighting'
}

$pdfEngine = $null
if (-not $NoPdf) {
    foreach ($candidate in @('xelatex', 'lualatex')) {
        if (Get-Command $candidate -ErrorAction SilentlyContinue) {
            $pdfEngine = $candidate
            break
        }
    }
    if (-not $pdfEngine) {
        throw 'PDF rendering requires xelatex or lualatex on PATH.'
    }
}

function Get-EdgePath {
    $command = Get-Command msedge -ErrorAction SilentlyContinue
    if ($command -and $command.Source) {
        return $command.Source
    }

    foreach ($candidate in @(
            'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
            'C:\Program Files\Microsoft\Edge\Application\msedge.exe'
        )) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            return $candidate
        }
    }

    foreach ($key in @(
            'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe'
        )) {
        if (Test-Path -LiteralPath $key) {
            $value = (Get-ItemProperty -LiteralPath $key).'(default)'
            if ($value -and (Test-Path -LiteralPath $value -PathType Leaf)) {
                return $value
            }
        }
    }

    return $null
}

function Get-SvgAspectRatio {
    param([string]$SvgPath)

    $raw = Get-Content -LiteralPath $SvgPath -Raw
    if (-not $raw) {
        return 1.0
    }

    $tag = [regex]::Match($raw, '<svg\b[^>]*>', 'IgnoreCase').Value
    if (-not $tag) {
        return 1.0
    }

    $viewBox = [regex]::Match($tag, 'viewBox\s*=\s*["'']([^"'']+)["'']', 'IgnoreCase').Groups[1].Value
    if ($viewBox) {
        $parts = @($viewBox -split '[\s,]+' | Where-Object { $_ -ne '' })
        if ($parts.Count -ge 4) {
            $vw = [double]$parts[2]
            $vh = [double]$parts[3]
            if ($vw -gt 0 -and $vh -gt 0) {
                return $vh / $vw
            }
        }
    }

    $w = [regex]::Match($tag, 'width\s*=\s*["'']([0-9]*\.?[0-9]+)', 'IgnoreCase').Groups[1].Value
    $h = [regex]::Match($tag, 'height\s*=\s*["'']([0-9]*\.?[0-9]+)', 'IgnoreCase').Groups[1].Value
    if ($w -and $h -and [double]$w -gt 0) {
        return [double]$h / [double]$w
    }

    return 1.0
}

function Convert-SvgWithEdge {
    param(
        [string]$SvgPath,
        [string]$PdfPath,
        [string]$CacheDir,
        [string]$EdgePath
    )

    $svgName = 'src_' + [System.IO.Path]::GetFileNameWithoutExtension($PdfPath) + '.svg'
    $svgCopy = Join-Path $CacheDir $svgName
    Copy-Item -LiteralPath $SvgPath -Destination $svgCopy -Force

    $ratio = Get-SvgAspectRatio -SvgPath $SvgPath
    if ($ratio -le 0) { $ratio = 1.0 }

    # 保持图片完整：页面高度按比例走，不向下 clamp；只有超过 Edge 单页上限时才
    # 反过来缩小页面宽度，绝不裁掉图的一部分。
    $maxPageHeight = 5000.0
    $pageWidth = 240.0
    $pageHeight = $pageWidth * $ratio
    if ($pageHeight -gt $maxPageHeight) {
        $pageHeight = $maxPageHeight
        $pageWidth = [math]::Round($pageHeight / $ratio, 1)
    }
    if ($pageHeight -lt 20) { $pageHeight = 20 }

    $htmlPath = Join-Path $CacheDir ([System.IO.Path]::GetFileNameWithoutExtension($PdfPath) + '.html')
    $html = @"
<!doctype html>
<html><head><meta charset="utf-8"><style>
@page { size: ${pageWidth}mm ${pageHeight}mm; margin: 0; }
html, body { margin: 0; padding: 0; overflow: hidden; }
img { display: block; width: 100%; height: auto; }
</style></head><body><img src="$svgName"></body></html>
"@
    Set-Content -LiteralPath $htmlPath -Value $html -Encoding utf8

    $profile = Join-Path $env:TEMP ('render_edge_' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $profile | Out-Null

    $uri = ([System.Uri]$htmlPath).AbsoluteUri
    $edgeArgs = @(
        '--headless=new',
        '--disable-gpu',
        '--no-sandbox',
        '--no-first-run',
        '--no-default-browser-check',
        "--user-data-dir=$profile",
        '--allow-file-access-from-files',
        '--no-pdf-header-footer',
        '--virtual-time-budget=15000',
        "--print-to-pdf=$PdfPath",
        $uri
    )

    $created = $false
    try {
        # Edge 的启动器会先退出、由子进程异步写 PDF，所以轮询文件大小，
        # 连续两次稳定且非零才认为写完。
        & $EdgePath @edgeArgs 2>&1 | Out-Null
        $lastSize = -1
        $stable = 0
        for ($i = 0; $i -lt 150; $i++) {
            if (Test-Path -LiteralPath $PdfPath) {
                $size = (Get-Item -LiteralPath $PdfPath).Length
                if ($size -gt 0 -and $size -eq $lastSize) { $stable++ }
                else { $stable = 0 }
                $lastSize = $size
                if ($stable -ge 2) {
                    $created = $true
                    break
                }
            }
            Start-Sleep -Milliseconds 200
        }
    }
    finally {
        Remove-Item -LiteralPath $profile -Recurse -Force -ErrorAction SilentlyContinue
    }

    return $created
}

function Convert-SvgToPdf {
    param(
        [string]$SvgPath,
        [string]$PdfPath,
        [string]$CacheDir,
        [string]$EdgePath
    )

    Remove-Item -LiteralPath $PdfPath -Force -ErrorAction SilentlyContinue

    if ($EdgePath) {
        try {
            if (Convert-SvgWithEdge -SvgPath $SvgPath -PdfPath $PdfPath -CacheDir $CacheDir -EdgePath $EdgePath) {
                return
            }
        }
        catch {
            Write-Warning "Edge SVG conversion failed for $SvgPath : $($_.Exception.Message)"
        }
        Remove-Item -LiteralPath $PdfPath -Force -ErrorAction SilentlyContinue
    }

    $rsvg = Get-Command rsvg-convert -ErrorAction SilentlyContinue
    if ($rsvg) {
        & $rsvg.Source -f pdf -o $PdfPath $SvgPath
        if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $PdfPath)) {
            return
        }
        Remove-Item -LiteralPath $PdfPath -Force -ErrorAction SilentlyContinue
    }

    $inkscape = Get-Command inkscape -ErrorAction SilentlyContinue
    if ($inkscape) {
        & $inkscape.Source $SvgPath --export-filename=$PdfPath
        if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $PdfPath)) {
            return
        }
        Remove-Item -LiteralPath $PdfPath -Force -ErrorAction SilentlyContinue
    }

    throw "No SVG-to-PDF converter succeeded (Edge, rsvg-convert or Inkscape): $SvgPath"
}

# ---- 发现 Markdown ----

$markdownItems = @()
if ($Markdown) {
    $markdownPath = $Markdown
    if (-not [System.IO.Path]::IsPathRooted($markdownPath)) {
        $fromCwd = Join-Path (Get-Location) $Markdown
        if (Test-Path -LiteralPath $fromCwd -PathType Leaf) {
            $markdownPath = $fromCwd
        }
        else {
            $markdownPath = Join-Path $LabReportDir $Markdown
        }
    }
    if (-not (Test-Path -LiteralPath $markdownPath -PathType Leaf)) {
        throw "Markdown file not found: $markdownPath"
    }
    $markdownItems = @(Get-Item -LiteralPath $markdownPath)
}
else {
    $markdownItems = @(Get-ChildItem -LiteralPath $LabReportDir -File -Filter '*.md' |
            Where-Object { $_.Name -notlike '.render_*.md' } |
            Sort-Object Name)
}

if ($markdownItems.Count -eq 0) {
    Write-Warning "No Markdown files found directly under $LabReportDir."
    exit 0
}

$edgePath = $null
if (-not $NoPdf) {
    $edgePath = Get-EdgePath
    if (-not $edgePath) {
        Write-Warning 'Microsoft Edge not found; SVG conversion will fall back to rsvg-convert/Inkscape.'
    }
}

$pdfinfo = $null
if (-not $NoPdf) {
    $pdfinfo = Get-Command pdfinfo -ErrorAction SilentlyContinue
    if (-not $pdfinfo) {
        Write-Warning 'pdfinfo not found; PDF page-count validation will be skipped.'
    }
}

$failures = @()
$previousLocation = Get-Location

foreach ($mdItem in $markdownItems) {
    if ($mdItem.Length -eq 0) {
        Write-Warning "Skip empty Markdown: $($mdItem.Name)"
        continue
    }

    $simpleName = $mdItem.Name
    $baseName = [System.IO.Path]::GetFileNameWithoutExtension($simpleName)
    $mdDir = Split-Path -Parent $mdItem.FullName
    $runId = [guid]::NewGuid().ToString('N')

    $htmlTarget = Join-Path $LabReportDir "$baseName.html"
    $pdfTarget = Join-Path $LabReportDir "$baseName.pdf"
    $htmlTempName = ".render_$runId.html"
    $pdfTempName = ".render_$runId.pdf"
    $tempMdName = ".render_$runId.md"
    $cacheDir = Join-Path $LabReportDir ".render_cache_$runId"
    $cacheRelative = ".render_cache_$runId"

    Write-Host ""
    Write-Host "[RENDER] $simpleName" -ForegroundColor Cyan

    try {
        Set-Location $LabReportDir

        if (-not $NoHtml) {
            $htmlArgs = @(
                $mdItem.FullName,
                '-o', $htmlTempName,
                '--standalone',
                '--embed-resources',
                '--mathml',
                '--css', "resource/css/$Theme.css",
                '--lua-filter', $LuaFilter,
                '--metadata', 'lang=zh-CN'
            )
            if (-not $NoToc) {
                $htmlArgs += '--toc'
            }
            if ($NumberSections) {
                $htmlArgs += '--number-sections'
            }

            & $pandoc.Source @htmlArgs
            if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath (Join-Path $LabReportDir $htmlTempName))) {
                throw "HTML rendering failed: $simpleName"
            }
            Move-Item -LiteralPath (Join-Path $LabReportDir $htmlTempName) -Destination $htmlTarget -Force
            Write-Host "  HTML: $htmlTarget" -ForegroundColor Green
        }

        if (-not $NoPdf) {
            New-Item -ItemType Directory -Force -Path $cacheDir | Out-Null

            $content = Get-Content -LiteralPath $mdItem.FullName -Raw
            $svgMap = @{}
            $svgState = @{ index = 0 }

            # 把 SVG 图片引用改写成已转换的 PDF。支持内联图片、尖括号路径、
            # 单/双引号/括号 title、#fragment、?query 和 %20；引用式图片通过
            # 下面的 link definition 处理。SVG 请用标准 Markdown 图片语法。
            $inlinePattern = '(?i)(!\[[^\]]*\]\()(<[^>]+\.svg(?:\?[^>]*)?>|[^)\s]+\.svg(?:[?#][^)\s]*)?)(\s+(?:"[^"]*"|''[^'']*''|\([^)]*\)))?(\))'

            $content = [regex]::Replace($content, $inlinePattern, {
                    param($match)

                    $rawPath = $match.Groups[2].Value
                    if ($svgMap.ContainsKey($rawPath)) {
                        $converted = $svgMap[$rawPath]
                    }
                    else {
                        $cleanPath = $rawPath.Trim()
                        if ($cleanPath.StartsWith('<') -and $cleanPath.EndsWith('>')) {
                            $cleanPath = $cleanPath.Substring(1, $cleanPath.Length - 2)
                        }
                        $cleanPath = $cleanPath -replace '[?#].*$', ''
                        $cleanPath = [System.Uri]::UnescapeDataString($cleanPath)

                        if ([System.IO.Path]::IsPathRooted($cleanPath)) {
                            $svgPath = $cleanPath
                        }
                        else {
                            $svgPath = Join-Path $mdDir $cleanPath
                        }

                        if (-not (Test-Path -LiteralPath $svgPath -PathType Leaf)) {
                            throw "SVG image not found: $svgPath"
                        }

                        $svgState.index++
                        $convertedName = "svg_$($svgState.index).pdf"
                        $pdfPath = Join-Path $cacheDir $convertedName
                        Convert-SvgToPdf -SvgPath $svgPath -PdfPath $pdfPath -CacheDir $cacheDir -EdgePath $edgePath
                        $converted = "$cacheRelative/$convertedName"
                        $svgMap[$rawPath] = $converted
                    }

                    return $match.Groups[1].Value + $converted + $match.Groups[3].Value + $match.Groups[4].Value
                })

            $definitionPattern = '(?im)^([ \t]*\[[^\]]+\]:[ \t]*)(<[^>]+\.svg(?:\?[^>]*)?>|[^\s]+\.svg)([ \t]+[^\r\n]*)?\r?$'
            $content = [regex]::Replace($content, $definitionPattern, {
                    param($match)

                    $rawPath = $match.Groups[2].Value
                    if ($svgMap.ContainsKey($rawPath)) {
                        $converted = $svgMap[$rawPath]
                    }
                    else {
                        $cleanPath = $rawPath.Trim()
                        if ($cleanPath.StartsWith('<') -and $cleanPath.EndsWith('>')) {
                            $cleanPath = $cleanPath.Substring(1, $cleanPath.Length - 2)
                        }
                        $cleanPath = $cleanPath -replace '[?#].*$', ''
                        $cleanPath = [System.Uri]::UnescapeDataString($cleanPath)

                        if ([System.IO.Path]::IsPathRooted($cleanPath)) {
                            $svgPath = $cleanPath
                        }
                        else {
                            $svgPath = Join-Path $mdDir $cleanPath
                        }

                        if (-not (Test-Path -LiteralPath $svgPath -PathType Leaf)) {
                            throw "SVG image not found: $svgPath"
                        }

                        $svgState.index++
                        $convertedName = "svg_$($svgState.index).pdf"
                        $pdfPath = Join-Path $cacheDir $convertedName
                        Convert-SvgToPdf -SvgPath $svgPath -PdfPath $pdfPath -CacheDir $cacheDir -EdgePath $edgePath
                        $converted = "$cacheRelative/$convertedName"
                        $svgMap[$rawPath] = $converted
                    }

                    return $match.Groups[1].Value + $converted + $match.Groups[3].Value
                })

            Set-Content -LiteralPath (Join-Path $LabReportDir $tempMdName) -Value $content -Encoding utf8 -NoNewline

            $pdfArgs = @(
                $tempMdName,
                '-o', $pdfTempName,
                "--pdf-engine=$pdfEngine",
                '--top-level-division=section',
                '-V', 'documentclass=ctexart',
                '-V', 'papersize=a4',
                '-V', 'geometry:margin=2.5cm',
                '-V', 'fontsize=11pt',
                '-V', 'linestretch=1.2',
                '-V', 'colorlinks=true',
                '-V', 'linkcolor=blue',
                '-V', 'urlcolor=blue',
                $HighlightFlag, $HighlightStyle,
                '--lua-filter', $LuaFilter,
                '--lua-filter', $FloatHereFilter,
                '-H', $FloatPreamble,
                '-H', $FontPreamble,
                '--pdf-engine-opt=-interaction=nonstopmode'
            )
            if (-not $NoToc) {
                $pdfArgs += '--toc'
            }
            if ($NumberSections) {
                $pdfArgs += '--number-sections'
            }

            & $pandoc.Source @pdfArgs
            if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath (Join-Path $LabReportDir $pdfTempName))) {
                throw "PDF rendering failed: $simpleName"
            }

            if ($pdfinfo) {
                $infoText = (& $pdfinfo.Source (Join-Path $LabReportDir $pdfTempName) 2>$null) -join "`n"
                if ($LASTEXITCODE -ne 0 -or $infoText -notmatch 'Pages:\s+[1-9]') {
                    throw "PDF validation failed (no pages): $simpleName"
                }
            }

            Move-Item -LiteralPath (Join-Path $LabReportDir $pdfTempName) -Destination $pdfTarget -Force
            Write-Host "  PDF : $pdfTarget" -ForegroundColor Green
        }
    }
    catch {
        $failures += "$simpleName : $($_.Exception.Message)"
        Write-Host "  FAILED: $($_.Exception.Message)" -ForegroundColor Red
    }
    finally {
        Set-Location $previousLocation
        foreach ($tempName in @($tempMdName, $htmlTempName, $pdfTempName)) {
            Remove-Item -LiteralPath (Join-Path $LabReportDir $tempName) -Force -ErrorAction SilentlyContinue
        }
        Remove-Item -LiteralPath $cacheDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-Host ""
if ($failures.Count -gt 0) {
    Write-Host '[RENDER] Failed:' -ForegroundColor Red
    foreach ($failure in $failures) {
        Write-Host "  - $failure" -ForegroundColor Red
    }
    exit 1
}

Write-Host '[RENDER] Done.' -ForegroundColor Green
exit 0
