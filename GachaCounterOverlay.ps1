# Gacha Counter Overlay - Windows PowerShell 5.1+
# Run with: powershell.exe -ExecutionPolicy Bypass -File .\GachaCounterOverlay.ps1

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

if (-not ("NativeMethods" -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class NativeMethods {
    [DllImport("user32.dll", SetLastError=true)]
    public static extern bool SetWindowDisplayAffinity(IntPtr hWnd, uint dwAffinity);
}
"@
}

[System.Windows.Forms.Application]::EnableVisualStyles()

$symMul    = [char]0x00D7
$symStar   = [char]0x2605
$symBullet = [char]0x2022

$form = New-Object System.Windows.Forms.Form
$form.Text = "Gacha Counter"
$form.StartPosition = "CenterScreen"
$form.Size = New-Object System.Drawing.Size(570, 550)
$form.MinimumSize = New-Object System.Drawing.Size(570, 550)
$form.MaximumSize = New-Object System.Drawing.Size(570, 550)
$form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
$form.MaximizeBox = $false
$form.BackColor = [System.Drawing.Color]::FromArgb(10, 9, 15)
$form.ForeColor = [System.Drawing.Color]::White
$form.TopMost = $true
$form.Font = New-Object System.Drawing.Font("Segoe UI", 10)

$script:rolls = 0
$script:roundStartRolls = 0
$script:rollsUsedThis5Star = 0
$script:characterPity = 0
$script:weaponPity = 0
$script:activeBanner = "Character"
$script:charGuaranteed = $false
$script:weapGuaranteed = $false
$script:opacityPct = 100

$script:lastPullWasTen = $false
$script:lastTenBanner = ""
$script:lastTenConsumedSlot = 0
$script:pityBeforeLastTen = 0
$script:usedBeforeLastTen = 0
$script:rollsBeforeLastTen = 0
$script:lastStampUtc = [DateTime]::MinValue

$script:iconImage = $null
$script:iconFile = ""
$script:history = New-Object System.Collections.ArrayList
$script:configPath = Join-Path $PSScriptRoot "GachaCounterConfig.json"
$script:logTxtPath = Join-Path $PSScriptRoot "Gacha5StarLog.txt"

function New-Label($text, $x, $y, $w, $h, $size, $color, $bold=$false) {
    $label = New-Object System.Windows.Forms.Label
    $label.Text = $text
    $label.Location = New-Object System.Drawing.Point($x, $y)
    $label.Size = New-Object System.Drawing.Size($w, $h)
    $label.ForeColor = $color
    $label.BackColor = [System.Drawing.Color]::Transparent
    $style = [System.Drawing.FontStyle]::Regular
    if ($bold) { $style = [System.Drawing.FontStyle]::Bold }
    $label.Font = New-Object System.Drawing.Font("Segoe UI", $size, $style)
    $label.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    return $label
}

function Get-ActiveGuaranteed {
    if ($script:activeBanner -eq "Character") { return $script:charGuaranteed }
    return $script:weapGuaranteed
}

function Set-ActiveGuaranteed([bool]$val) {
    if ($script:activeBanner -eq "Character") { $script:charGuaranteed = $val }
    else { $script:weapGuaranteed = $val }
}

function Save-TextLog {
    try {
        $lines = New-Object System.Collections.ArrayList
        foreach ($item in $script:history) {
            $line = "[{0}] {1,-9} | Pity: {2:D2}/{3} | Used: {4} ({5}->{6}) | {7}" -f `
                $item.time, $item.banner, [int]$item.pity, [int]$item.maxPity, [int]$item.usedRolls, [int]$item.startRolls, [int]$item.rollsLeft, $item.result
            [void]$lines.Add($line)
        }
        Set-Content -LiteralPath $script:logTxtPath -Value $lines -Encoding UTF8
    } catch { }
}

function Save-Config {
    try {
        $data = [ordered]@{
            rolls              = $script:rolls
            roundStartRolls    = $script:roundStartRolls
            rollsUsedThis5Star = $script:rollsUsedThis5Star
            characterPity      = $script:characterPity
            weaponPity         = $script:weaponPity
            activeBanner       = $script:activeBanner
            charGuaranteed     = $script:charGuaranteed
            weapGuaranteed     = $script:weapGuaranteed
            opacityPct         = $script:opacityPct
            iconFile           = $script:iconFile
            hideFromCapture    = $captureCheck.Checked
            history            = @($script:history.ToArray())
        }
        $json = $data | ConvertTo-Json -Depth 5
        Set-Content -LiteralPath $script:configPath -Value $json -Encoding UTF8
    } catch { }
}

function Load-IconImage([string]$path) {
    if ([string]::IsNullOrWhiteSpace($path) -or -not (Test-Path -LiteralPath $path)) {
        return $false
    }
    try {
        $temp = [System.Drawing.Image]::FromFile($path)
        $bmp = New-Object System.Drawing.Bitmap($temp)
        $temp.Dispose()
        if ($script:iconImage) { $script:iconImage.Dispose() }
        $script:iconImage = $bmp
        $picture.Image = $script:iconImage
        return $true
    } catch {
        return $false
    }
}

function Import-IconImage([string]$sourcePath) {
    if ([string]::IsNullOrWhiteSpace($sourcePath) -or -not (Test-Path -LiteralPath $sourcePath)) {
        return $false
    }
    try {
        $ext = [System.IO.Path]::GetExtension($sourcePath)
        if ([string]::IsNullOrWhiteSpace($ext)) { $ext = ".png" }
        $destFileName = "wish_icon$ext"
        $destPath = Join-Path $PSScriptRoot $destFileName

        $srcFull = [System.IO.Path]::GetFullPath($sourcePath)
        $dstFull = [System.IO.Path]::GetFullPath($destPath)

        $temp = [System.Drawing.Image]::FromFile($srcFull)
        $bmp = New-Object System.Drawing.Bitmap($temp)
        $temp.Dispose()

        if (-not [string]::Equals($srcFull, $dstFull, [System.StringComparison]::OrdinalIgnoreCase)) {
            Get-ChildItem -LiteralPath $PSScriptRoot -Filter "wish_icon.*" -File -ErrorAction SilentlyContinue |
                Where-Object { $_.FullName -ne $dstFull } |
                Remove-Item -Force -ErrorAction SilentlyContinue
            Copy-Item -LiteralPath $srcFull -Destination $dstFull -Force
        }

        if ($script:iconImage) { $script:iconImage.Dispose() }
        $script:iconImage = $bmp
        $picture.Image = $script:iconImage
        $script:iconFile = $destFileName
        return $true
    } catch {
        return $false
    }
}

function Update-BannerUI {
    $isChar = ($script:activeBanner -eq "Character")
    $isGuar = Get-ActiveGuaranteed
    $activePity = if ($isChar) { $script:characterPity } else { $script:weaponPity }
    $canStamp = ($activePity -gt 0)
    $isInSameTen = ($script:lastPullWasTen -and ($script:lastTenBanner -eq $script:activeBanner) -and ($script:lastTenConsumedSlot -gt 0) -and ($script:lastTenConsumedSlot -lt 10))

    if ($isChar) {
        $charModeBtn.BackColor = [System.Drawing.Color]::FromArgb(78, 58, 110)
        $charModeBtn.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(175, 140, 230)
        $charModeBtn.ForeColor = [System.Drawing.Color]::White

        $weapModeBtn.BackColor = [System.Drawing.Color]::FromArgb(26, 22, 34)
        $weapModeBtn.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(65, 55, 85)
        $weapModeBtn.ForeColor = [System.Drawing.Color]::FromArgb(150, 145, 165)

        $characterLabel.ForeColor = [System.Drawing.Color]::White
        $weaponLabel.ForeColor = [System.Drawing.Color]::FromArgb(125, 120, 140)
        $note.Text = "Active: Character Banner - +1 / +10 uses shared Rolls & updates Character Pity."
    } else {
        $weapModeBtn.BackColor = [System.Drawing.Color]::FromArgb(78, 58, 110)
        $weapModeBtn.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(175, 140, 230)
        $weapModeBtn.ForeColor = [System.Drawing.Color]::White

        $charModeBtn.BackColor = [System.Drawing.Color]::FromArgb(26, 22, 34)
        $charModeBtn.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(65, 55, 85)
        $charModeBtn.ForeColor = [System.Drawing.Color]::FromArgb(150, 145, 165)

        $characterLabel.ForeColor = [System.Drawing.Color]::FromArgb(125, 120, 140)
        $weaponLabel.ForeColor = [System.Drawing.Color]::White
        $note.Text = "Active: Weapon Banner - +1 / +10 uses shared Rolls & updates Weapon Pity."
    }

    if ($isGuar) {
        $guaranteeBtn.Text = "Status: GUARANTEED"
        $guaranteeBtn.BackColor = [System.Drawing.Color]::FromArgb(75, 60, 25)
        $guaranteeBtn.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(225, 185, 85)
        $guaranteeBtn.ForeColor = [System.Drawing.Color]::FromArgb(255, 235, 165)
    } else {
        $guaranteeBtn.Text = "Status: 50/50"
        $guaranteeBtn.BackColor = [System.Drawing.Color]::FromArgb(34, 30, 46)
        $guaranteeBtn.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(95, 85, 120)
        $guaranteeBtn.ForeColor = [System.Drawing.Color]::FromArgb(215, 205, 235)
    }

    if (-not $canStamp) {
        $winStampBtn.Enabled = $false
        $loseStampBtn.Enabled = $false
        $winStampBtn.Size = if ($isGuar) { New-Object System.Drawing.Size(244, 28) } else { New-Object System.Drawing.Size(118, 28) }
        $winStampBtn.Text = if ($isGuar) { "$symStar Got Guaranteed 5$symStar" } else { "$symStar Won 50/50" }
        $winStampBtn.BackColor = [System.Drawing.Color]::FromArgb(24, 22, 30)
        $winStampBtn.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(50, 45, 62)

        $loseStampBtn.Visible = (-not $isGuar)
        $loseStampBtn.BackColor = [System.Drawing.Color]::FromArgb(24, 22, 30)
        $loseStampBtn.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(50, 45, 62)
    } elseif ($isGuar) {
        $winStampBtn.Enabled = $true
        $loseStampBtn.Enabled = $false
        $loseStampBtn.Visible = $false
        $winStampBtn.Size = New-Object System.Drawing.Size(244, 28)
        if ($isInSameTen) {
            $winStampBtn.Text = "2nd 5$symStar`: Guaranteed"
            $winStampBtn.BackColor = [System.Drawing.Color]::FromArgb(62, 48, 28)
            $winStampBtn.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(205, 165, 95)
            $winStampBtn.ForeColor = [System.Drawing.Color]::FromArgb(255, 230, 175)
        } else {
            $winStampBtn.Text = "$symStar Got Guaranteed 5$symStar"
            $winStampBtn.BackColor = [System.Drawing.Color]::FromArgb(72, 58, 26)
            $winStampBtn.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(220, 180, 80)
            $winStampBtn.ForeColor = [System.Drawing.Color]::FromArgb(255, 240, 180)
        }
    } else {
        $winStampBtn.Enabled = $true
        $loseStampBtn.Enabled = $true
        $loseStampBtn.Visible = $true
        $winStampBtn.Size = New-Object System.Drawing.Size(118, 28)
        if ($isInSameTen) {
            $winStampBtn.Text = "2nd 5$symStar`: Won"
            $winStampBtn.BackColor = [System.Drawing.Color]::FromArgb(30, 52, 56)
            $winStampBtn.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(95, 160, 170)
            $winStampBtn.ForeColor = [System.Drawing.Color]::FromArgb(210, 245, 250)

            $loseStampBtn.Text = "2nd 5$symStar`: Lost"
            $loseStampBtn.BackColor = [System.Drawing.Color]::FromArgb(65, 36, 52)
            $loseStampBtn.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(165, 95, 130)
            $loseStampBtn.ForeColor = [System.Drawing.Color]::FromArgb(255, 215, 235)
        } else {
            $winStampBtn.Text = "$symStar Won 50/50"
            $winStampBtn.BackColor = [System.Drawing.Color]::FromArgb(35, 62, 46)
            $winStampBtn.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(95, 165, 115)
            $winStampBtn.ForeColor = [System.Drawing.Color]::FromArgb(220, 250, 225)

            $loseStampBtn.Text = "$symStar Lost 50/50"
            $loseStampBtn.BackColor = [System.Drawing.Color]::FromArgb(72, 38, 42)
            $loseStampBtn.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(170, 95, 95)
            $loseStampBtn.ForeColor = [System.Drawing.Color]::FromArgb(255, 220, 220)
        }
    }
}

function Update-CounterDisplay {
    $rollLabel.Text = "$symMul $script:rolls"
    $roundInfoLabel.Text = "Start: $script:roundStartRolls  |  Used this 5$symStar`: $script:rollsUsedThis5Star"
    $characterLabel.Text = "Character pity : {0:D2} / 90" -f $script:characterPity
    $weaponLabel.Text = "Weapon pity : {0:D2} / 80" -f $script:weaponPity

    $count = $script:history.Count
    $logButton.Text = "$symStar Log ($count)"
    if ($count -gt 0) {
        $last = $script:history[$count - 1]
        $shortBanner = if ($last.banner -eq "Character") { "Char" } else { "Weap" }
        $lastStampLabel.Text = "Last 5$symStar`: $shortBanner $($last.pity)/$($last.maxPity) $symBullet Used $($last.usedRolls) ($($last.startRolls)->$($last.rollsLeft)) $symBullet $($last.result)"
    } else {
        $lastStampLabel.Text = "Last 5$symStar`: No drops recorded yet"
    }
    Update-BannerUI
}

function Sync-NumericInputs {
    $rollInput.Value = [Math]::Max($rollInput.Minimum, [Math]::Min([decimal]$script:rolls, $rollInput.Maximum))
    $characterInput.Value = [Math]::Max($characterInput.Minimum, [Math]::Min([decimal]$script:characterPity, $characterInput.Maximum))
    $weaponInput.Value = [Math]::Max($weaponInput.Minimum, [Math]::Min([decimal]$script:weaponPity, $weaponInput.Maximum))
}

function Add-Pulls([int]$amount) {
    if ($amount -eq 10) {
        $script:lastPullWasTen = $true
        $script:lastTenBanner = $script:activeBanner
        $script:lastTenConsumedSlot = 0
        $script:pityBeforeLastTen = if ($script:activeBanner -eq "Character") { $script:characterPity } else { $script:weaponPity }
        $script:usedBeforeLastTen = $script:rollsUsedThis5Star
        $script:rollsBeforeLastTen = $script:rolls
    } else {
        $script:lastPullWasTen = $false
        $script:lastTenConsumedSlot = 0
    }

    $script:rolls = [Math]::Max(0, $script:rolls - $amount)
    $script:rollsUsedThis5Star += $amount
    if ($script:activeBanner -eq "Character") {
        $script:characterPity = [Math]::Min(90, $script:characterPity + $amount)
    } else {
        $script:weaponPity = [Math]::Min(80, $script:weaponPity + $amount)
    }
    Sync-NumericInputs
    Update-CounterDisplay
    Save-Config
}

function Show-TenPullSlotDialog([int]$minAllowedSlot, [int]$maxAllowedSlot, [bool]$isSecondOrMore) {
    $slotForm = New-Object System.Windows.Forms.Form
    $slotForm.Text = if ($isSecondOrMore) { "Double/Extra 5-Star in 10-Pull" } else { "5-Star Position in 10-Pull" }
    $slotForm.StartPosition = "CenterParent"
    $slotForm.Size = New-Object System.Drawing.Size(420, 185)
    $slotForm.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $slotForm.MaximizeBox = $false
    $slotForm.MinimizeBox = $false
    $slotForm.BackColor = [System.Drawing.Color]::FromArgb(14, 13, 21)
    $slotForm.ForeColor = [System.Drawing.Color]::White
    $slotForm.TopMost = $true
    $slotForm.Opacity = [Math]::Max(0.90, $form.Opacity)
    $slotForm.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)

    $titleText = if ($isSecondOrMore) {
        "Pick the 2nd (or 3rd) 5$symStar slot in this +10:"
    } else {
        "Which pull in your +10 dropped the 5$symStar`?"
    }
    $subText = if ($isSecondOrMore) {
        "(Click Cancel if you misclicked Stamp after already recording!)"
    } else {
        "(Extra pulls after it will carry over to your next pity)"
    }

    $lbl = New-Label $titleText 10 12 385 24 10 ([System.Drawing.Color]::FromArgb(245, 225, 160)) $true
    $sub = New-Label $subText 10 34 385 18 8 ([System.Drawing.Color]::Silver)
    $slotForm.Controls.AddRange(@($lbl, $sub))

    $slotForm.Tag = 0
    for ($i = 1; $i -le 10; $i++) {
        $btn = New-Object System.Windows.Forms.Button
        $btn.Text = "$i"
        $btn.Size = New-Object System.Drawing.Size(34, 34)
        $x = 18 + (($i - 1) * 37)
        $btn.Location = New-Object System.Drawing.Point($x, 62)
        $btn.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $btn.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
        if ($i -ge $minAllowedSlot -and $i -le $maxAllowedSlot) {
            $btn.BackColor = [System.Drawing.Color]::FromArgb(52, 42, 72)
            $btn.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(145, 115, 200)
            $btn.ForeColor = [System.Drawing.Color]::White
            $btn.Tag = $i
            $btn.Add_Click({
                $slotForm.Tag = [int]$this.Tag
                $slotForm.DialogResult = [System.Windows.Forms.DialogResult]::OK
                $slotForm.Close()
            })
        } else {
            $btn.Enabled = $false
            $btn.BackColor = [System.Drawing.Color]::FromArgb(24, 22, 30)
            $btn.ForeColor = [System.Drawing.Color]::Gray
        }
        $slotForm.Controls.Add($btn)
    }

    $cancelBtn = New-Object System.Windows.Forms.Button
    $cancelBtn.Text = "Cancel"
    $cancelBtn.Location = New-Object System.Drawing.Point(160, 108)
    $cancelBtn.Size = New-Object System.Drawing.Size(85, 28)
    $cancelBtn.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $cancelBtn.BackColor = [System.Drawing.Color]::FromArgb(65, 35, 45)
    $cancelBtn.ForeColor = [System.Drawing.Color]::White
    $cancelBtn.Add_Click({ $slotForm.Close() })
    $slotForm.Controls.Add($cancelBtn)

    $slotForm.Add_Shown({
        if ($captureCheck.Checked) {
            [void][NativeMethods]::SetWindowDisplayAffinity($slotForm.Handle, [uint32]0x11)
        }
    })

    $res = $slotForm.ShowDialog($form)
    $chosen = [int]$slotForm.Tag
    $slotForm.Dispose()
    if ($res -eq [System.Windows.Forms.DialogResult]::OK -and $chosen -ge 1) {
        return $chosen
    }
    return 0
}

