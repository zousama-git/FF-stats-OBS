Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$dir        = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
$stateFile  = Join-Path $dir "ff_stats.json"
$obsFile    = Join-Path $dir "stats.txt"
$cardBgFile = Join-Path $dir "card_bg.png"
$cardFile   = Join-Path $dir "stats_card.png"
$cardTmp    = Join-Path $dir "stats_card.tmp.png"
$inv        = [System.Globalization.CultureInfo]::InvariantCulture

if (Test-Path $stateFile) {
    $state = Get-Content $stateFile -Raw | ConvertFrom-Json
} else {
    $state = [PSCustomObject]@{ wins = 125; matches = 142; stars = 134 }
}

# Resolve condensed esports font cleanly
function Get-CardFont([float]$size, [System.Drawing.FontStyle]$style = [System.Drawing.FontStyle]::Regular) {
    $candidates = @("Bahnschrift SemiBold Condensed", "Bahnschrift Condensed", "Arial Narrow", "Segoe UI")
    $installed = (New-Object System.Drawing.Text.InstalledFontCollection).Families | ForEach-Object { $_.Name }
    foreach ($name in $candidates) {
        if ($installed -contains $name) {
            $family = New-Object System.Drawing.FontFamily($name)
            if (-not $family.IsStyleAvailable($style)) {
                $style = [System.Drawing.FontStyle]::Regular
            }
            return New-Object System.Drawing.Font($family, $size, $style, [System.Drawing.GraphicsUnit]::Pixel)
        }
    }
    return New-Object System.Drawing.Font("Segoe UI", $size, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
}

function Add-RoundedRect([System.Drawing.Drawing2D.GraphicsPath]$path, [float]$x, [float]$y, [float]$w, [float]$h, [float]$r) {
    $d = $r * 2
    if ($d -gt $w) { $d = $w }
    if ($d -gt $h) { $d = $h }
    $path.AddArc($x, $y, $d, $d, 180, 90)
    $path.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $path.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
    $path.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $path.CloseFigure()
}

function New-StarPoints([float]$cx, [float]$cy, [float]$outerR, [float]$innerR) {
    $pts = New-Object System.Drawing.PointF[] 10
    for ($i = 0; $i -lt 10; $i++) {
        $angle = (-90 + $i * 36) * [Math]::PI / 180.0
        $r = if ($i % 2 -eq 0) { $outerR } else { $innerR }
        $pts[$i] = New-Object System.Drawing.PointF(
            ($cx + [float]([Math]::Cos($angle) * $r)),
            ($cy + [float]([Math]::Sin($angle) * $r))
        )
    }
    return $pts
}

function Draw-GoldStar([System.Drawing.Graphics]$g, [float]$cx, [float]$cy, [float]$outerR) {
    $innerR = $outerR * 0.44
    $shadowPts = New-StarPoints $cx ($cy + 2.0) $outerR $innerR
    $shadowBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(140, 0, 0, 0))
    $g.FillPolygon($shadowBrush, $shadowPts)
    $shadowBrush.Dispose()

    $pts = New-StarPoints $cx $cy $outerR $innerR
    $rect = New-Object System.Drawing.RectangleF(($cx - $outerR), ($cy - $outerR), ($outerR * 2), ($outerR * 2))
    $grad = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
        $rect,
        [System.Drawing.Color]::FromArgb(255, 255, 232, 95),
        [System.Drawing.Color]::FromArgb(255, 235, 150, 22),
        [System.Drawing.Drawing2D.LinearGradientMode]::Vertical
    )
    $g.FillPolygon($grad, $pts)
    $grad.Dispose()

    $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(210, 175, 95, 10), 1.4)
    $pen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
    $g.DrawPolygon($pen, $pts)
    $pen.Dispose()

    # Subtle glossy inner facet highlight
    $topPts = New-Object System.Drawing.PointF[] 4
    $topPts[0] = $pts[0]
    $topPts[1] = $pts[1]
    $topPts[2] = New-Object System.Drawing.PointF($cx, $cy)
    $topPts[3] = $pts[9]
    $hiBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(70, 255, 255, 220))
    $g.FillPolygon($hiBrush, $topPts)
    $hiBrush.Dispose()
}

