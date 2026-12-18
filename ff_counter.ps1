Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$dir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
$stateFile = Join-Path $dir "ff_stats.json"
$obsFile   = Join-Path $dir "stats.txt"

if (Test-Path $stateFile) {
    $state = Get-Content $stateFile -Raw | ConvertFrom-Json
} else {
    $state = [PSCustomObject]@{ wins = 125; matches = 142; stars = 134 }
}

$form = New-Object System.Windows.Forms.Form
$form.Text = "FF Stat Counter"
$form.Size = New-Object System.Drawing.Size(340, 125)
$form.TopMost = $true
$form.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#18181b")
$form.FormBorderStyle = "FixedDialog"
$form.MaximizeBox = $false

$label = New-Object System.Windows.Forms.Label
$label.Location = New-Object System.Drawing.Point(10, 12)
$label.Size = New-Object System.Drawing.Size(305, 25)
$label.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#facc15")
$label.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$label.TextAlign = "MiddleCenter"
$form.Controls.Add($label)

function Update-Stats {
    $state | ConvertTo-Json | Set-Content $stateFile -Encoding UTF8
    $wr = if ($state.matches -gt 0) { ($state.wins / $state.matches) * 100 } else { 0 }
    $star = [char]0x2605
    $dot  = [char]0x2022
    $text = "S40 ELITE MASTER $star$($state.stars)  $dot  $($wr.ToString('F2'))% WR ($($state.wins)/$($state.matches))"
    [System.IO.File]::WriteAllText($obsFile, $text, (New-Object System.Text.UTF8Encoding($false)))
    $label.Text = $text
}

function New-Btn($text, $x, $bg, $fg, $action) {
    $btn = New-Object System.Windows.Forms.Button
    $btn.Text = $text
    $btn.Location = New-Object System.Drawing.Point($x, 48)
    $btn.Size = New-Object System.Drawing.Size(95, 30)
    $btn.BackColor = [System.Drawing.ColorTranslator]::FromHtml($bg)
    $btn.ForeColor = [System.Drawing.ColorTranslator]::FromHtml($fg)
    $btn.FlatStyle = "Flat"
    $btn.Add_Click($action)
    $form.Controls.Add($btn)
}

New-Btn "+1 Win" 15 "#22c55e" "#000000" {
    $state.wins++; $state.matches++; $state.stars++
    Update-Stats
}

New-Btn "+1 Loss" 118 "#ef4444" "#ffffff" {
    $state.matches++; $state.stars = [Math]::Max(0, $state.stars - 1)
    Update-Stats
}

New-Btn "Undo Win" 221 "#3f3f46" "#ffffff" {
    if ($state.wins -gt 0 -and $state.matches -gt 0) {
        $state.wins--; $state.matches--; $state.stars = [Math]::Max(0, $state.stars - 1)
        Update-Stats
    }
}

Update-Stats
[void]$form.ShowDialog()