<#
.SYNOPSIS
    GameRefCapture — Portable Smart Auto Game Reference & QA Capture Mini-App
    Zero external dependencies (Windows PowerShell + .NET WinForms/Drawing).
    Works on ANY Windows laptop (just copy this folder and double-click START_GameRef.bat).

    Global Hotkeys (safe, non-conflicting with Windows/Steam/Unreal):
      Ctrl + Alt + R  -> Start / Pause Smart Auto Capture
      Ctrl + Alt + S  -> Manual Snapshot right now
      Ctrl + Alt + F  -> Finish & Build 2x4 Contact Sheet + Open Folder
#>

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

if (-not ([System.Management.Automation.PSTypeName]"GRCKeyHelper").Type) {
    Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class GRCKeyHelper {
    [DllImport("user32.dll")]
    public static extern short GetAsyncKeyState(int vKey);
}
"@
}

$AppRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$CapturesRoot = Join-Path $AppRoot "captures"
New-Item -ItemType Directory -Force -Path $CapturesRoot | Out-Null

# Virtual Keys
$VK_CTRL = 0x11
$VK_ALT  = 0x12
$VK_R    = 0x52
$VK_S    = 0x53
$VK_F    = 0x46

# App State
$script:IsRunning = $false
$script:SessionDir = ""
$script:CapturedFiles = New-Object System.Collections.Generic.List[string]
$script:LastSig = $null
$script:LastCheckTime = [DateTime]::MinValue
$script:LastDiffPct = 0.0
$script:PrevR = $false
$script:PrevS = $false
$script:PrevF = $false

function Get-SafeSessionName([string]$raw) {
    $clean = ($raw -replace '[\\/:*?"<>|]', '_').Trim()
    if ([string]::IsNullOrWhiteSpace($clean)) { $clean = "Ref_" + (Get-Date -Format "yyyyMMdd_HHmm") }
    return $clean
}

function Ensure-SessionDir {
    $name = Get-SafeSessionName $txtSession.Text
    $txtSession.Text = $name
    $script:SessionDir = Join-Path $CapturesRoot $name
    New-Item -ItemType Directory -Force -Path $script:SessionDir | Out-Null
    return $script:SessionDir
}

function Set-OverlayHidden([bool]$hidden) {
    if ($hidden) {
        $form.Opacity = 0.0
        $form.ShowInTaskbar = $false
        $form.Enabled = $false
    } else {
        $form.Opacity = 1.0
        $form.ShowInTaskbar = $true
        $form.Enabled = $true
        $form.Activate()
    }
}

function Capture-ScreenBitmap {
    $wasVis = ($form.Opacity -gt 0.0)
    if ($wasVis) {
        Set-OverlayHidden $true
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 60
    }
    $bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object System.Drawing.Bitmap($bounds.Width, $bounds.Height)
    $gfx = [System.Drawing.Graphics]::FromImage($bmp)
    $gfx.CopyFromScreen($bounds.Location, [System.Drawing.Point]::Empty, $bounds.Size)
    $gfx.Dispose()
    if ($wasVis -and -not ($chkHideRec.Checked -and $script:IsRunning)) {
        Set-OverlayHidden $false
    }
    return $bmp
}

function Get-FrameSignature([System.Drawing.Bitmap]$bmp) {
    $tiny = New-Object System.Drawing.Bitmap(16, 16)
    $g = [System.Drawing.Graphics]::FromImage($tiny)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::Low
    $g.DrawImage($bmp, 0, 0, 16, 16)
    $g.Dispose()
    $sig = New-Object 'byte[]' 256
    for ($y = 0; $y -lt 16; $y++) {
        for ($x = 0; $x -lt 16; $x++) {
            $c = $tiny.GetPixel($x, $y)
            $sig[$y * 16 + $x] = [byte](($c.R * 0.299) + ($c.G * 0.587) + ($c.B * 0.114))
        }
    }
    $tiny.Dispose()
    return $sig
}

function Get-SigDiffPercent([byte[]]$a, [byte[]]$b) {
    if ($null -eq $a -or $null -eq $b) { return 100.0 }
    $sum = 0.0
    for ($i = 0; $i -lt 256; $i++) {
        $sum += [Math]::Abs([int]$a[$i] - [int]$b[$i])
    }
    return ($sum / (256.0 * 255.0)) * 100.0
}

function Start-AutoSession {
    if ($script:CapturedFiles.Count -ge [int]$numMax.Value) {
        $script:CapturedFiles.Clear()
        $script:LastSig = $null
        $txtSession.Text = "GameRef_" + (Get-Date -Format "MMdd_HHmmss")
    }
    $script:IsRunning = $true
    Ensure-SessionDir | Out-Null
    $script:LastCheckTime = [DateTime]::MinValue
    if ($chkHideRec.Checked) { Set-OverlayHidden $true }
    Update-UI
}