# Helper: render an icon on a transparent 2x canvas so cutouts show the real background through
function Draw-IconLayer([System.Drawing.Graphics]$g, [float]$cx, [float]$cy, [float]$s, [scriptblock]$drawProc) {
    $pad = 8
    $dim = [int]([Math]::Ceiling($s) + $pad * 2)
    $iconBmp = New-Object System.Drawing.Bitmap($dim, $dim, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $ig = [System.Drawing.Graphics]::FromImage($iconBmp)
    $ig.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $ig.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    & $drawProc $ig ($dim / 2.0) ($dim / 2.0) $s
    $ig.Dispose()

    # Subtle soft drop shadow below the icon
    $shBmp = New-Object System.Drawing.Bitmap($dim, $dim, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $sg = [System.Drawing.Graphics]::FromImage($shBmp)
    $cm = New-Object System.Drawing.Imaging.ColorMatrix
    $cm.Matrix00 = 0; $cm.Matrix11 = 0; $cm.Matrix22 = 0
    $cm.Matrix33 = 0.45
    $ia = New-Object System.Drawing.Imaging.ImageAttributes
    $ia.SetColorMatrix($cm)
    $sg.DrawImage($iconBmp, (New-Object System.Drawing.Rectangle(0, 0, $dim, $dim)), 0, 0, $dim, $dim, [System.Drawing.GraphicsUnit]::Pixel, $ia)
    $sg.Dispose()
    $ia.Dispose()

    $dx = [float]($cx - $dim / 2.0)
    $dy = [float]($cy - $dim / 2.0)
    $g.DrawImage($shBmp, $dx, ($dy + 2.0))
    $g.DrawImage($iconBmp, $dx, $dy)
    $shBmp.Dispose()
    $iconBmp.Dispose()
}

# Icon 1: Trophy (Win Rate)
function Draw-TrophyIcon([System.Drawing.Graphics]$g, [float]$cx, [float]$cy, [float]$s) {
    Draw-IconLayer $g $cx $cy $s {
        param($ig, $icx, $icy, $sz)
        $white = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(245, 232, 232, 238))
        $clear = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::Transparent)
        $penW  = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(245, 232, 232, 238), ($sz * 0.10))
        $penW.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
        $penW.EndCap   = [System.Drawing.Drawing2D.LineCap]::Round
        $penW.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round

        $x = $icx - $sz * 0.5
        $y = $icy - $sz * 0.5

        $ig.DrawArc($penW, $x + $sz * 0.04, $y + $sz * 0.15, $sz * 0.28, $sz * 0.34, 90, 180)
        $ig.DrawArc($penW, $x + $sz * 0.68, $y + $sz * 0.15, $sz * 0.28, $sz * 0.34, 270, 180)

        $cup = New-Object System.Drawing.Drawing2D.GraphicsPath
        $cup.AddLine($x + $sz * 0.22, $y + $sz * 0.08, $x + $sz * 0.78, $y + $sz * 0.08)
        $cup.AddBezier($x + $sz * 0.78, $y + $sz * 0.08, $x + $sz * 0.78, $y + $sz * 0.56, $x + $sz * 0.64, $y + $sz * 0.62, $x + $sz * 0.50, $y + $sz * 0.64)
        $cup.AddBezier($x + $sz * 0.50, $y + $sz * 0.64, $x + $sz * 0.36, $y + $sz * 0.62, $x + $sz * 0.22, $y + $sz * 0.56, $x + $sz * 0.22, $y + $sz * 0.08)
        $cup.CloseFigure()
        $ig.FillPath($white, $cup)
        $cup.Dispose()

        $ig.FillRectangle($white, $x + $sz * 0.43, $y + $sz * 0.60, $sz * 0.14, $sz * 0.20)
        $base = New-Object System.Drawing.Drawing2D.GraphicsPath
        Add-RoundedRect $base ($x + $sz * 0.25) ($y + $sz * 0.78) ($sz * 0.50) ($sz * 0.14) ($sz * 0.05)
        $ig.FillPath($white, $base)
        $base.Dispose()

        $ig.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceCopy
        $starCut = New-StarPoints $icx ($y + $sz * 0.33) ($sz * 0.14) ($sz * 0.06)
        $ig.FillPolygon($clear, $starCut)
        $ig.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceOver

        $white.Dispose(); $clear.Dispose(); $penW.Dispose()
    }
}

