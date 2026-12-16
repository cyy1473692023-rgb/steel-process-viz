# 把 PNG 帧序列通过管道以 rawvideo 喂给 ffmpeg 编码
# 这样绕开 ffmpeg 不带 png 解码器的问题：PNG 由 GDI+ 解，像素直接过管道
param(
    [string]$FrameDir = "",
    [string]$Out = "",
    [int]$FPS = 30,
    [string]$FFmpeg = ""
)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Drawing

$W = 1920; $H = 1080
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $FrameDir) { $FrameDir = Join-Path $here "frames" }
if (-not $Out) { $Out = Join-Path $here "out.mp4" }
$ff = if ($FFmpeg) { $FFmpeg } elseif ($env:FFMPEG) { $env:FFMPEG } else { "ffmpeg" }

$psi = [System.Diagnostics.ProcessStartInfo]::new()
$psi.FileName = $ff
$psi.Arguments = "-hide_banner -loglevel error -y -f rawvideo -pix_fmt bgra -s ${W}x${H} -r $FPS -i - -c:v h264_mf -b:v 10M -pix_fmt yuv420p -movflags +faststart `"$Out`""
$psi.RedirectStandardInput = $true
$psi.UseShellExecute = $false
$psi.CreateNoWindow = $true
$proc = [System.Diagnostics.Process]::Start($psi)
$stdin = $proc.StandardInput.BaseStream

$files = Get-ChildItem $FrameDir -Filter "f_*.png" | Sort-Object Name
Write-Host ("共 {0} 帧" -f $files.Count)
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$i = 0
$rect = [System.Drawing.Rectangle]::new(0, 0, $W, $H)
foreach ($f in $files) {
    $src = [System.Drawing.Bitmap]::new($f.FullName)
    $bmp = if ($src.PixelFormat -eq [System.Drawing.Imaging.PixelFormat]::Format32bppArgb) { $src } else {
        $t = [System.Drawing.Bitmap]::new($W, $H, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $gg = [System.Drawing.Graphics]::FromImage($t)
        $gg.DrawImageUnscaled($src, 0, 0); $gg.Dispose(); $t
    }
    $data = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $len = $data.Stride * $H
    $buf = [byte[]]::new($len)
    [System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $buf, 0, $len)
    $bmp.UnlockBits($data)
    $stdin.Write($buf, 0, $len)
    if (-not [object]::ReferenceEquals($bmp, $src)) { $bmp.Dispose() }
    $src.Dispose()
    $i++
    if ($i % 120 -eq 0) { Write-Host ("{0}/{1}  {2:N1}s" -f $i, $files.Count, $sw.Elapsed.TotalSeconds) }
}
$stdin.Flush()
$stdin.Close()
$proc.WaitForExit()
Write-Host ("完成: {0}  退出码 {1}  耗时 {2:N1}s" -f $Out, $proc.ExitCode, $sw.Elapsed.TotalSeconds)
if (Test-Path $Out) { Write-Host ("大小 {0:N1} MB" -f ((Get-Item $Out).Length / 1MB)) }