function Update-UI {
    $max = [int]$numMax.Value
    $cnt = $script:CapturedFiles.Count
    $lblCount.Text = "Shots: $cnt / $max   |   Diff: $([Math]::Round($script:LastDiffPct, 1))%"
    if ($script:IsRunning) {
        $lblStatus.Text = "● AUTO REC"
        $lblStatus.ForeColor = [System.Drawing.Color]::FromArgb(255, 110, 100)
        $btnToggle.Text = "Pause (Ctrl+Alt+R)"
        $btnToggle.BackColor = [System.Drawing.Color]::FromArgb(135, 48, 44)
    } else {
        $lblStatus.Text = "● IDLE"
        $lblStatus.ForeColor = [System.Drawing.Color]::FromArgb(150, 210, 165)
        $btnToggle.Text = "Start Auto (Ctrl+Alt+R)"
        $btnToggle.BackColor = [System.Drawing.Color]::FromArgb(46, 98, 72)
    }
}

function Save-Shot([string]$prefix, [System.Drawing.Bitmap]$bmp) {
    $dir = Ensure-SessionDir
    $idx = $script:CapturedFiles.Count + 1
    $file = Join-Path $dir ("{0}_{1:D2}_{2}.png" -f $prefix, $idx, (Get-Date -Format "HHmmss"))
    $bmp.Save($file, [System.Drawing.Imaging.ImageFormat]::Png)
    $script:CapturedFiles.Add($file) | Out-Null
    if ($chkSound.Checked) { [console]::Beep(780, 35) }
    Update-UI
}