# Icon 2: Gamepad Controller (Games Today)
function Draw-GamepadIcon([System.Drawing.Graphics]$g, [float]$cx, [float]$cy, [float]$s) {
    Draw-IconLayer $g $cx $cy $s {
        param($ig, $icx, $icy, $sz)
        $white = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(245, 232, 232, 238))
        $clear = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::Transparent)

        $x = $icx - $sz * 0.5
        $y = $icy - $sz * 0.5

        $body = New-Object System.Drawing.Drawing2D.GraphicsPath
        Add-RoundedRect $body ($x + $sz * 0.04) ($y + $sz * 0.24) ($sz * 0.92) ($sz * 0.52) ($sz * 0.24)
        $gripL = New-Object System.Drawing.Drawing2D.GraphicsPath
        $gripL.AddEllipse($x + $sz * 0.04, $y + $sz * 0.32, $sz * 0.34, $sz * 0.48)
        $gripR = New-Object System.Drawing.Drawing2D.GraphicsPath
        $gripR.AddEllipse($x + $sz * 0.62, $y + $sz * 0.32, $sz * 0.34, $sz * 0.48)
        $shL = New-Object System.Drawing.Drawing2D.GraphicsPath
        Add-RoundedRect $shL ($x + $sz * 0.14) ($y + $sz * 0.18) ($sz * 0.20) ($sz * 0.10) ($sz * 0.04)
        $shR = New-Object System.Drawing.Drawing2D.GraphicsPath
        Add-RoundedRect $shR ($x + $sz * 0.66) ($y + $sz * 0.18) ($sz * 0.20) ($sz * 0.10) ($sz * 0.04)

        foreach ($p in @($shL, $shR, $gripL, $gripR, $body)) {
            $ig.FillPath($white, $p)
            $p.Dispose()
        }

        $ig.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceCopy
        $notch = New-Object System.Drawing.Drawing2D.GraphicsPath
        $notch.AddEllipse($x + $sz * 0.31, $y + $sz * 0.64, $sz * 0.38, $sz * 0.28)
        $ig.FillPath($clear, $notch)
        $notch.Dispose()

        $ig.FillRectangle($clear, $x + $sz * 0.26, $y + $sz * 0.36, $sz * 0.075, $sz * 0.23)
        $ig.FillRectangle($clear, $x + $sz * 0.18, $y + $sz * 0.435, $sz * 0.235, $sz * 0.075)

        $rBtn = $sz * 0.09
        $ig.FillEllipse($clear, $x + $sz * 0.67, $y + $sz * 0.34, $rBtn, $rBtn)
        $ig.FillEllipse($clear, $x + $sz * 0.77, $y + $sz * 0.45, $rBtn, $rBtn)
        $ig.FillEllipse($clear, $x + $sz * 0.59, $y + $sz * 0.46, $rBtn, $rBtn)
        $ig.FillEllipse($clear, $x + $sz * 0.68, $y + $sz * 0.54, $rBtn, $rBtn)
        $ig.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceOver

        $white.Dispose(); $clear.Dispose()
    }
}

# Icon 3: Stacked Match Cards with Play Triangle (Total Games)
function Draw-TotalGamesIcon([System.Drawing.Graphics]$g, [float]$cx, [float]$cy, [float]$s) {
    Draw-IconLayer $g $cx $cy $s {
        param($ig, $icx, $icy, $sz)
        $white   = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(245, 232, 232, 238))
        $backCol = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(185, 215, 215, 228))
        $clear   = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::Transparent)

        $x = $icx - $sz * 0.5
        $y = $icy - $sz * 0.5

        $backCard = New-Object System.Drawing.Drawing2D.GraphicsPath
        Add-RoundedRect $backCard ($x + $sz * 0.24) ($y + $sz * 0.09) ($sz * 0.68) ($sz * 0.56) ($sz * 0.11)
        $ig.FillPath($backCol, $backCard)
        $backCard.Dispose()

        $ig.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceCopy
        $seam = New-Object System.Drawing.Drawing2D.GraphicsPath
        Add-RoundedRect $seam ($x + $sz * 0.03) ($y + $sz * 0.22) ($sz * 0.80) ($sz * 0.68) ($sz * 0.13)
        $ig.FillPath($clear, $seam)
        $seam.Dispose()
        $ig.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceOver

        $front = New-Object System.Drawing.Drawing2D.GraphicsPath
        Add-RoundedRect $front ($x + $sz * 0.09) ($y + $sz * 0.28) ($sz * 0.68) ($sz * 0.56) ($sz * 0.10)
        $ig.FillPath($white, $front)
        $front.Dispose()

        $ig.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceCopy
        $tri = New-Object System.Drawing.PointF[] 3
        $tri[0] = New-Object System.Drawing.PointF(($x + $sz * 0.34), ($y + $sz * 0.41))
        $tri[1] = New-Object System.Drawing.PointF(($x + $sz * 0.58), ($y + $sz * 0.56))
        $tri[2] = New-Object System.Drawing.PointF(($x + $sz * 0.34), ($y + $sz * 0.71))
        $ig.FillPolygon($clear, $tri)
        $ig.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceOver

        $white.Dispose(); $backCol.Dispose(); $clear.Dispose()
    }
}

