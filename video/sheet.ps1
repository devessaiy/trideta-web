# Tiles out/stills/f<frame>.png into out/sheet.png (4 per row, labelled).
# Usage: powershell -File sheet.ps1 60 440 590
Add-Type -AssemblyName System.Drawing
$w = 300; $h = 533; $per = 4
$frames = $args
$rows = [math]::Ceiling($frames.Count / $per)
$bmp = New-Object System.Drawing.Bitmap ($w * $per), ($h * $rows)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.Clear([System.Drawing.Color]::White)
$g.InterpolationMode = 'HighQualityBicubic'
$font = New-Object System.Drawing.Font 'Arial', 16, ([System.Drawing.FontStyle]::Bold)
for ($i = 0; $i -lt $frames.Count; $i++) {
  $img = [System.Drawing.Image]::FromFile((Resolve-Path ("out/stills/f" + $frames[$i] + ".png")))
  $x = ($i % $per) * $w; $y = [math]::Floor($i / $per) * $h
  $g.DrawImage($img, $x, $y, $w, $h)
  $g.DrawString([string]$frames[$i], $font, [System.Drawing.Brushes]::Red, $x + 6, $y + 6)
  $img.Dispose()
}
$bmp.Save((Join-Path (Get-Location) 'out/sheet.png'), [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose(); $bmp.Dispose()