function Record-FiveStar([bool]$isWinButton) {
    if (([DateTime]::UtcNow - $script:lastStampUtc).TotalMilliseconds -lt 1000) { return }

    $isChar = ($script:activeBanner -eq "Character")
    $activePity = if ($isChar) { $script:characterPity } else { $script:weaponPity }
    if ($activePity -le 0) { return }

    $isGuar = Get-ActiveGuaranteed
    $maxVal = if ($isChar) { 90 } else { 80 }

    $usedLastTenPrompt = $false
    $chosenSlot = 0
    if ($script:lastPullWasTen -and ($script:lastTenBanner -eq $script:activeBanner) -and ($script:lastTenConsumedSlot -lt 10)) {
        $minAllowed = $script:lastTenConsumedSlot + 1
        $maxAllowed = [Math]::Max($minAllowed, [Math]::Min(10, $script:lastTenConsumedSlot + ($maxVal - $script:pityBeforeLastTen)))
        $isSecondOrMore = ($script:lastTenConsumedSlot -gt 0)
        $chosenSlot = Show-TenPullSlotDialog $minAllowed $maxAllowed $isSecondOrMore
        if ($chosenSlot -eq 0) {
            $script:lastStampUtc = [DateTime]::UtcNow
            return
        }
        $usedLastTenPrompt = $true
    }

    if ($isGuar) {
        $resultText = "Guaranteed"
        Set-ActiveGuaranteed $false
    } elseif ($isWinButton) {
        $resultText = "Won 50/50"
        Set-ActiveGuaranteed $false
    } else {
        $resultText = "Lost 50/50"
        Set-ActiveGuaranteed $true
    }

    if ($usedLastTenPrompt) {
        $pullsInThisStep = $chosenSlot - $script:lastTenConsumedSlot
        $pityVal = [Math]::Min($maxVal, $script:pityBeforeLastTen + $pullsInThisStep)
        $usedForThis5Star = $script:usedBeforeLastTen + $pullsInThisStep
        $deductedInRemaining = $script:rollsBeforeLastTen - $script:rolls
        $rollsLeftAtDrop = [Math]::Max(0, $script:rollsBeforeLastTen - [Math]::Min($pullsInThisStep, $deductedInRemaining))
        $carryover = 10 - $chosenSlot

        $entry = [ordered]@{
            time       = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
            banner     = $script:activeBanner
            pity       = $pityVal
            maxPity    = $maxVal
            startRolls = $script:roundStartRolls
            usedRolls  = $usedForThis5Star
            rollsLeft  = $rollsLeftAtDrop
            result     = $resultText
        }
        [void]$script:history.Add($entry)

        if ($isChar) { $script:characterPity = $carryover } else { $script:weaponPity = $carryover }
        $script:roundStartRolls = $rollsLeftAtDrop
        $script:rollsUsedThis5Star = $carryover

        if ($chosenSlot -lt 10) {
            $script:lastTenConsumedSlot = $chosenSlot
            $script:pityBeforeLastTen = 0
            $script:usedBeforeLastTen = 0
            $script:rollsBeforeLastTen = $rollsLeftAtDrop
            $script:lastPullWasTen = $true
        } else {
            $script:lastPullWasTen = $false
            $script:lastTenConsumedSlot = 0
        }
    } else {
        $entry = [ordered]@{
            time       = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
            banner     = $script:activeBanner
            pity       = $activePity
            maxPity    = $maxVal
            startRolls = $script:roundStartRolls
            usedRolls  = $script:rollsUsedThis5Star
            rollsLeft  = $script:rolls
            result     = $resultText
        }
        [void]$script:history.Add($entry)

        if ($isChar) { $script:characterPity = 0 } else { $script:weaponPity = 0 }
        $script:roundStartRolls = $script:rolls
        $script:rollsUsedThis5Star = 0
        $script:lastPullWasTen = $false
        $script:lastTenConsumedSlot = 0
    }

    $script:lastStampUtc = [DateTime]::UtcNow
    Sync-NumericInputs
    Update-CounterDisplay
    Save-Config
    Save-TextLog
}

