# 生成桌面应用图标 build/icon.png（512x512，electron-builder 会自动转成 .ico）
Add-Type -AssemblyName System.Drawing

$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$size = 512
$bmp = New-Object System.Drawing.Bitmap($size, $size)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
$g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
$g.Clear([System.Drawing.Color]::Transparent)

# 圆角矩形背景
$r = 100
$path = New-Object System.Drawing.Drawing2D.GraphicsPath
$path.AddArc(0, 0, $r, $r, 180, 90)
$path.AddArc($size - $r, 0, $r, $r, 270, 90)
$path.AddArc($size - $r, $size - $r, $r, $r, 0, 90)
$path.AddArc(0, $size - $r, $r, $r, 90, 90)
$path.CloseFigure()

$bgRect = [System.Drawing.Rectangle]::new(0, 0, $size, $size)
$bg = New-Object System.Drawing.Drawing2D.LinearGradientBrush -ArgumentList @(
    $bgRect,
    ([System.Drawing.Color]::FromArgb(255, 37, 47, 92)),
    ([System.Drawing.Color]::FromArgb(255, 12, 16, 36)),
    ([System.Drawing.Drawing2D.LinearGradientMode]::Vertical))
$g.FillPath($bg, $path)
$bg.Dispose()
$path.Dispose()

# 主菱形（渐变填充）
$cx = 256
$cy = 224
$half = 92
$diamond = New-Object System.Drawing.Drawing2D.GraphicsPath
$diamondPts = [System.Drawing.PointF[]]@(
    [System.Drawing.PointF]::new($cx, $cy - $half),
    [System.Drawing.PointF]::new($cx + $half, $cy),
    [System.Drawing.PointF]::new($cx, $cy + $half),
    [System.Drawing.PointF]::new($cx - $half, $cy))
$diamond.AddPolygon($diamondPts)

$dgRect = [System.Drawing.RectangleF]::new($cx - $half, $cy - $half, $half * 2, $half * 2)
$dg = New-Object System.Drawing.Drawing2D.LinearGradientBrush -ArgumentList @(
    $dgRect,
    ([System.Drawing.Color]::FromArgb(255, 103, 232, 249)),
    ([System.Drawing.Color]::FromArgb(255, 139, 123, 255)),
    ([System.Drawing.Drawing2D.LinearGradientMode]::ForwardDiagonal))
$g.FillPath($dg, $diamond)
$dg.Dispose()
$diamond.Dispose()

# 内部白色小菱形
$innerHalf = 44
$inner = New-Object System.Drawing.Drawing2D.GraphicsPath
$innerPts = [System.Drawing.PointF[]]@(
    [System.Drawing.PointF]::new($cx, $cy - $innerHalf),
    [System.Drawing.PointF]::new($cx + $innerHalf, $cy),
    [System.Drawing.PointF]::new($cx, $cy + $innerHalf),
    [System.Drawing.PointF]::new($cx - $innerHalf, $cy))
$inner.AddPolygon($innerPts)
$g.FillPath([System.Drawing.Brushes]::White, $inner)
$inner.Dispose()

# DSH 文字
$font = New-Object System.Drawing.Font('Segoe UI Black', 112, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
$sf = New-Object System.Drawing.StringFormat
$sf.Alignment = [System.Drawing.StringAlignment]::Center
$sf.LineAlignment = [System.Drawing.StringAlignment]::Center
$textRect = [System.Drawing.RectangleF]::new(0, 356, 512, 130)
$g.DrawString('DSH', $font, [System.Drawing.Brushes]::White, $textRect, $sf)
$font.Dispose()
$sf.Dispose()

$g.Dispose()
$out = Join-Path $dir 'icon.png'
$bmp.Save($out, [System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
Write-Output "icon saved: $out"