function Build-ContactSheet([bool]$openFolder = $false) {
    $dir = Ensure-SessionDir
    $files = @()
    if ($script:CapturedFiles.Count -gt 0) {
        $files = $script:CapturedFiles | Where-Object { Test-Path $_ }
    } else {
        $files = Get-ChildItem -Path $dir -File -Filter "*.png" |
            Where-Object { $_.Name -ne "contact_sheet.png" } |
            Sort-Object LastWriteTime |
            ForEach-Object { $_.FullName }
    }
    if ($files.Count -eq 0) {
        $lblStatus.Text = "● NO SHOTS"
        $lblStatus.ForeColor = [System.Drawing.Color]::FromArgb(235, 195, 110)
        return
    }
    $useFiles = $files | Select-Object -Last 8
    $cols = 2
    $rows = [Math]::Ceiling($useFiles.Count / 2.0)
    $cellW = 800; $cellH = 450; $pad = 8
    $sheetW = $cols * $cellW + ($cols + 1) * $pad
    $sheetH = $rows * $cellH + ($rows + 1) * $pad

    $sheet = New-Object System.Drawing.Bitmap($sheetW, $sheetH)
    $g = [System.Drawing.Graphics]::FromImage($sheet)
    $g.Clear([System.Drawing.Color]::FromArgb(14, 18, 26))
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $font = New-Object System.Drawing.Font("Segoe UI", 14, [System.Drawing.FontStyle]::Bold)
    $bgBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(180, 0, 0, 0))
    $fgBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(245, 232, 200))

    for ($i = 0; $i -lt $useFiles.Count; $i++) {
        $col = $i % $cols
        $row = [Math]::Floor($i / $cols)
        $x = $pad + $col * ($cellW + $pad)
        $y = $pad + $row * ($cellH + $pad)
        $img = [System.Drawing.Image]::FromFile($useFiles[$i])
        $g.DrawImage($img, $x, $y, $cellW, $cellH)
        $img.Dispose()
        $label = "#{0}  {1}" -f ($i + 1), [System.IO.Path]::GetFileNameWithoutExtension($useFiles[$i])
        # Bottom-left label so top-left HUD bars stay unobstructed
        $g.FillRectangle($bgBrush, $x + 6, $y + $cellH - 34, 340, 28)
        $g.DrawString($label, $font, $fgBrush, $x + 12, $y + $cellH - 32)
    }

    $bgBrush.Dispose(); $fgBrush.Dispose(); $font.Dispose(); $g.Dispose()
    $sheetPath = Join-Path $dir "contact_sheet.png"
    $sheet.Save($sheetPath, [System.Drawing.Imaging.ImageFormat]::Png)
    $sheet.Dispose()

    $meta = [ordered]@{
        session = (Get-SafeSessionName $txtSession.Text)
        createdAt = (Get-Date).ToString("o")
        totalShots = $files.Count
        sheetShots = $useFiles.Count
        sheetFile = "contact_sheet.png"
    }
    $meta | ConvertTo-Json -Depth 3 | Set-Content -Path (Join-Path $dir "session_meta.json") -Encoding UTF8

    $lblStatus.Text = "● SHEET READY"
    $lblStatus.ForeColor = [System.Drawing.Color]::FromArgb(120, 200, 255)
    [console]::Beep(1120, 80)
    if ($openFolder) { Start-Process explorer.exe -ArgumentList "`"$dir`"" }
}

# Build Compact Always-On-Top Dark Mini-GUI
$form = New-Object System.Windows.Forms.Form
$form.Text = "GameRefCapture"
$form.Size = New-Object System.Drawing.Size(340, 294)
$form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedToolWindow
$form.TopMost = $true
$form.StartPosition = [System.Windows.Forms.FormStartPosition]::Manual
$screen = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$form.Location = New-Object System.Drawing.Point(($screen.Right - 360), 20)
$form.BackColor = [System.Drawing.Color]::FromArgb(20, 24, 32)
$form.ForeColor = [System.Drawing.Color]::FromArgb(235, 228, 210)
$form.Font = New-Object System.Drawing.Font("Segoe UI", 9)

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Location = New-Object System.Drawing.Point(14, 12)
$lblStatus.Size = New-Object System.Drawing.Size(150, 22)
$lblStatus.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$form.Controls.Add($lblStatus)

$lblHint = New-Object System.Windows.Forms.Label
$lblHint.Location = New-Object System.Drawing.Point(168, 14)
$lblHint.Size = New-Object System.Drawing.Size(155, 20)
$lblHint.Text = "Ctrl+Alt: R / S / F"
$lblHint.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
$lblHint.ForeColor = [System.Drawing.Color]::FromArgb(145, 155, 175)
$form.Controls.Add($lblHint)

$lblSess = New-Object System.Windows.Forms.Label
$lblSess.Location = New-Object System.Drawing.Point(14, 42)
$lblSess.Size = New-Object System.Drawing.Size(60, 22)
$lblSess.Text = "Session:"
$form.Controls.Add($lblSess)

$txtSession = New-Object System.Windows.Forms.TextBox
$txtSession.Location = New-Object System.Drawing.Point(76, 39)
$txtSession.Size = New-Object System.Drawing.Size(236, 24)
$txtSession.Text = "Witcher3_" + (Get-Date -Format "MMdd_HHmm")
$txtSession.BackColor = [System.Drawing.Color]::FromArgb(32, 38, 50)
$txtSession.ForeColor = [System.Drawing.Color]::FromArgb(245, 238, 220)
$txtSession.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
$form.Controls.Add($txtSession)

function Add-NumField($lblText, $x, $y, $min, $max, $val) {
    $l = New-Object System.Windows.Forms.Label
    $l.Location = New-Object System.Drawing.Point($x, $y)
    $l.Size = New-Object System.Drawing.Size(58, 20)
    $l.Text = $lblText
    $form.Controls.Add($l)
    $n = New-Object System.Windows.Forms.NumericUpDown
    $n.Location = New-Object System.Drawing.Point(($x + 58), ($y - 2))
    $n.Size = New-Object System.Drawing.Size(42, 22)
    $n.Minimum = $min; $n.Maximum = $max; $n.Value = $val
    $n.BackColor = [System.Drawing.Color]::FromArgb(32, 38, 50)
    $n.ForeColor = [System.Drawing.Color]::FromArgb(245, 238, 220)
    $form.Controls.Add($n)
    return $n
}

$numInterval = Add-NumField "Sec:"  14  74  1  60  5
$numDiff     = Add-NumField "Diff%:" 118 74  1  80 15
$numMax      = Add-NumField "Max:"  224 74  1 500 50

$lblCount = New-Object System.Windows.Forms.Label
$lblCount.Location = New-Object System.Drawing.Point(14, 106)
$lblCount.Size = New-Object System.Drawing.Size(300, 22)
$lblCount.ForeColor = [System.Drawing.Color]::FromArgb(220, 205, 165)
$form.Controls.Add($lblCount)

$btnToggle = New-Object System.Windows.Forms.Button
$btnToggle.Location = New-Object System.Drawing.Point(14, 134)
$btnToggle.Size = New-Object System.Drawing.Size(298, 32)
$btnToggle.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnToggle.FlatAppearance.BorderSize = 0
$btnToggle.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
$btnToggle.Add_Click({
    if (-not $script:IsRunning) {
        Start-AutoSession
    } else {
        $script:IsRunning = $false
        Set-OverlayHidden $false
        Update-UI
    }
})
$form.Controls.Add($btnToggle)

function Add-SmallBtn($text, $x, $y, $w, $color, $onClick) {
    $b = New-Object System.Windows.Forms.Button
    $b.Location = New-Object System.Drawing.Point($x, $y)
    $b.Size = New-Object System.Drawing.Size($w, 30)
    $b.Text = $text
    $b.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $b.FlatAppearance.BorderSize = 0
    $b.BackColor = $color
    $b.ForeColor = [System.Drawing.Color]::FromArgb(245, 240, 230)
    $b.Add_Click($onClick)
    $form.Controls.Add($b)
    return $b
}

$btnSnap = Add-SmallBtn "Snap (S)" 14 176 92 ([System.Drawing.Color]::FromArgb(52, 68, 92)) {
    $bmp = Capture-ScreenBitmap
    Save-Shot "snap" $bmp
    $script:LastSig = Get-FrameSignature $bmp
    $bmp.Dispose()
}

$btnSheet = Add-SmallBtn "Sheet (F)" 116 176 94 ([System.Drawing.Color]::FromArgb(62, 86, 118)) {
    $script:IsRunning = $false
    Build-ContactSheet -openFolder $true
    Update-UI
}

$btnFolder = Add-SmallBtn "Open Folder" 220 176 92 ([System.Drawing.Color]::FromArgb(56, 56, 68)) {
    $dir = Ensure-SessionDir
    Start-Process explorer.exe -ArgumentList "`"$dir`""
}