function Show-HistoryDialog {
    $logForm = New-Object System.Windows.Forms.Form
    $logForm.Text = "5-Star Drop Log"
    $logForm.StartPosition = "CenterParent"
    $logForm.Size = New-Object System.Drawing.Size(640, 360)
    $logForm.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $logForm.MaximizeBox = $false
    $logForm.MinimizeBox = $false
    $logForm.BackColor = [System.Drawing.Color]::FromArgb(14, 13, 21)
    $logForm.ForeColor = [System.Drawing.Color]::White
    $logForm.TopMost = $true
    $logForm.Opacity = [Math]::Max(0.90, $form.Opacity)
    $logForm.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)

    $listBox = New-Object System.Windows.Forms.ListBox
    $listBox.Location = New-Object System.Drawing.Point(15, 15)
    $listBox.Size = New-Object System.Drawing.Size(595, 250)
    $listBox.BackColor = [System.Drawing.Color]::FromArgb(24, 21, 33)
    $listBox.ForeColor = [System.Drawing.Color]::FromArgb(235, 225, 245)
    $listBox.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $listBox.Font = New-Object System.Drawing.Font("Consolas", 9)
    $logForm.Controls.Add($listBox)

    $populate = {
        $listBox.Items.Clear()
        for ($i = $script:history.Count - 1; $i -ge 0; $i--) {
            $item = $script:history[$i]
            $row = "#{0,-2} [{1}] {2,-9} | Pity {3:D2}/{4} | Used {5,3} ({6}->{7}) | {8}" -f `
                ($i + 1), $item.time.Substring(5, 11), $item.banner, [int]$item.pity, [int]$item.maxPity, [int]$item.usedRolls, [int]$item.startRolls, [int]$item.rollsLeft, $item.result
            [void]$listBox.Items.Add($row)
        }
    }
    & $populate

    $delBtn = New-Object System.Windows.Forms.Button
    $delBtn.Text = "Delete Selected"
    $delBtn.Location = New-Object System.Drawing.Point(15, 278)
    $delBtn.Size = New-Object System.Drawing.Size(120, 32)
    $delBtn.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $delBtn.BackColor = [System.Drawing.Color]::FromArgb(65, 40, 50)
    $delBtn.ForeColor = [System.Drawing.Color]::White
    $delBtn.Add_Click({
        if ($listBox.SelectedIndex -ge 0) {
            $actualIdx = ($script:history.Count - 1) - $listBox.SelectedIndex
            if ($actualIdx -ge 0 -and $actualIdx -lt $script:history.Count) {
                $script:history.RemoveAt($actualIdx)
                & $populate
                Update-CounterDisplay
                Save-Config
                Save-TextLog
            }
        }
    })
    $logForm.Controls.Add($delBtn)

    $clearBtn = New-Object System.Windows.Forms.Button
    $clearBtn.Text = "Clear All"
    $clearBtn.Location = New-Object System.Drawing.Point(145, 278)
    $clearBtn.Size = New-Object System.Drawing.Size(90, 32)
    $clearBtn.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $clearBtn.BackColor = [System.Drawing.Color]::FromArgb(85, 35, 45)
    $clearBtn.ForeColor = [System.Drawing.Color]::White
    $clearBtn.Add_Click({
        if ($script:history.Count -eq 0) { return }
        $ans = [System.Windows.Forms.MessageBox]::Show(
            "Clear all 5-star drop logs?",
            "Clear Log",
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Question
        )
        if ($ans -eq [System.Windows.Forms.DialogResult]::Yes) {
            $script:history.Clear()
            & $populate
            Update-CounterDisplay
            Save-Config
            Save-TextLog
        }
    })
    $logForm.Controls.Add($clearBtn)

    $closeBtn = New-Object System.Windows.Forms.Button
    $closeBtn.Text = "Close"
    $closeBtn.Location = New-Object System.Drawing.Point(520, 278)
    $closeBtn.Size = New-Object System.Drawing.Size(90, 32)
    $closeBtn.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $closeBtn.BackColor = [System.Drawing.Color]::FromArgb(55, 45, 70)
    $closeBtn.ForeColor = [System.Drawing.Color]::White
    $closeBtn.Add_Click({ $logForm.Close() })
    $logForm.Controls.Add($closeBtn)

    $logForm.Add_Shown({
        if ($captureCheck.Checked) {
            [void][NativeMethods]::SetWindowDisplayAffinity($logForm.Handle, [uint32]0x11)
        }
    })

    [void]$logForm.ShowDialog($form)
    $logForm.Dispose()
}

function Load-Config {
    if (-not (Test-Path -LiteralPath $script:configPath)) { return }
    try {
        $raw = Get-Content -LiteralPath $script:configPath -Raw -Encoding UTF8
        if ([string]::IsNullOrWhiteSpace($raw)) { return }
        $data = $raw | ConvertFrom-Json
        if ($null -ne $data.rolls) { $script:rolls = [Math]::Max(0, [int]$data.rolls) }
        if ($null -ne $data.roundStartRolls) { $script:roundStartRolls = [Math]::Max(0, [int]$data.roundStartRolls) } else { $script:roundStartRolls = $script:rolls }
        if ($null -ne $data.rollsUsedThis5Star) { $script:rollsUsedThis5Star = [Math]::Max(0, [int]$data.rollsUsedThis5Star) }
        if ($null -ne $data.characterPity) { $script:characterPity = [Math]::Max(0, [Math]::Min(90, [int]$data.characterPity)) }
        if ($null -ne $data.weaponPity) { $script:weaponPity = [Math]::Max(0, [Math]::Min(80, [int]$data.weaponPity)) }
        if ($data.activeBanner -in @("Character", "Weapon")) { $script:activeBanner = $data.activeBanner }
        if ($null -ne $data.charGuaranteed) { $script:charGuaranteed = [bool]$data.charGuaranteed }
        if ($null -ne $data.weapGuaranteed) { $script:weapGuaranteed = [bool]$data.weapGuaranteed }
        if ($null -ne $data.opacityPct) {
            $script:opacityPct = [Math]::Max(30, [Math]::Min(100, [int]$data.opacityPct))
            $opacityBar.Value = $script:opacityPct
            $opacityLabel.Text = "Opacity: $script:opacityPct%"
            $form.Opacity = $script:opacityPct / 100.0
        }
        if ($null -ne $data.hideFromCapture) { $captureCheck.Checked = [bool]$data.hideFromCapture }

        if ($null -ne $data.history) {
            $script:history.Clear()
            foreach ($h in @($data.history)) {
                $resStr = if ($null -ne $h.result -and -not [string]::IsNullOrWhiteSpace($h.result)) {
                    [string]$h.result
                } elseif ($h.won5050) {
                    "Won 50/50"
                } else {
                    "Lost 50/50"
                }
                $usedVal = if ($null -ne $h.usedRolls) { [int]$h.usedRolls } else { [int]$h.pity }
                $startVal = if ($null -ne $h.startRolls) { [int]$h.startRolls } else { [int]$h.rollsLeft + $usedVal }

                [void]$script:history.Add([ordered]@{
                    time       = [string]$h.time
                    banner     = [string]$h.banner
                    pity       = [int]$h.pity
                    maxPity    = [int]$h.maxPity
                    startRolls = $startVal
                    usedRolls  = $usedVal
                    rollsLeft  = [int]$h.rollsLeft
                    result     = $resStr
                })
            }
        }

        if (-not [string]::IsNullOrWhiteSpace($data.iconFile)) {
            $localPath = Join-Path $PSScriptRoot $data.iconFile
            if (Load-IconImage $localPath) {
                $script:iconFile = $data.iconFile
            }
        } elseif (-not [string]::IsNullOrWhiteSpace($data.iconPath)) {
            if (Import-IconImage $data.iconPath) {
                Save-Config
            }
        }
        Sync-NumericInputs
    } catch { }
}

# Header / wish icon
$picture = New-Object System.Windows.Forms.PictureBox
$picture.Location = New-Object System.Drawing.Point(235, 12)
$picture.Size = New-Object System.Drawing.Size(72, 72)
$picture.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::Zoom
$picture.BackColor = [System.Drawing.Color]::Transparent
$form.Controls.Add($picture)

$rollLabel = New-Label "$symMul 0" 316 14 220 68 38 ([System.Drawing.Color]::White) $true
$rollLabel.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
$form.Controls.Add($rollLabel)

$roundInfoLabel = New-Label "Start: 0  |  Used this 5$symStar`: 0" 90 86 380 20 8.5 ([System.Drawing.Color]::FromArgb(165, 200, 225)) $true
$form.Controls.Add($roundInfoLabel)

# Banner mode switch + Guarantee status toggle
$charModeBtn = New-Object System.Windows.Forms.Button
$charModeBtn.Text = "Character Banner"
$charModeBtn.Location = New-Object System.Drawing.Point(65, 112)
$charModeBtn.Size = New-Object System.Drawing.Size(145, 28)
$charModeBtn.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$charModeBtn.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$charModeBtn.Add_Click({
    $script:activeBanner = "Character"
    Update-BannerUI
    Save-Config
})

$weapModeBtn = New-Object System.Windows.Forms.Button
$weapModeBtn.Text = "Weapon Banner"
$weapModeBtn.Location = New-Object System.Drawing.Point(218, 112)
$weapModeBtn.Size = New-Object System.Drawing.Size(145, 28)
$weapModeBtn.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$weapModeBtn.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$weapModeBtn.Add_Click({
    $script:activeBanner = "Weapon"
    Update-BannerUI
    Save-Config
})

$guaranteeBtn = New-Object System.Windows.Forms.Button
$guaranteeBtn.Text = "Status: 50/50"
$guaranteeBtn.Location = New-Object System.Drawing.Point(371, 112)
$guaranteeBtn.Size = New-Object System.Drawing.Size(134, 28)
$guaranteeBtn.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$guaranteeBtn.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
$guaranteeBtn.Add_Click({
    Set-ActiveGuaranteed (-not (Get-ActiveGuaranteed))
    Update-BannerUI
    Save-Config
})
$form.Controls.AddRange(@($charModeBtn, $weapModeBtn, $guaranteeBtn))

# Pity labels
$characterLabel = New-Label "Character pity : 00 / 90" 20 146 530 34 21 ([System.Drawing.Color]::White) $true
$weaponLabel = New-Label "Weapon pity : 00 / 80" 20 182 530 34 21 ([System.Drawing.Color]::White) $true
$form.Controls.AddRange(@($characterLabel, $weaponLabel))

# Pull buttons
$plusOne = New-Object System.Windows.Forms.Button
$plusOne.Text = "+1"
$plusOne.Location = New-Object System.Drawing.Point(105, 224)
$plusOne.Size = New-Object System.Drawing.Size(155, 40)

$plusTen = New-Object System.Windows.Forms.Button
$plusTen.Text = "+10"
$plusTen.Location = New-Object System.Drawing.Point(300, 224)
$plusTen.Size = New-Object System.Drawing.Size(155, 40)

foreach ($button in @($plusOne, $plusTen)) {
    $button.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $button.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(105, 83, 135)
    $button.BackColor = [System.Drawing.Color]::FromArgb(42, 34, 54)
    $button.ForeColor = [System.Drawing.Color]::White
    $button.Font = New-Object System.Drawing.Font("Segoe UI", 15, [System.Drawing.FontStyle]::Bold)
    $form.Controls.Add($button)
}
$plusOne.Add_Click({ Add-Pulls 1 })
$plusTen.Add_Click({ Add-Pulls 10 })

# 5-Star Stamp buttons
$winStampBtn = New-Object System.Windows.Forms.Button
$winStampBtn.Text = "$symStar Won 50/50"
$winStampBtn.Location = New-Object System.Drawing.Point(105, 272)
$winStampBtn.Size = New-Object System.Drawing.Size(118, 28)
$winStampBtn.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$winStampBtn.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
$winStampBtn.Add_Click({ Record-FiveStar $true })

$loseStampBtn = New-Object System.Windows.Forms.Button
$loseStampBtn.Text = "$symStar Lost 50/50"
$loseStampBtn.Location = New-Object System.Drawing.Point(231, 272)
$loseStampBtn.Size = New-Object System.Drawing.Size(118, 28)
$loseStampBtn.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$loseStampBtn.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
$loseStampBtn.Add_Click({ Record-FiveStar $false })

$logButton = New-Object System.Windows.Forms.Button
$logButton.Text = "$symStar Log (0)"
$logButton.Location = New-Object System.Drawing.Point(357, 272)
$logButton.Size = New-Object System.Drawing.Size(98, 28)
$logButton.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$logButton.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(115, 95, 145)
$logButton.BackColor = [System.Drawing.Color]::FromArgb(40, 35, 52)
$logButton.ForeColor = [System.Drawing.Color]::FromArgb(230, 220, 245)
$logButton.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
$logButton.Add_Click({ Show-HistoryDialog })

$form.Controls.AddRange(@($winStampBtn, $loseStampBtn, $logButton))

$lastStampLabel = New-Label "Last 5$symStar`: No drops recorded yet" 15 304 535 22 8.5 ([System.Drawing.Color]::FromArgb(235, 205, 130)) $true
$form.Controls.Add($lastStampLabel)

# Initial values
$settingsTitle = New-Label "INITIAL VALUES" 20 332 150 22 9 ([System.Drawing.Color]::FromArgb(180, 170, 195)) $true
$form.Controls.Add($settingsTitle)

function New-Numeric($x, $y, $max, $value) {
    $n = New-Object System.Windows.Forms.NumericUpDown
    $n.Location = New-Object System.Drawing.Point($x, $y)
    $n.Size = New-Object System.Drawing.Size(105, 28)
    $n.Minimum = 0
    $n.Maximum = $max
    $n.Value = [decimal]$value
    $n.BackColor = [System.Drawing.Color]::FromArgb(35, 31, 43)
    $n.ForeColor = [System.Drawing.Color]::White
    return $n
}

$rollInput = New-Numeric 20 356 1000000 0
$characterInput = New-Numeric 195 356 90 0
$weaponInput = New-Numeric 370 356 80 0
$form.Controls.AddRange(@($rollInput, $characterInput, $weaponInput))

$form.Controls.Add((New-Label "Rolls" 20 384 105 22 9 ([System.Drawing.Color]::Silver)))
$form.Controls.Add((New-Label "Character" 195 384 105 22 9 ([System.Drawing.Color]::Silver)))
$form.Controls.Add((New-Label "Weapon" 370 384 105 22 9 ([System.Drawing.Color]::Silver)))

$applyButton = New-Object System.Windows.Forms.Button
$applyButton.Text = "Apply values"
$applyButton.Location = New-Object System.Drawing.Point(20, 412)
$applyButton.Size = New-Object System.Drawing.Size(100, 32)
$applyButton.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$applyButton.BackColor = [System.Drawing.Color]::FromArgb(55, 45, 70)
$applyButton.ForeColor = [System.Drawing.Color]::White
$applyButton.Add_Click({
    $script:rolls = [int]$rollInput.Value
    $script:roundStartRolls = $script:rolls
    $script:rollsUsedThis5Star = 0
    $script:characterPity = [int]$characterInput.Value
    $script:weaponPity = [int]$weaponInput.Value
    $script:lastPullWasTen = $false
    $script:lastTenConsumedSlot = 0
    Update-CounterDisplay
    Save-Config
})
$form.Controls.Add($applyButton)

$resetButton = New-Object System.Windows.Forms.Button
$resetButton.Text = "Reset"
$resetButton.Location = New-Object System.Drawing.Point(128, 412)
$resetButton.Size = New-Object System.Drawing.Size(72, 32)
$resetButton.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$resetButton.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(145, 70, 85)
$resetButton.BackColor = [System.Drawing.Color]::FromArgb(85, 35, 45)
$resetButton.ForeColor = [System.Drawing.Color]::White
$resetButton.Add_Click({
    $ans = [System.Windows.Forms.MessageBox]::Show(
        "Reset Rolls, Pity, and Guarantee status?`n(Your PNG icon and 5-star log will be kept)",
        "Reset Counter",
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Question
    )
    if ($ans -eq [System.Windows.Forms.DialogResult]::Yes) {
        $script:rolls = 0
        $script:roundStartRolls = 0
        $script:rollsUsedThis5Star = 0
        $script:characterPity = 0
        $script:weaponPity = 0
        $script:charGuaranteed = $false
        $script:weapGuaranteed = $false
        $script:lastPullWasTen = $false
        $script:lastTenConsumedSlot = 0
        Sync-NumericInputs
        Update-CounterDisplay
        Save-Config
    }
})
$form.Controls.Add($resetButton)

$pngButton = New-Object System.Windows.Forms.Button
$pngButton.Text = "Load PNG..."
$pngButton.Location = New-Object System.Drawing.Point(208, 412)
$pngButton.Size = New-Object System.Drawing.Size(95, 32)
$pngButton.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$pngButton.BackColor = [System.Drawing.Color]::FromArgb(55, 45, 70)
$pngButton.ForeColor = [System.Drawing.Color]::White
$pngButton.Add_Click({
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.Filter = "PNG images (*.png)|*.png|Image files (*.png;*.jpg;*.jpeg)|*.png;*.jpg;*.jpeg"
    $dialog.Title = "Choose your wish icon"
    if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        if (Import-IconImage $dialog.FileName) {
            Save-Config
        } else {
            [System.Windows.Forms.MessageBox]::Show("Could not load this image.", "Gacha Counter")
        }
    }
    $dialog.Dispose()
})
$form.Controls.Add($pngButton)

$captureCheck = New-Object System.Windows.Forms.CheckBox
$captureCheck.Text = "Hide this window from supported screen capture"
$captureCheck.Location = New-Object System.Drawing.Point(312, 410)
$captureCheck.Size = New-Object System.Drawing.Size(235, 36)
$captureCheck.Checked = $true
$captureCheck.ForeColor = [System.Drawing.Color]::FromArgb(210, 205, 220)
$captureCheck.BackColor = [System.Drawing.Color]::Transparent
$captureCheck.Font = New-Object System.Drawing.Font("Segoe UI", 8)
$captureCheck.Add_CheckedChanged({
    if ($form.IsHandleCreated) {
        $affinity = if ($captureCheck.Checked) { [uint32]0x11 } else { [uint32]0x00 }
        $ok = [NativeMethods]::SetWindowDisplayAffinity($form.Handle, $affinity)
        if (-not $ok -and $captureCheck.Checked) {
            [System.Windows.Forms.MessageBox]::Show(
                "Windows could not enable capture exclusion. Try running on Windows 10 version 2004 or newer.",
                "Capture exclusion"
            )
        }
        Save-Config
    }
})
$form.Controls.Add($captureCheck)

# Opacity slider row
$opacityLabel = New-Label "Opacity: 100%" 20 452 95 22 8.5 ([System.Drawing.Color]::FromArgb(200, 195, 215)) $true
$opacityLabel.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
$form.Controls.Add($opacityLabel)

$opacityBar = New-Object System.Windows.Forms.TrackBar
$opacityBar.Location = New-Object System.Drawing.Point(118, 449)
$opacityBar.Size = New-Object System.Drawing.Size(425, 26)
$opacityBar.AutoSize = $false
$opacityBar.Minimum = 30
$opacityBar.Maximum = 100
$opacityBar.Value = 100
$opacityBar.TickStyle = [System.Windows.Forms.TickStyle]::None
$opacityBar.BackColor = [System.Drawing.Color]::FromArgb(10, 9, 15)
$opacityBar.Add_Scroll({
    $script:opacityPct = [int]$opacityBar.Value
    $opacityLabel.Text = "Opacity: $script:opacityPct%"
    $form.Opacity = $script:opacityPct / 100.0
})
$opacityBar.Add_MouseUp({ Save-Config })
$opacityBar.Add_KeyUp({ Save-Config })
$form.Controls.Add($opacityBar)

$note = New-Label "Active: Character Banner - +1 / +10 uses shared Rolls & updates Character Pity." 15 480 535 22 8 ([System.Drawing.Color]::FromArgb(155, 148, 168))
$form.Controls.Add($note)

$form.Add_Shown({
    if ($captureCheck.Checked) {
        $ok = [NativeMethods]::SetWindowDisplayAffinity($form.Handle, [uint32]0x11)
        if (-not $ok) {
            $captureCheck.Checked = $false
            Save-Config
            [System.Windows.Forms.MessageBox]::Show(
                "Capture exclusion could not be enabled. The overlay may appear in some recordings.",
                "Capture exclusion"
            )
        }
    }
})

$form.Add_FormClosed({
    Save-Config
    if ($script:iconImage) { $script:iconImage.Dispose() }
})

Load-Config
Update-CounterDisplay
[void]$form.ShowDialog()