function Save-PngAtomic([System.Drawing.Bitmap]$image, [string]$tmpPath, [string]$destPath) {
    $image.Save($tmpPath, [System.Drawing.Imaging.ImageFormat]::Png)
    for ($attempt = 0; $attempt -lt 5; $attempt++) {
        try {
            Move-Item -Path $tmpPath -Destination $destPath -Force -ErrorAction Stop
            break
        } catch {
            Start-Sleep -Milliseconds 60
        }
    }
}

function Render-StatsCard([double]$wr) {
    $W = 540
    $H = 540
    $bmp = New-Object System.Drawing.Bitmap($W, $H, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode      = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.InterpolationMode  = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.PixelOffsetMode    = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $g.TextRenderingHint  = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit

    # 1. Background template
    if (Test-Path $cardBgFile) {
        $bgBytes = [System.IO.File]::ReadAllBytes($cardBgFile)
        $bgMs = New-Object System.IO.MemoryStream(,$bgBytes)
        $bgImg = [System.Drawing.Image]::FromStream($bgMs)
        $g.DrawImage($bgImg, 0, 0, $W, $H)
        $bgImg.Dispose()
        $bgMs.Dispose()
    } else {
        $rectAll = New-Object System.Drawing.Rectangle(0, 0, $W, $H)
        $bgGrad = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
            $rectAll,
            [System.Drawing.Color]::FromArgb(255, 28, 18, 48),
            [System.Drawing.Color]::FromArgb(255, 16, 12, 24),
            [System.Drawing.Drawing2D.LinearGradientMode]::Vertical
        )
        $g.FillRectangle($bgGrad, $rectAll)
        $bgGrad.Dispose()
    }

    $cx = 268.0
    $leftMargin  = 46.0
    $rightMargin = 488.0

    # 2. Golden Star + Star Count centered below emblem
    $starText = [string]$state.stars
    $starFont = Get-CardFont 58 ([System.Drawing.FontStyle]::Bold)
    $starR    = 22.0
    $gap      = 10.0

    $sfNoPad = [System.Drawing.StringFormat]::GenericTypographic
    $textSize = $g.MeasureString($starText, $starFont, 400, $sfNoPad)
    $totalW   = ($starR * 2) + $gap + $textSize.Width
    $startX   = $cx - ($totalW / 2.0)
    $starCy   = 216.0

    Draw-GoldStar $g ($startX + $starR) ($starCy - 2.0) $starR

    $goldBrush   = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 247, 201, 72))
    $shadowBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(150, 0, 0, 0))
    $starTx = $startX + ($starR * 2) + $gap
    $starTy = $starCy - ($textSize.Height / 2.0) + 3.0
    $g.DrawString($starText, $starFont, $shadowBrush, ($starTx + 2.0), ($starTy + 2.0), $sfNoPad)
    $g.DrawString($starText, $starFont, $goldBrush, $starTx, $starTy, $sfNoPad)
    $starFont.Dispose()

    # 3. Subtle horizontal divider line
    $divPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(125, 165, 155, 185), 2.0)
    $g.DrawLine($divPen, $leftMargin, 270.0, $rightMargin, 270.0)
    $divPen.Dispose()

    # 4. Three Stat Rows
    $labelFont = Get-CardFont 32 ([System.Drawing.FontStyle]::Bold)
    $valueFont = Get-CardFont 36 ([System.Drawing.FontStyle]::Bold)
    $labelBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(245, 232, 232, 238))

    $sfLeft = New-Object System.Drawing.StringFormat
    $sfLeft.Alignment = [System.Drawing.StringAlignment]::Near
    $sfLeft.LineAlignment = [System.Drawing.StringAlignment]::Center

    $sfRight = New-Object System.Drawing.StringFormat
    $sfRight.Alignment = [System.Drawing.StringAlignment]::Far
    $sfRight.LineAlignment = [System.Drawing.StringAlignment]::Center

    $wrText    = "$($wr.ToString('F2', $inv))%"
    $todayText = [string]0
    $totalText = [string]$state.matches

    $rows = @(
        @{ y = 324.0; icon = "winrate"; label = "WIN RATE";    value = $wrText }
        @{ y = 406.0; icon = "today";   label = "GAMES TODAY"; value = $todayText }
        @{ y = 488.0; icon = "total";   label = "TOTAL GAMES"; value = $totalText }
    )

    foreach ($row in $rows) {
        $ry = [float]$row.y
        $iconCx = 68.0
        $iconSize = 40.0

        switch ($row.icon) {
            "winrate" { Draw-TrophyIcon $g $iconCx $ry $iconSize }
            "today"   { Draw-GamepadIcon $g $iconCx $ry $iconSize }
            "total"   { Draw-TotalGamesIcon $g $iconCx $ry $iconSize }
        }

        $labelRect = New-Object System.Drawing.RectangleF(108.0, ($ry - 26.0), 260.0, 52.0)
        $labelRectS = New-Object System.Drawing.RectangleF(109.5, ($ry - 24.5), 260.0, 52.0)
        $g.DrawString($row.label, $labelFont, $shadowBrush, $labelRectS, $sfLeft)
        $g.DrawString($row.label, $labelFont, $labelBrush, $labelRect, $sfLeft)

        $valRect = New-Object System.Drawing.RectangleF(280.0, ($ry - 26.0), ($rightMargin - 280.0), 52.0)
        $valRectS = New-Object System.Drawing.RectangleF(281.5, ($ry - 24.5), ($rightMargin - 280.0), 52.0)
        $g.DrawString($row.value, $valueFont, $shadowBrush, $valRectS, $sfRight)
        $g.DrawString($row.value, $valueFont, $goldBrush, $valRect, $sfRight)
    }

    $labelFont.Dispose()
    $valueFont.Dispose()
    $labelBrush.Dispose()
    $goldBrush.Dispose()
    $shadowBrush.Dispose()
    $sfLeft.Dispose()
    $sfRight.Dispose()
    $g.Dispose()

    # Atomic save full card PNG
    Save-PngAtomic $bmp $cardTmp $cardFile
    $bmp.Dispose()
}

