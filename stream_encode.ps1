# 把 PNG 帧序列编成 MP4
#
# 默认：ffmpeg 直读帧序列，libx264 CRF 编码（需要带 libx264 与 png 解码器的 ffmpeg）；
# -Pipe：LockBits 取 BGRA 像素走 stdin rawvideo 管道，供「没有 PNG 解码器、
#        只能用系统里现成 ffmpeg」的环境使用（这条路也能编，只是要自己喂像素）。
param(
    [string]$FrameDir = "",
    [string]$Out = "",
    [int]$FPS = 30,
    [string]$FFmpeg = "",
    [string]$Audio = "",
    [int]$Crf = 16,
    [string]$Preset = "slower",
    [string]$Tune = "animation",
    [switch]$Pipe
)
$ErrorActionPreference = "Stop"

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
# 帧缓存默认在 D 盘：优先 -FrameDir，其次 $env:STEEL_FRAMES，再次 D:\steel-frames\film，最后脚本同目录 frames
if (-not $FrameDir) {
    $fb = if ($env:STEEL_FRAMES) { $env:STEEL_FRAMES }
          elseif (Test-Path -LiteralPath 'D:\') { 'D:\steel-frames' }
          else { $here }
    $FrameDir = Join-Path $fb 'film'
    if (-not (Test-Path -LiteralPath $FrameDir)) {
        $alt = Join-Path $fb 'cast'
        if (Test-Path -LiteralPath $alt) { $FrameDir = $alt }
    }
}
# 成片默认写 D 盘：优先 -Out，其次 $env:STEEL_OUT，再次 D:\steel-videos，最后脚本同目录
if (-not $Out) {
    $ob = if ($env:STEEL_OUT) { $env:STEEL_OUT }
          elseif (Test-Path -LiteralPath 'D:\') { 'D:\steel-videos' }
          else { $here }
    $Out = Join-Path $ob 'out.mp4'
}
$outDir = Split-Path -Parent $Out
if ($outDir -and -not (Test-Path -LiteralPath $outDir)) { New-Item -ItemType Directory -Path $outDir -Force | Out-Null }
$ff = if ($FFmpeg) { $FFmpeg } elseif ($env:FFMPEG) { $env:FFMPEG } else { "ffmpeg" }

if (-not (Test-Path -LiteralPath $FrameDir)) { throw "帧目录不存在：$FrameDir" }
$pattern = Join-Path $FrameDir "f_%04d.png"
$n = (Get-ChildItem -LiteralPath $FrameDir -Filter "f_*.png").Count
Write-Host ("帧目录 {0}  共 {1} 帧  {2:0.0}s @ {3}fps" -f $FrameDir, $n, ($n / $FPS), $FPS)

# 要配音时先编到临时文件，再合音轨，避免 -shortest 把视频截短
$vid = if ($Audio) { Join-Path ([IO.Path]::GetTempPath()) ("viz_" + [guid]::NewGuid().ToString("N") + ".mp4") } else { $Out }

$sw = [System.Diagnostics.Stopwatch]::StartNew()

if (-not $Pipe) {
    Write-Host "编码：libx264 / preset $Preset / CRF $Crf / tune $Tune"
    & $ff -hide_banner -loglevel error -y -framerate $FPS -i $pattern `
        -c:v libx264 -preset $Preset -crf $Crf -tune $Tune -pix_fmt yuv420p `
        -profile:v high -level 4.1 -movflags +faststart $vid
    if ($LASTEXITCODE -ne 0) { throw "x264 编码失败，ffmpeg 退出码 $LASTEXITCODE" }
}
else {
    Write-Host "编码：rawvideo 管道 → libx264（兼容模式）"
    Add-Type -AssemblyName System.Drawing
    $W = 1920; $H = 1080
    $psi = [System.Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $ff
    $psi.Arguments = "-hide_banner -loglevel error -y -f rawvideo -pix_fmt bgra -s ${W}x${H} -r $FPS -i - " +
        "-c:v libx264 -preset $Preset -crf $Crf -pix_fmt yuv420p -movflags +faststart `"$vid`""
    $psi.RedirectStandardInput = $true
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $proc = [System.Diagnostics.Process]::Start($psi)
    $stdin = $proc.StandardInput.BaseStream
    $rect = [System.Drawing.Rectangle]::new(0, 0, $W, $H)
    $i = 0
    foreach ($f in (Get-ChildItem -LiteralPath $FrameDir -Filter "f_*.png" | Sort-Object Name)) {
        $src = [System.Drawing.Bitmap]::new($f.FullName)
        $bmp = $src
        if ($src.PixelFormat -ne [System.Drawing.Imaging.PixelFormat]::Format32bppArgb) {
            $bmp = [System.Drawing.Bitmap]::new($W, $H, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
            $g2 = [System.Drawing.Graphics]::FromImage($bmp)
            $g2.DrawImageUnscaled($src, 0, 0); $g2.Dispose()
        }
        $d = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $len = $d.Stride * $H
        $buf = [byte[]]::new($len)
        [System.Runtime.InteropServices.Marshal]::Copy($d.Scan0, $buf, 0, $len)
        $bmp.UnlockBits($d)
        $stdin.Write($buf, 0, $len)
        if (-not [object]::ReferenceEquals($bmp, $src)) { $bmp.Dispose() }
        $src.Dispose()
        $i++
        if ($i % 120 -eq 0) { Write-Host ("  {0}/{1}  {2:N1}s" -f $i, $n, $sw.Elapsed.TotalSeconds) }
    }
    $stdin.Flush(); $stdin.Close()
    $proc.WaitForExit()
    if ($proc.ExitCode -ne 0) { throw "管道编码失败，ffmpeg 退出码 $($proc.ExitCode)" }
}

if ($Audio) {
    if (-not (Test-Path -LiteralPath $Audio)) { throw "音轨不存在：$Audio" }
    Write-Host "合音轨：$Audio"
    & $ff -hide_banner -loglevel error -y -i $vid -i $Audio -c:v copy -c:a aac -b:a 192k -shortest $Out
    if ($LASTEXITCODE -ne 0) { throw "合音轨失败，ffmpeg 退出码 $LASTEXITCODE" }
    Remove-Item -LiteralPath $vid -Force
}

$sz = (Get-Item -LiteralPath $Out).Length / 1MB
Write-Host ("完成 {0}  {1:N1} MB  {2:N0}s" -f $Out, $sz, $sw.Elapsed.TotalSeconds)
