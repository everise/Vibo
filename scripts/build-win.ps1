<#
  在 Windows 上构建 Vibo 的 NSIS 安装包（.exe）
  本脚本同时负责：
    1. 生成安装器品牌资源（icon.ico / *.bmp）—— 若已存在可用 -SkipAssets 跳过
    2. electron-vite build
    3. electron-builder --win --x64

  用法（Windows PowerShell 5.1 与 PowerShell 7 均可）：
    powershell -ExecutionPolicy Bypass -File scripts\build-win.ps1
    powershell -ExecutionPolicy Bypass -File scripts\build-win.ps1 -SkipAssets

  也可以从 npm 入口运行：
    npm run dist:win
#>

param(
  [switch]$SkipAssets
)

$ErrorActionPreference = 'Stop'

# 切到仓库根
Set-Location (Join-Path $PSScriptRoot '..')
$repoRoot = (Get-Location).Path
$buildDir = Join-Path $repoRoot 'build'
$srcLogo  = Join-Path $repoRoot 'src\renderer\icons\assets\brands\vibo\vibo-app-icon.png'

# ---- 环境变量默认值 ----
if (-not $env:ELECTRON_BUILDER_BINARIES_MIRROR) {
  $env:ELECTRON_BUILDER_BINARIES_MIRROR = 'https://npmmirror.com/mirrors/electron-builder-binaries/'
}
if (-not $env:CSC_IDENTITY_AUTO_DISCOVERY) {
  $env:CSC_IDENTITY_AUTO_DISCOVERY = 'false'
}