$chkHideRec = New-Object System.Windows.Forms.CheckBox
$chkHideRec.Location = New-Object System.Drawing.Point(14, 214)
$chkHideRec.Size = New-Object System.Drawing.Size(165, 22)
$chkHideRec.Text = "Hide window while REC"
$chkHideRec.Checked = $true
$chkHideRec.ForeColor = [System.Drawing.Color]::FromArgb(190, 200, 215)
$form.Controls.Add($chkHideRec)

$chkSound = New-Object System.Windows.Forms.CheckBox
$chkSound.Location = New-Object System.Drawing.Point(190, 214)
$chkSound.Size = New-Object System.Drawing.Size(120, 22)
$chkSound.Text = "Soft beep"
$chkSound.Checked = $false
$chkSound.ForeColor = [System.Drawing.Color]::FromArgb(190, 200, 215)
$form.Controls.Add($chkSound)

# Timer loop (100 ms): polls safe global hotkeys & runs smart auto-capture when active
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 100
$timer.Add_Tick({
    $ctrl = ([GRCKeyHelper]::GetAsyncKeyState($VK_CTRL) -band 0x8000) -ne 0
    $alt  = ([GRCKeyHelper]::GetAsyncKeyState($VK_ALT)  -band 0x8000) -ne 0
    $r    = ([GRCKeyHelper]::GetAsyncKeyState($VK_R)    -band 0x8000) -ne 0
    $s    = ([GRCKeyHelper]::GetAsyncKeyState($VK_S)    -band 0x8000) -ne 0
    $f    = ([GRCKeyHelper]::GetAsyncKeyState($VK_F)    -band 0x8000) -ne 0

    if ($ctrl -and $alt -and $r -and -not $script:PrevR) {
        if (-not $script:IsRunning) {
            Start-AutoSession
        } else {
            $script:IsRunning = $false
            Set-OverlayHidden $false
            Update-UI
        }
        if ($chkSound.Checked) { [console]::Beep(660, 40) }
    }
    if ($ctrl -and $alt -and $s -and -not $script:PrevS) {
        $bmp = Capture-ScreenBitmap
        Save-Shot "snap" $bmp
        $script:LastSig = Get-FrameSignature $bmp
        $bmp.Dispose()
    }
    if ($ctrl -and $alt -and $f -and -not $script:PrevF) {
        $script:IsRunning = $false
        Set-OverlayHidden $false
        Build-ContactSheet -openFolder $true
        Update-UI
    }
    $script:PrevR = $r; $script:PrevS = $s; $script:PrevF = $f

    if ($script:IsRunning) {
        if ($script:CapturedFiles.Count -ge [int]$numMax.Value) {
            # Build sheet silently without interrupting fullscreen game focus
            $script:IsRunning = $false
            Build-ContactSheet -openFolder $false
            Update-UI
            return
        }
        $elapsed = ([DateTime]::UtcNow - $script:LastCheckTime).TotalSeconds
        if ($elapsed -ge [double]$numInterval.Value) {
            $script:LastCheckTime = [DateTime]::UtcNow
            $bmp = Capture-ScreenBitmap
            $sig = Get-FrameSignature $bmp
            $diff = Get-SigDiffPercent $script:LastSig $sig
            $script:LastDiffPct = $diff
            if ($diff -ge [double]$numDiff.Value) {
                $script:LastSig = $sig
                Save-Shot "auto" $bmp
            } else {
                Update-UI
            }
            $bmp.Dispose()
        }
    }
})

$form.Add_Shown({ $form.Activate() })
Update-UI
$timer.Start()
[System.Windows.Forms.Application]::Run($form)
$timer.Stop()
