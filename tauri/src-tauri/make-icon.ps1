# 生成 Tauri 所需的多尺寸 icon.ico（16/32/48/256，32bpp BMP DIB 格式，兼容 winres）
Add-Type -AssemblyName System.Drawing

$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$srcPng = 'C:\Users\Dou427\Desktop\agentTool\扑克女神谱\dsh-desktop\build\icon.png'
$outIco = Join-Path $dir 'icons\icon.ico'
New-Item -ItemType Directory -Force -Path (Split-Path $outIco) | Out-Null

$src = [System.Drawing.Image]::FromFile($srcPng)
$sizes = @(16, 32, 48, 256)
$blobs = New-Object System.Collections.Generic.List[byte[]]
$entries = New-Object System.Collections.Generic.List[byte[]]
$offset = 6 + 16 * $sizes.Count

foreach ($s in $sizes) {
    $bmp = New-Object System.Drawing.Bitmap($s, $s)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.DrawImage($src, 0, 0, $s, $s)
    $g.Dispose()

    $rect = New-Object System.Drawing.Rectangle(0, 0, $s, $s)
    $data = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $stride = $data.Stride
    $pixels = New-Object byte[] ($stride * $s)
    [System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $pixels, 0, $pixels.Length)
    $bmp.UnlockBits($data)
    $bmp.Dispose()

    # XOR 数据：GDI+ 内存自上而下，ICO 要求自下而上 → 行反转（BGRA 顺序无需转换）
    $xor = New-Object byte[] ($s * $s * 4)
    for ($y = 0; $y -lt $s; $y++) {
        $srcRow = ($s - 1 - $y) * $stride
        $dstRow = $y * $s * 4
        [Array]::Copy($pixels, $srcRow, $xor, $dstRow, $s * 4)
    }
    # AND 掩码：全 0（不透明），每行 32 位对齐
    $andStride = [math]::Ceiling($s / 32) * 4
    $and = New-Object byte[] ($andStride * $s)

    # BITMAPINFOHEADER（40 字节），biHeight = 2*s（XOR + AND）
    $dib = New-Object byte[] 40
    $dib[0] = 40
    $dib[4] = $s -band 0xFF; $dib[5] = ($s -shr 8) -band 0xFF; $dib[6] = ($s -shr 16) -band 0xFF; $dib[7] = ($s -shr 24) -band 0xFF
    $bh = $s * 2
    $dib[8] = $bh -band 0xFF; $dib[9] = ($bh -shr 8) -band 0xFF; $dib[10] = ($bh -shr 16) -band 0xFF; $dib[11] = ($bh -shr 24) -band 0xFF
    $dib[12] = 1
    $dib[14] = 32

    $blob = $dib + $xor + $and
    $blobs.Add($blob)

    # ICONDIRENTRY（16 字节）
    $entry = New-Object byte[] 16
    $entry[0] = if ($s -ge 256) { 0 } else { $s }
    $entry[1] = if ($s -ge 256) { 0 } else { $s }
    $entry[4] = 1
    $entry[6] = 32
    $len = $blob.Length
    $entry[8] = $len -band 0xFF; $entry[9] = ($len -shr 8) -band 0xFF; $entry[10] = ($len -shr 16) -band 0xFF; $entry[11] = ($len -shr 24) -band 0xFF
    $entry[12] = $offset -band 0xFF; $entry[13] = ($offset -shr 8) -band 0xFF; $entry[14] = ($offset -shr 16) -band 0xFF; $entry[15] = ($offset -shr 24) -band 0xFF
    $entries.Add($entry)
    $offset += $len
}

$src.Dispose()

$header = New-Object byte[] 6
$header[2] = 1
$header[4] = $sizes.Count -band 0xFF

$ms = New-Object System.IO.MemoryStream
$ms.Write($header, 0, 6)
foreach ($e in $entries) { $ms.Write($e, 0, 16) }
foreach ($b in $blobs) { $ms.Write($b, 0, $b.Length) }
[System.IO.File]::WriteAllBytes($outIco, $ms.ToArray())
$ms.Dispose()
Write-Output ("ico saved: " + $outIco + " (" + [math]::Round((Get-Item $outIco).Length/1KB,1) + " KB)")
