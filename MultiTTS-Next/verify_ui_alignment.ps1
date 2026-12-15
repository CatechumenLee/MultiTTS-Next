#Requires -Version 7.0
param(
    [string]$Device = '127.0.0.1:16384',
    [string]$OutputDirectory = (Join-Path (Split-Path -Parent $PSScriptRoot) 'scratch'),
    [string]$AdbPath = $env:MULTITTS_ADB_PATH
)

$ErrorActionPreference = 'Stop'
$Package = 'com.multitts.next'
$Tabs = [ordered]@{
    '声音' = @('MultiTTS Next', '全部声线')
    '工坊' = @('配音工坊')
    '引擎' = @('引擎扩展')
    '设置' = @('设置')
}
$ThemeNames = @('跟随系统', '浅色', '极夜深色')
if (-not $AdbPath) {
    $SdkCandidates = @($env:ANDROID_HOME, $env:ANDROID_SDK_ROOT,
        (Join-Path (Split-Path -Parent $PSScriptRoot) '.android-sdk'))
    if ($env:LOCALAPPDATA) { $SdkCandidates += Join-Path $env:LOCALAPPDATA 'Android/Sdk' }
    $AdbPath = $SdkCandidates | Where-Object { $_ } |
        ForEach-Object { Join-Path $_ 'platform-tools/adb.exe' } |
        Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
    if (-not $AdbPath) {
        $AdbPath = (Get-Command adb.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
    }
}
if ($AdbPath) { $Adb = (Resolve-Path -LiteralPath $AdbPath).Path }

function Invoke-Adb {
    param([string[]]$Arguments, [string]$PngPath)

    $start = [Diagnostics.ProcessStartInfo]::new($Adb)
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.StandardOutputEncoding = [Text.Encoding]::UTF8
    $start.StandardErrorEncoding = [Text.Encoding]::UTF8
    foreach ($argument in $Arguments) { $start.ArgumentList.Add($argument) }

    $process = [Diagnostics.Process]::Start($start)
    $file = $null
    try {
        $stderr = $process.StandardError.ReadToEndAsync()
        if ($PngPath) {
            $file = [IO.File]::Create($PngPath)
            $stdout = $process.StandardOutput.BaseStream.CopyToAsync($file)
        } else {
            $stdout = $process.StandardOutput.ReadToEndAsync()
        }
        if (-not $process.WaitForExit(20000)) {
            $process.Kill()
            throw "ADB 命令超时（20 秒） $($Arguments -join ' ')"
        }
        $output = $stdout.GetAwaiter().GetResult()
        $errorOutput = $stderr.GetAwaiter().GetResult()
        if ($process.ExitCode -ne 0) {
            throw "ADB 命令失败（退出码 $($process.ExitCode)） $($Arguments -join ' ') $errorOutput $output"
        }
        $output
    } finally {
        if ($file) { $file.Dispose() }
        $process.Dispose()
    }
}

function Get-UiTree {
    $dump = Invoke-Adb -Arguments @('-s', $Device, 'exec-out', 'uiautomator', 'dump', '/dev/tty')
    $start = $dump.IndexOf('<hierarchy', [StringComparison]::Ordinal)
    $end = $dump.IndexOf('</hierarchy>', [StringComparison]::Ordinal)
    if ($start -lt 0 -or $end -lt $start) { throw "无法读取 MuMu 视图树。$dump" }
    [xml]$dump.Substring($start, $end - $start + '</hierarchy>'.Length)
}

function Get-Bounds([Xml.XmlElement]$node) {
    $raw = $node.GetAttribute('bounds')
    if ($raw -notmatch '^\[(\d+),(\d+)\]\[(\d+),(\d+)\]$') { throw "节点缺少有效 bounds。$raw" }
    [pscustomobject]@{
        Left = [int]$Matches[1]
        Top = [int]$Matches[2]
        Right = [int]$Matches[3]
        Bottom = [int]$Matches[4]
        Text = $raw
    }
}

function Get-BottomBar([xml]$tree) {
    $root = $tree.SelectSingleNode("/hierarchy/node[@package='$Package']")
    if (-not $root) { throw '巡检需要 MultiTTS Next 主界面位于前台。' }
    $screen = Get-Bounds $root
    $items = [ordered]@{}
    foreach ($tab in $Tabs.Keys) {
        $label = $root.SelectNodes(".//node[@text='$tab']") | Where-Object {
            (Get-Bounds $_).Top -gt ($screen.Top + $screen.Bottom) / 2
        } | Sort-Object { (Get-Bounds $_).Top } -Descending | Select-Object -First 1
        if (-not $label) { throw "找不到底部 Tab「$tab」，请先关闭应用内弹窗或搜索键盘。" }
        $items[$tab] = $label.ParentNode
    }
    $group = $items['声音'].ParentNode
    $selected = @($Tabs.Keys | Where-Object { $items[$_].GetAttribute('selected') -eq 'true' })
    if (@($items.Values | Where-Object { $_.ParentNode -ne $group }).Count -gt 0 -or $selected.Count -ne 1) {
        throw '底栏四个 Tab 未处于同一个选择组，或无法确认当前选中的 Tab。'
    }
    $surface = $group.ParentNode
    $nav = Get-Bounds $surface
    if ($nav.Top -le ($screen.Top + $screen.Bottom) / 2 -or $nav.Bottom -gt $screen.Bottom) {
        throw "无法确认底栏容器的空间范围。$($nav.Text)"
    }
    [pscustomobject]@{ Items = $items; Selected = $selected[0]; Surface = $surface; Bounds = $nav; Screen = $screen }
}

function Invoke-Tap([Xml.XmlElement]$node) {
    $bounds = Get-Bounds $node
    $x = [int](($bounds.Left + $bounds.Right) / 2)
    $y = [int](($bounds.Top + $bounds.Bottom) / 2)
    Invoke-Adb -Arguments @('-s', $Device, 'shell', 'input', 'tap', $x, $y) | Out-Null
}

function Select-Tab([xml]$tree, [string]$tab) {
    $bar = Get-BottomBar $tree
    if ($bar.Selected -eq $tab) { return $tree }
    Invoke-Tap $bar.Items[$tab]
    $tree = Get-UiTree
    if ((Get-BottomBar $tree).Selected -ne $tab) { throw "未能切换到 Tab「$tab」。" }
    $tree
}

function Get-Page([xml]$tree, [string]$tab) {
    $bar = Get-BottomBar $tree
    $titles = $tree.SelectNodes("//node[@package='$Package']") | Where-Object {
        if ($_.GetAttribute('text') -notin $Tabs[$tab]) { return $false }
        $bounds = Get-Bounds $_
        $bounds.Bottom -lt $bar.Bounds.Top -and $bounds.Left -lt ($bar.Screen.Right - $bar.Screen.Left) / 2
    }
    # MuMu 的 uiautomator dump 可能省略 Compose heading 属性，遇到该版本时取同名节点中最靠上的一个。
    $heading = $titles | Sort-Object -Property @(
        @{ Expression = { $_.GetAttribute('heading') -eq 'true' -or $_.GetAttribute('is-heading') -eq 'true' }; Descending = $true },
        @{ Expression = { (Get-Bounds $_).Top } }
    ) | Select-Object -First 1
    if (-not $heading) { throw "未找到「$tab」的主标题。请先收起声音页搜索。" }
    $titleBounds = Get-Bounds $heading
    $minListWidth = ($bar.Screen.Right - $bar.Screen.Left) * 0.8
    # LazyColumn 内容较短时 scrollable=false。通过标题所在页面中的宽容器识别主列表或空态。
    $content = $heading.ParentNode.SelectNodes('node') | Where-Object {
        $bounds = Get-Bounds $_
        $_ -ne $bar.Surface -and $_.GetAttribute('class') -ne 'android.widget.HorizontalScrollView' -and
            $bounds.Top -ge $titleBounds.Bottom -and ($bounds.Right - $bounds.Left) -ge $minListWidth
    } | Sort-Object { $bounds = Get-Bounds $_; $bounds.Bottom - $bounds.Top } -Descending | Select-Object -First 1
    if (-not $content) { throw "未找到「$tab」的主列表或空态容器。" }
    $list = $content.SelectNodes('.//node[@scrollable="true" and @class!="android.widget.HorizontalScrollView"]') | Where-Object {
        $bounds = Get-Bounds $_
        $bounds.Right - $bounds.Left -ge $minListWidth
    } | Sort-Object { $bounds = Get-Bounds $_; $bounds.Bottom - $bounds.Top } -Descending | Select-Object -First 1
    if (-not $list) { $list = $content }
    $listBounds = Get-Bounds $list
    $contentBounds = Get-Bounds $content
    $overlap = @($content.SelectNodes('.//node') | Where-Object { (Get-Bounds $_).Bottom -gt $bar.Bounds.Top }).Count
    [pscustomobject]@{
        Tab = $tab; Title = $heading.GetAttribute('text'); TitleBounds = $titleBounds; ListBounds = $listBounds
        Gap = $bar.Bounds.Top - $listBounds.Bottom; NavTop = $bar.Bounds.Top
        ListOk = $listBounds.Bottom -gt $listBounds.Top -and $contentBounds.Bottom -le $bar.Bounds.Top -and $overlap -eq 0
    }
}

function Move-SettingsList([xml]$tree, [bool]$towardEnd) {
    $bounds = (Get-Page $tree '设置').ListBounds
    $x = [int](($bounds.Left + $bounds.Right) / 2)
    $top = [int]($bounds.Top + ($bounds.Bottom - $bounds.Top) * 0.18)
    $bottom = [int]($bounds.Top + ($bounds.Bottom - $bounds.Top) * 0.85)
    $from, $to = if ($towardEnd) { $bottom, $top } else { $top, $bottom }
    Invoke-Adb -Arguments @('-s', $Device, 'shell', 'input', 'swipe', $x, $from, $x, $to, '450') | Out-Null
    Get-UiTree
}

function Get-ThemeControls([xml]$tree) {
    for ($attempt = 0; $attempt -le 6; $attempt++) {
        $items = [ordered]@{}
        foreach ($name in $ThemeNames) {
            $node = $tree.SelectSingleNode("//node[@package='$Package' and @text='$name']")
            if ($node) { $items[$name] = $node.ParentNode }
        }
        if ($items.Count -eq $ThemeNames.Count) {
            $group = $items['浅色'].ParentNode
            $selected = @($ThemeNames | Where-Object { $items[$_].GetAttribute('selected') -eq 'true' })
            if ($selected.Count -eq 1 -and @($items.Values | Where-Object { $_.ParentNode -ne $group }).Count -eq 0) {
                return [pscustomobject]@{ Items = $items; Selected = $selected[0]; Tree = $tree }
            }
        }
        if ($attempt -lt 6) { $tree = Move-SettingsList $tree $true }
    }
    throw '未在设置页找到界面主题选项及其选中状态。'
}

function Select-Theme($controls, [string]$theme) {
    if ($controls.Selected -eq $theme) { return $controls.Tree }
    Invoke-Tap $controls.Items[$theme]
    $updated = Get-ThemeControls (Get-UiTree)
    if ($updated.Selected -ne $theme) { throw "未能切换界面主题至「$theme」。" }
    $updated.Tree
}

function Reset-SettingsList([xml]$tree) {
    for ($attempt = 0; $attempt -le 6; $attempt++) {
        if ($tree.SelectSingleNode("//node[@package='$Package' and @text='HTTP 转发']")) { return $tree }
        if ($attempt -lt 6) { $tree = Move-SettingsList $tree $false }
    }
    throw '未能将设置页滚回 HTTP 转发服务。'
}

function Save-ContactSheet([string[]]$screens, [string]$path, [int]$canvasColor, [int]$sampleY) {
    $images = [Collections.Generic.List[Drawing.Bitmap]]::new()
    try {
        foreach ($screen in $screens) { $images.Add([Drawing.Bitmap]::new($screen)) }
        $width = $images[0].Width
        $height = $images[0].Height
        $gap = 12
        $sheet = [Drawing.Bitmap]::new($images.Count * ($width + $gap) - $gap, $height)
        $graphics = [Drawing.Graphics]::FromImage($sheet)
        try {
            $graphics.Clear([Drawing.Color]::DimGray)
            for ($index = 0; $index -lt $images.Count; $index++) {
                $image = $images[$index]
                if ($image.Width -ne $width -or $image.Height -ne $height) { throw '截图尺寸变化，请保持模拟器方向和分辨率。' }
                if (($image.GetPixel(4, $sampleY).ToArgb() -band 0xFFFFFF) -ne $canvasColor) {
                    throw "「$(@($Tabs.Keys)[$index])」截图未呈现预期主题画布。"
                }
                $graphics.DrawImageUnscaled($image, $index * ($width + $gap), 0)
            }
            $sheet.Save($path, [Drawing.Imaging.ImageFormat]::Png)
        } finally {
            $graphics.Dispose()
            $sheet.Dispose()
        }
    } finally {
        foreach ($image in $images) { $image.Dispose() }
    }
}

$originalTab = $null
$originalTheme = $null
$work = $null
$failed = $false
try {
    if (-not $Adb) { throw '未找到 ADB。请设置 -AdbPath 或安装 Android SDK Platform-Tools。' }
    try {
        if ($Device -match ':') { Invoke-Adb -Arguments @('connect', $Device) | Out-Null }
        if ((Invoke-Adb -Arguments @('-s', $Device, 'get-state')).Trim() -ne 'device') { throw '设备未就绪。' }
    } catch {
        throw "未检测到 MuMu 设备 $Device，请先启动模拟器并确认 ADB 可连接。$($_.Exception.Message)"
    }
    Add-Type -AssemblyName System.Drawing.Common
    $work = New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) ('multitts-ui-' + [guid]::NewGuid()))
    $launch = Invoke-Adb -Arguments @('-s', $Device, 'shell', 'am', 'start', '-W', '-n', "$Package/.MainActivity")
    if ($launch -match 'Error:') { throw "无法打开已安装的 MultiTTS Next。$launch" }

    $tree = Get-UiTree
    $originalTab = (Get-BottomBar $tree).Selected
    $controls = Get-ThemeControls (Select-Tab $tree '设置')
    $originalTheme = $controls.Selected
    Write-Host "原始状态为「$originalTheme」，Tab 为「$originalTab」。"
    $themes = @(
        @{ Name = '浅色'; File = 'ui_alignment_light.png'; Canvas = 0xF3F5F9 },
        @{ Name = '极夜深色'; File = 'ui_alignment_dark.png'; Canvas = 0x080E17 }
    )
    foreach ($theme in $themes) {
        $tree = Reset-SettingsList (Select-Theme $controls $theme.Name)
        $pageRows = @()
        $screens = @()
        foreach ($tab in $Tabs.Keys) {
            $tree = Select-Tab $tree $tab
            $page = Get-Page $tree $tab
            $pageRows += $page
            $png = Join-Path $work.FullName "$($theme.File)-$($screens.Count).png"
            Invoke-Adb -Arguments @('-s', $Device, 'exec-out', 'screencap', '-p') -PngPath $png | Out-Null
            $screens += $png
        }

        $tops = $pageRows.TitleBounds.Top | Measure-Object -Minimum -Maximum
        $bottoms = $pageRows.TitleBounds.Bottom | Measure-Object -Minimum -Maximum
        $heights = $pageRows | ForEach-Object { $_.TitleBounds.Bottom - $_.TitleBounds.Top } | Measure-Object -Minimum -Maximum
        $lefts = $pageRows.TitleBounds.Left | Measure-Object -Minimum -Maximum
        $topDelta = $tops.Maximum - $tops.Minimum
        $bottomDelta = $bottoms.Maximum - $bottoms.Minimum
        $heightDelta = $heights.Maximum - $heights.Minimum
        $leftDelta = $lefts.Maximum - $lefts.Minimum
        $titlesOk = $topDelta -le 2 -and $bottomDelta -le 2 -and $heightDelta -le 2 -and $leftDelta -eq 0
        $listsOk = $false -notin $pageRows.ListOk
        Write-Host "`n$($theme.Name)"
        $pageRows | Format-Table -AutoSize -Property Tab, Title,
            @{ Label = '标题 bounds'; Expression = { $_.TitleBounds.Text } },
            @{ Label = '列表 bounds'; Expression = { $_.ListBounds.Text } }, NavTop, Gap,
            @{ Label = '列表 / 底栏'; Expression = { if ($_.ListOk) { 'PASS' } else { 'FAIL' } } } | Out-Host
        Write-Host "标题几何 $(if ($titlesOk) { 'PASS' } else { 'FAIL' })  Δleft=$leftDelta px  Δtop=$topDelta px  Δbottom=$bottomDelta px  Δheight=$heightDelta px"
        Write-Host "列表与底栏 $(if ($listsOk) { 'PASS' } else { 'FAIL' })"
        if (-not ($titlesOk -and $listsOk)) { $failed = $true }

        Save-ContactSheet $screens (Join-Path $work.FullName $theme.File) $theme.Canvas ($pageRows[0].TitleBounds.Top + 4)
        if ($theme.Name -eq '浅色') { $controls = Get-ThemeControls $tree }
    }
} catch {
    $failed = $true
    [Console]::Error.WriteLine($_.Exception.Message)
} finally {
    try {
        if ($originalTheme) {
            $tree = Select-Tab (Get-UiTree) '设置'
            $tree = Select-Theme (Get-ThemeControls $tree) $originalTheme
            $tree = Reset-SettingsList $tree
            Write-Host "已恢复界面主题「$originalTheme」。"
        }
        if ($originalTab) {
            Select-Tab (Get-UiTree) $originalTab | Out-Null
            Write-Host "已恢复 Tab「$originalTab」。"
        }
        if (-not $failed) {
            $output = New-Item -ItemType Directory -Path $OutputDirectory -Force
            foreach ($theme in $themes) {
                $path = Join-Path $output.FullName $theme.File
                Copy-Item -LiteralPath (Join-Path $work.FullName $theme.File) -Destination $path -Force
                Write-Host "全景图 $path"
            }
        }
    } catch {
        $failed = $true
        [Console]::Error.WriteLine($_.Exception.Message)
    } finally {
        if ($work) {
            Get-ChildItem -LiteralPath $work.FullName -File | Remove-Item
            Remove-Item -LiteralPath $work.FullName
        }
    }
}
if ($failed) { Write-Host 'MuMu 跨页巡检 FAIL'; exit 1 }
Write-Host 'MuMu 跨页巡检 PASS'
