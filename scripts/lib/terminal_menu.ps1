# terminal_menu.ps1 —— 终端单选菜单（select_tb.ps1 / build.ps1 共用）。
#
# 交互：↑/↓ 移动，Enter 确认，Esc 取消；只有一个候选且未强制显示时直接返回。
# 输入或输出被重定向时退化为编号输入，避免 ReadKey / Clear-Host 在非交互环境里失败。
#
# 条目可以是字符串，也可以是带下列属性的对象：
#   Label   显示文本（缺省用 Name，再缺省用对象本身）
#   Dimmed  为真时在菜单里淡化；重定向模式下追加 -DimmedSuffix

function Get-MenuItemLabel($Item) {
    if ($Item -is [string]) {
        return $Item
    }
    if ($Item.PSObject.Properties['Label']) {
        return $Item.Label
    }
    if ($Item.PSObject.Properties['Name']) {
        return $Item.Name
    }
    return [string]$Item
}

function Test-MenuItemDimmed($Item) {
    if ($Item -is [string]) {
        return $false
    }
    return [bool]($Item.PSObject.Properties['Dimmed'] -and $Item.Dimmed)
}

function Read-MenuSelection {
    param(
        [object[]]$Items,
        [string]$Title,
        [switch]$AlwaysShow,
        [string]$Notice = '',
        [string]$EmptyMessage = '[MENU] Nothing to select.',
        [string]$SingleMessage = '[MENU] Only one item found',
        [string]$DimmedSuffix = ''
    )

    if ($Items.Count -eq 0) {
        throw $EmptyMessage
    }
    if ($Items.Count -eq 1 -and -not $AlwaysShow) {
        Write-Host ("{0}: {1}" -f $SingleMessage, (Get-MenuItemLabel $Items[0]))
        return $Items[0]
    }

    if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) {
        Write-Host $Title
        if ($Notice) {
            Write-Host $Notice -ForegroundColor Green
        }
        for ($i = 0; $i -lt $Items.Count; $i++) {
            $label = Get-MenuItemLabel $Items[$i]
            $suffix = if (Test-MenuItemDimmed $Items[$i]) { $DimmedSuffix } else { '' }
            Write-Host ("  [{0}] {1}{2}" -f ($i + 1), $label, $suffix)
        }
        while ($true) {
            # Read-Host 在 pwsh -NonInteractive 下直接抛异常；Console.In 能读管道输入。
            Write-Host "Enter a number (1-$($Items.Count)), or press Enter to cancel: " -NoNewline
            try {
                $answer = [Console]::In.ReadLine()
            }
            catch {
                $answer = $null
            }
            if ($null -eq $answer -or [string]::IsNullOrWhiteSpace($answer)) {
                Write-Host ''
                return $null
            }
            $number = 0
            if ([int]::TryParse($answer.Trim(), [ref]$number) -and
                $number -ge 1 -and $number -le $Items.Count) {
                return $Items[$number - 1]
            }
            Write-Host 'Invalid selection; try again.' -ForegroundColor Yellow
        }
    }

    $index = 0
    while ($true) {
        Clear-Host
        if ($Notice) {
            Write-Host $Notice -ForegroundColor Green
            Write-Host ''
        }
        Write-Host $Title -ForegroundColor Cyan
        Write-Host ''
        for ($i = 0; $i -lt $Items.Count; $i++) {
            $label = Get-MenuItemLabel $Items[$i]
            if ($i -eq $index) {
                Write-Host ("  > {0}" -f $label) -ForegroundColor Black -BackgroundColor Cyan
            }
            elseif (Test-MenuItemDimmed $Items[$i]) {
                Write-Host ("    {0}" -f $label) -ForegroundColor DarkGray
            }
            else {
                Write-Host ("    {0}" -f $label)
            }
        }
        Write-Host ''
        Write-Host 'Use Up/Down to move, Enter to confirm, Esc to cancel.' -ForegroundColor DarkGray

        $key = [Console]::ReadKey($true)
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