# ============================================================
# Step 1: 生成安装器品牌资源
# ============================================================
function Invoke-GenerateInstallerAssets {
  Add-Type -AssemblyName System.Drawing

  if (-not (Test-Path $buildDir)) {
    New-Item -ItemType Directory -Path $buildDir | Out-Null
  }

  # ---- 调色板（vibo-dark） ----
  $colorTop    = [System.Drawing.Color]::FromArgb(255, 26, 30, 36)
  $colorMid    = [System.Drawing.Color]::FromArgb(255, 20, 23, 27)
  $colorBottom = [System.Drawing.Color]::FromArgb(255, 16, 18, 20)
  $accentSoft  = [System.Drawing.Color]::FromArgb(60, 121, 167, 255)
  $accentClear = [System.Drawing.Color]::FromArgb(0, 121, 167, 255)
  $textPrimary = [System.Drawing.Color]::FromArgb(255, 243, 244, 246)
  $textMuted   = [System.Drawing.Color]::FromArgb(190, 243, 244, 246)
  $textFaint   = [System.Drawing.Color]::FromArgb(120, 243, 244, 246)

  function Init-Graphics([System.Drawing.Bitmap]$Bitmap) {
    $g = [System.Drawing.Graphics]::FromImage($Bitmap)
    $g.SmoothingMode      = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.InterpolationMode  = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.PixelOffsetMode    = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $g.TextRenderingHint  = [System.Drawing.Text.TextRenderingHint]::ClearTypeGridFit
    $g.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
    return $g
  }

  function Save-Bmp24([System.Drawing.Bitmap]$Bitmap, [string]$Path) {
    $rect = [System.Drawing.Rectangle]::new(0, 0, $Bitmap.Width, $Bitmap.Height)
    $clone = $Bitmap.Clone($rect, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $clone.Save($Path, [System.Drawing.Imaging.ImageFormat]::Bmp)
    $clone.Dispose()
  }

  function New-Sidebar([string]$Title, [string]$Subtitle, [string]$OutPath) {
    $w = 164; $h = 314
    $bmp = [System.Drawing.Bitmap]::new($w, $h)
    $g = Init-Graphics $bmp

    $halfH = [int]($h * 0.55)
    $b1 = [System.Drawing.Drawing2D.LinearGradientBrush]::new(
      [System.Drawing.Point]::new(0, 0),
      [System.Drawing.Point]::new(0, $halfH),
      $colorTop, $colorMid)
    $g.FillRectangle($b1, 0, 0, $w, $halfH)
    $b1.Dispose()

    $b2 = [System.Drawing.Drawing2D.LinearGradientBrush]::new(
      [System.Drawing.Point]::new(0, $halfH),
      [System.Drawing.Point]::new(0, $h),
      $colorMid, $colorBottom)
    $g.FillRectangle($b2, 0, $halfH, $w, $h - $halfH)
    $b2.Dispose()

    $glowPath = [System.Drawing.Drawing2D.GraphicsPath]::new()
    $glowPath.AddEllipse(-60, -80, 220, 220)
    $glowBrush = [System.Drawing.Drawing2D.PathGradientBrush]::new($glowPath)
    $glowBrush.CenterColor = $accentSoft
    $glowBrush.SurroundColors = @($accentClear)
    $g.FillPath($glowBrush, $glowPath)
    $glowBrush.Dispose(); $glowPath.Dispose()

    $linePen = [System.Drawing.Pen]::new(
      [System.Drawing.Color]::FromArgb(80, 121, 167, 255), [single]1.0)
    $g.DrawLine($linePen, 18, 130, 60, 130)
    $linePen.Dispose()

    if (Test-Path $srcLogo) {
      $logo = [System.Drawing.Image]::FromFile($srcLogo)
      $logoSize = 76
      $logoX = ($w - $logoSize) / 2
      $logoY = 42
      $r = 16
      $clipPath = [System.Drawing.Drawing2D.GraphicsPath]::new()
      $clipPath.AddArc($logoX, $logoY, $r*2, $r*2, 180, 90)
      $clipPath.AddArc($logoX + $logoSize - $r*2, $logoY, $r*2, $r*2, 270, 90)
      $clipPath.AddArc($logoX + $logoSize - $r*2, $logoY + $logoSize - $r*2, $r*2, $r*2, 0, 90)
      $clipPath.AddArc($logoX, $logoY + $logoSize - $r*2, $r*2, $r*2, 90, 90)
      $clipPath.CloseFigure()
      $g.SetClip($clipPath)
      $g.DrawImage($logo, $logoX, $logoY, $logoSize, $logoSize)
      $g.ResetClip()
      $clipPath.Dispose()
      $logo.Dispose()
    }

    $titleFont = [System.Drawing.Font]::new('Segoe UI Semibold', [single]18, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
    $titleBrush = [System.Drawing.SolidBrush]::new($textPrimary)
    $titleSize = $g.MeasureString($Title, $titleFont)
    $g.DrawString($Title, $titleFont, $titleBrush, ($w - $titleSize.Width)/2, 138)
    $titleFont.Dispose(); $titleBrush.Dispose()

    $tagFont = [System.Drawing.Font]::new('Segoe UI', [single]10, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
    $tagBrush = [System.Drawing.SolidBrush]::new($textMuted)
    $sf = [System.Drawing.StringFormat]::new()
    $sf.Alignment = [System.Drawing.StringAlignment]::Center
    $tagRect = [System.Drawing.RectangleF]::new([single]8, [single]168, [single]($w-16), [single]50)
    $g.DrawString($Subtitle, $tagFont, $tagBrush, $tagRect, $sf)
    $tagFont.Dispose(); $tagBrush.Dispose()

    $accentPen = [System.Drawing.Pen]::new(
      [System.Drawing.Color]::FromArgb(140, 121, 167, 255), [single]1.0)
    $g.DrawLine($accentPen, ($w/2 - 12), $h - 36, ($w/2 + 12), $h - 36)
    $accentPen.Dispose()

    $footerFont = [System.Drawing.Font]::new('Segoe UI', [single]8, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
    $footerBrush = [System.Drawing.SolidBrush]::new($textFaint)
    $footerText = 'vibo workbench'
    $footerSize = $g.MeasureString($footerText, $footerFont)
    $g.DrawString($footerText, $footerFont, $footerBrush, ($w - $footerSize.Width)/2, $h - 24)
    $footerFont.Dispose(); $footerBrush.Dispose()

    $g.Dispose()
    Save-Bmp24 $bmp $OutPath
    $bmp.Dispose()
    Write-Host "  + $OutPath"
  }

  function New-Header([string]$OutPath) {
    $w = 150; $h = 57
    $bmp = [System.Drawing.Bitmap]::new($w, $h)
    $g = Init-Graphics $bmp

    $brush = [System.Drawing.Drawing2D.LinearGradientBrush]::new(
      [System.Drawing.Point]::new(0, 0),
      [System.Drawing.Point]::new($w, 0),
      $colorMid, $colorTop)
    $g.FillRectangle($brush, 0, 0, $w, $h)
    $brush.Dispose()

    if (Test-Path $srcLogo) {
      $logo = [System.Drawing.Image]::FromFile($srcLogo)
      $logoSize = 38
      $g.DrawImage($logo, 10, ($h - $logoSize)/2, $logoSize, $logoSize)
      $logo.Dispose()
    }

    $wmFont = [System.Drawing.Font]::new('Segoe UI Semibold', [single]16, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
    $wmBrush = [System.Drawing.SolidBrush]::new($textPrimary)
    $g.DrawString('Vibo', $wmFont, $wmBrush, [single]56, [single]12)
    $wmFont.Dispose(); $wmBrush.Dispose()

    $tFont = [System.Drawing.Font]::new('Segoe UI', [single]7, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
    $tBrush = [System.Drawing.SolidBrush]::new($textFaint)
    $g.DrawString('Less IDE, More Vibe.', $tFont, $tBrush, [single]57, [single]34)
    $tFont.Dispose(); $tBrush.Dispose()

    $g.Dispose()
    Save-Bmp24 $bmp $OutPath
    $bmp.Dispose()
    Write-Host "  + $OutPath"
  }

  function New-MultiSizeIco([string]$OutPath) {
    $sizes = @(16, 24, 32, 48, 64, 128, 256)
    $sourceImg = [System.Drawing.Image]::FromFile($srcLogo)

    $pngBuffers = @()
    foreach ($s in $sizes) {
      $resized = [System.Drawing.Bitmap]::new($s, $s)
      $g = Init-Graphics $resized
      $g.Clear([System.Drawing.Color]::Transparent)
      $g.DrawImage($sourceImg, 0, 0, $s, $s)
      $g.Dispose()

      $ms = [System.IO.MemoryStream]::new()
      $resized.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
      $pngBuffers += ,@{ size = $s; bytes = $ms.ToArray() }
      $ms.Dispose(); $resized.Dispose()
    }
    $sourceImg.Dispose()

    $out = [System.IO.MemoryStream]::new()
    $bw = [System.IO.BinaryWriter]::new($out)
    $bw.Write([uint16]0)
    $bw.Write([uint16]1)
    $bw.Write([uint16]$pngBuffers.Count)

    $headerSize = 6 + 16 * $pngBuffers.Count
    $offset = $headerSize
    foreach ($p in $pngBuffers) {
      $sz = $p.size
      $w8 = if ($sz -ge 256) { 0 } else { $sz }
      $bw.Write([byte]$w8)
      $bw.Write([byte]$w8)
      $bw.Write([byte]0)
      $bw.Write([byte]0)
      $bw.Write([uint16]1)
      $bw.Write([uint16]32)
      $bw.Write([uint32]$p.bytes.Length)
      $bw.Write([uint32]$offset)
      $offset += $p.bytes.Length
    }
    foreach ($p in $pngBuffers) { $bw.Write($p.bytes) }
    [System.IO.File]::WriteAllBytes($OutPath, $out.ToArray())
    $bw.Dispose(); $out.Dispose()
    Write-Host "  + $OutPath ($([math]::Round((Get-Item $OutPath).Length/1KB,1)) KB)"
  }

  Write-Host '[build-win] Generating installer assets...'
  New-Sidebar 'Vibo' 'Less IDE, More Vibe.'  (Join-Path $buildDir 'installerSidebar.bmp')
  New-Sidebar 'Vibo' 'See you next session.' (Join-Path $buildDir 'uninstallerSidebar.bmp')
  New-Header  (Join-Path $buildDir 'installerHeader.bmp')
  New-MultiSizeIco (Join-Path $buildDir 'icon.ico')
  Copy-Item (Join-Path $buildDir 'icon.ico') (Join-Path $buildDir 'uninstallerIcon.ico') -Force
  Write-Host "  + $(Join-Path $buildDir 'uninstallerIcon.ico')"
}

# ============================================================
# Step 2/3: 编译 + 打包
# ============================================================
if ($SkipAssets) {
  Write-Host '[build-win] 0/3  Skip assets (use existing build/*.ico, build/*.bmp)'
} else {
  Write-Host '[build-win] 0/3  Generate installer assets'
  Invoke-GenerateInstallerAssets
}

Write-Host '[build-win] 1/3  electron-vite build'
& npx electron-vite build
if ($LASTEXITCODE -ne 0) { throw 'electron-vite build failed' }

Write-Host '[build-win] 2/3  electron-builder --win --x64'
& npx electron-builder --win --x64 --config electron-builder.yml
if ($LASTEXITCODE -ne 0) { throw 'electron-builder failed' }

Write-Host '[build-win] 3/3  OK 产物位于 release/<version>/'
Get-ChildItem (Join-Path $repoRoot 'release') -Recurse -Filter '*.exe' -ErrorAction SilentlyContinue |
  Where-Object { $_.FullName -notmatch 'win-unpacked' } |
  ForEach-Object {
    Write-Host ('  - {0}  ({1:N1} MB)' -f $_.FullName, ($_.Length / 1MB))
  }