# Build WinForms Counter UI with live card preview
$form = New-Object System.Windows.Forms.Form
$form.Text = "FF Stat Counter"
$form.Size = New-Object System.Drawing.Size(320, 385)
$form.TopMost = $true
$form.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#18181b")
$form.ForeColor = [System.Drawing.Color]::White
$form.FormBorderStyle = "FixedDialog"
$form.MaximizeBox = $false
$form.StartPosition = "CenterScreen"

$preview = New-Object System.Windows.Forms.PictureBox
$preview.Location = New-Object System.Drawing.Point(22, 12)
$preview.Size = New-Object System.Drawing.Size(260, 260)
$preview.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::Zoom
$form.Controls.Add($preview)

function New-Btn($text, $x, $w, $bg, $fg, $action) {
    $btn = New-Object System.Windows.Forms.Button
    $btn.Text = $text
    $btn.Location = New-Object System.Drawing.Point($x, 286)
    $btn.Size = New-Object System.Drawing.Size($w, 34)
    $btn.BackColor = [System.Drawing.ColorTranslator]::FromHtml($bg)
    $btn.ForeColor = [System.Drawing.ColorTranslator]::FromHtml($fg)
    $btn.FlatStyle = "Flat"
    $btn.FlatAppearance.BorderSize = 0
    $btn.Add_Click($action)
    $form.Controls.Add($btn)
}

function Update-Stats {
    $json = $state | ConvertTo-Json
    [System.IO.File]::WriteAllText($stateFile, $json, (New-Object System.Text.UTF8Encoding($false)))
    $wr = if ($state.matches -gt 0) { ($state.wins / $state.matches) * 100.0 } else { 0.0 }
    $star = [char]0x2605
    $dot  = [char]0x2022
    $text = "S40 ELITE MASTER $star$($state.stars)  $dot  $($wr.ToString('F2', $inv))% WR ($($state.wins)/$($state.matches))"
    [System.IO.File]::WriteAllText($obsFile, $text, (New-Object System.Text.UTF8Encoding($false)))
    Render-StatsCard $wr
    if (Test-Path $cardFile) {
        $bytes = [System.IO.File]::ReadAllBytes($cardFile)
        $ms = New-Object System.IO.MemoryStream(,$bytes)
        $newImg = [System.Drawing.Image]::FromStream($ms)
        $oldImg = $preview.Image
        $preview.Image = $newImg
        if ($null -ne $oldImg) { $oldImg.Dispose() }
        $ms.Dispose()
    }
}

New-Btn "+1 Win" 22 82 "#22c55e" "#052e16" {
    $state.wins++; $state.matches++; $state.stars++
    Update-Stats
}
New-Btn "+1 Loss" 111 82 "#ef4444" "#ffffff" {
    $state.matches++; $state.stars = [Math]::Max(0, $state.stars - 1)
    Update-Stats
}
New-Btn "Undo Win" 200 82 "#3f3f46" "#ffffff" {
    if ($state.wins -gt 0 -and $state.matches -gt 0) {
        $state.wins--; $state.matches--; $state.stars = [Math]::Max(0, $state.stars - 1)
        Update-Stats
    }
}

Update-Stats
[void]$form.ShowDialog()