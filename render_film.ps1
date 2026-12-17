# 高炉炼铁工艺流程 · 配图版 —— GDI+ 逐帧渲染（含实景配图，绕开应用控制策略）
param(
    [int]$Start = 0,
    [int]$End = 855,
    [string]$FrameDir = "",
    [string]$Out = "",
    [switch]$Stills,
    [switch]$Encode
)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Drawing

$W = 1920; $H = 1080; $FPS = 30; $DUR = 28.5
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
# 帧缓存默认落在 D 盘（C 盘留给系统）：优先 -FrameDir，其次 $env:STEEL_FRAMES，再次 D:\steel-frames
if (-not $FrameDir) {
    $fb = if ($env:STEEL_FRAMES) { $env:STEEL_FRAMES }
          elseif (Test-Path -LiteralPath 'D:\') { 'D:\steel-frames' }
          else { $here }
    $FrameDir = Join-Path $fb 'film'
}
# 成片默认也写 D 盘：优先 -Out，其次 $env:STEEL_OUT，再次 D:\steel-videos，最后脚本同目录
if (-not $Out) {
    $ob = if ($env:STEEL_OUT) { $env:STEEL_OUT }
          elseif (Test-Path -LiteralPath 'D:\') { 'D:\steel-videos' }
          else { $here }
    $Out = Join-Path $ob 'blast-furnace.mp4'
}

function Col($r, $g, $b, $a = 255) { [System.Drawing.Color]::FromArgb($a, $r, $g, $b) }
$INK    = Col 232 238 246
$MUTED  = Col 138 152 172
$STEEL  = Col 92 168 255
$ORANGE = Col 255 116 32
$HOT    = Col 255 196 92
$SLAG   = Col 200 180 122

$script:fonts = @{}
function Get-Font([int]$px, [bool]$bold = $false) {
    $k = "$px|$bold"
    if (-not $script:fonts.ContainsKey($k)) {
        $st = if ($bold) { [System.Drawing.FontStyle]::Bold } else { [System.Drawing.FontStyle]::Regular }
        $script:fonts[$k] = [System.Drawing.Font]::new("Microsoft YaHei", [float]$px, $st, [System.Drawing.GraphicsUnit]::Pixel)
    }
    return $script:fonts[$k]
}
$script:fmt = [System.Drawing.StringFormat]::GenericTypographic.Clone()
$script:fmt.FormatFlags = [System.Drawing.StringFormatFlags]::MeasureTrailingSpaces -bor [System.Drawing.StringFormatFlags]::NoClip

function Txt($g, [string]$s, [int]$px, $color, [double]$x, [double]$y, [string]$anchor = "la", [bool]$bold = $false) {
    $f = Get-Font $px $bold
    $sz = $g.MeasureString($s, $f, 10000, $script:fmt)
    $ax = 0.0; $ay = 0.0
    switch ($anchor.Substring(0, 1)) { "l" { $ax = 0 } "m" { $ax = $sz.Width / 2 } "r" { $ax = $sz.Width } }
    switch ($anchor.Substring(1, 1)) { "t" { $ay = 0 } "m" { $ay = $sz.Height / 2 } "b" { $ay = $sz.Height } }
    $br = [System.Drawing.SolidBrush]::new($color)
    $g.DrawString($s, $f, $br, [float]($x - $ax), [float]($y - $ay - 2), $script:fmt)
    $br.Dispose()
}

function RoundRect($g, [double]$x, [double]$y, [double]$w, [double]$h, [double]$r, $fill, $stroke, [double]$sw = 1) {
    $p = [System.Drawing.Drawing2D.GraphicsPath]::new()
    $p.AddArc([float]$x, [float]$y, [float]($r * 2), [float]($r * 2), 180, 90)
    $p.AddArc([float]($x + $w - $r * 2), [float]$y, [float]($r * 2), [float]($r * 2), 270, 90)
    $p.AddArc([float]($x + $w - $r * 2), [float]($y + $h - $r * 2), [float]($r * 2), [float]($r * 2), 0, 90)
    $p.AddArc([float]$x, [float]($y + $h - $r * 2), [float]($r * 2), [float]($r * 2), 90, 90)
    $p.CloseFigure()
    if ($fill) { $b = [System.Drawing.SolidBrush]::new($fill); $g.FillPath($b, $p); $b.Dispose() }
    if ($stroke) { $pn = [System.Drawing.Pen]::new($stroke, [float]$sw); $g.DrawPath($pn, $p); $pn.Dispose() }
    $p.Dispose()
}

function Wrap($g, [string]$s, [int]$px, [double]$maxw, [bool]$bold = $false) {
    $f = Get-Font $px $bold
    $lines = @(); $cur = ""
    foreach ($ch in $s.ToCharArray()) {
        $test = $cur + $ch
        if ($g.MeasureString($test, $f, 10000, $script:fmt).Width -gt $maxw -and $cur.Length -gt 0) {
            $lines += $cur; $cur = [string]$ch
        } else { $cur = $test }
    }
    if ($cur.Length -gt 0) { $lines += $cur }
    return $lines
}

# ---------- 底图 ----------
function Build-BG() {
    $bmp = [System.Drawing.Bitmap]::new($W, $H)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $rect = [System.Drawing.Rectangle]::new(0, 0, $W, $H)
    $lg = [System.Drawing.Drawing2D.LinearGradientBrush]::new($rect, (Col 9 12 18), (Col 16 21 30), 90)
    $g.FillRectangle($lg, $rect)
    $lg.Dispose()
    $g.Dispose()
    return $bmp
}
$script:bg = Build-BG

# ---------- 实景配图 ----------
$script:photos = @{}
foreach ($n in @('raw_ore', 'hot_stove', 'furnace', 'tap_iron', 'gas_pipe')) {
    $p = Join-Path $here "assets\$n.jpg"
    if (-not (Test-Path -LiteralPath $p)) { throw "缺少配图 $p" }
    $dst = [System.Drawing.Bitmap]::new($W, $H)
    $gg = [System.Drawing.Graphics]::FromImage($dst)
    $gg.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $gg.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $src = [System.Drawing.Image]::FromFile($p)
    $gg.DrawImage($src, [System.Drawing.Rectangle]::new(0, 0, $W, $H), 0, 0, $src.Width, $src.Height, [System.Drawing.GraphicsUnit]::Pixel)
    $src.Dispose(); $gg.Dispose()
    $script:photos[$n] = $dst
}

# 每张配图的亮度权重：亮的天光素材压得更狠，暗的工业夜景留更多
$script:PW  = @{ raw_ore = 0.56; hot_stove = 0.52; furnace = 0.58; tap_iron = 0.46; gas_pipe = 0.34 }
$script:PDX = @{ raw_ore = 0; hot_stove = 0; furnace = 0; tap_iron = -300; gas_pipe = 140 }

# 每张配图的时间窗（与阶段对齐，边界交叠做交叉淡入）
$script:PHOTO = @(
    @{ n = 'furnace';   s = -1.0; e = 1.0 },
    @{ n = 'raw_ore';   s = 0.5;  e = 6.1 },
    @{ n = 'hot_stove'; s = 5.7;  e = 11.3 },
    @{ n = 'furnace';   s = 10.9; e = 16.7 },
    @{ n = 'tap_iron';  s = 16.3; e = 22.1 },
    @{ n = 'gas_pipe';  s = 21.7; e = 26.3 }
)

# ---------- 几何 ----------
$FURN = [System.Drawing.PointF[]]@(
    [System.Drawing.PointF]::new(640, 200), [System.Drawing.PointF]::new(880, 200),
    [System.Drawing.PointF]::new(906, 372), [System.Drawing.PointF]::new(918, 548),
    [System.Drawing.PointF]::new(888, 690), [System.Drawing.PointF]::new(878, 900),
    [System.Drawing.PointF]::new(642, 900), [System.Drawing.PointF]::new(632, 690),
    [System.Drawing.PointF]::new(602, 548), [System.Drawing.PointF]::new(614, 372)
)
$script:fpath = [System.Drawing.Drawing2D.GraphicsPath]::new()
$script:fpath.AddPolygon($FURN)
$script:fpath.CloseFigure()

$TAPX = 876; $TAPY = 862; $SLAGX = 874; $SLAGY = 790; $TUYX = 642; $TUYY = 742
$PANEL_X = 1210

$PH = @(
    @{ s = 0.6;  e = 5.8;  n = "1"; name = "上料";       eq = "配料：矿石 · 焦炭 · 熔剂" },
    @{ s = 5.8;  e = 11.0; n = "2"; name = "鼓风与燃烧"; eq = "CO₂ + C → 2CO" },
    @{ s = 11.0; e = 16.4; n = "3"; name = "还原与熔化"; eq = "Fe₂O₃ + 3CO → 2Fe + 3CO₂" },
    @{ s = 16.4; e = 21.8; n = "4"; name = "出铁与出渣"; eq = "CaO + SiO₂ → CaSiO₃" },
    @{ s = 21.8; e = 25.8; n = "5"; name = "煤气回收";   eq = "CO + CO₂ + N₂ → 热风炉 / 发电" }
)
$CAP = @{
    "1" = "烧结矿与球团矿提供铁，焦炭作还原剂和料柱骨架，石灰石用于造渣。"
    "2" = "热风经风口鼓入炉缸，焦炭在风口前剧烈燃烧，产生高温与还原性气体。"
    "3" = "CO 自下而上穿过料柱，逐级夺走铁矿中的氧；铁水与炉渣熔融下滴。"
    "4" = "铁水从铁口放出，密度更小的炉渣从渣口排出，实现渣铁分离。"
    "5" = "炉顶煤气经除尘后回收，用作热风炉燃料、发电与化工原料。"
}

$rnd = [System.Random]::new(7)
$BURDEN = @()
$palette = @((Col 150 78 60), (Col 116 62 50), (Col 72 76 86), (Col 100 104 116), (Col 170 170 160))
for ($i = 0; $i -lt 140; $i++) {
    $BURDEN += @{
        x = 600 + $rnd.NextDouble() * 320; y = 200 + $rnd.NextDouble() * 700
        sp = 20 + $rnd.NextDouble() * 32; r = 3.0 + $rnd.NextDouble() * 4.0
        c = $palette[$rnd.Next(0, 5)]
    }
}
$GAS = @()
for ($i = 0; $i -lt 90; $i++) {
    $GAS += @{ x = 650 + $rnd.NextDouble() * 225; y = 220 + $rnd.NextDouble() * 660; sp = 35 + $rnd.NextDouble() * 50 }
}

function Clamp01([double]$v) { if ($v -lt 0) { 0.0 } elseif ($v -gt 1) { 1.0 } else { $v } }
function Ease([double]$t) { $t = Clamp01 $t; 1 - [Math]::Pow(1 - $t, 3) }

# 画一张配图（带缓慢推拉与透明度）
$destRect = [System.Drawing.Rectangle]::new(0, 0, $W, $H)
function Draw-Photo($g, [double]$t, [string]$name, [double]$alpha, [double]$dir) {
    if ($alpha -le 0.004) { return }
    $phaseLen = 5.6
    $k = Clamp01 (($t % $phaseLen) / $phaseLen)
    $z = 1.045 + 0.045 * $dir * $k          # 交替推近 / 拉远
    $sw = $W / $z; $sh = $H / $z
    $px = $script:PDX[$name] / $z + 8.0 * [Math]::Sin($t * 0.22 + $dir)
    $sx = ($W - $sw) / 2 + $px
    $sy = ($H - $sh) / 2 - 6.0 * $k
    $ia = [System.Drawing.Imaging.ImageAttributes]::new()
    $cm = [System.Drawing.Imaging.ColorMatrix]::new()
    $cm.Matrix33 = [float]$alpha
    $ia.SetColorMatrix($cm)
    $g.DrawImage($script:photos[$name], $destRect, [float]$sx, [float]$sy, [float]$sw, [float]$sh,
        [System.Drawing.GraphicsUnit]::Pixel, $ia)
    $ia.Dispose()
}

# ---------- 单帧 ----------
function Render([double]$t) {
    $bmp = [System.Drawing.Bitmap]::new($W, $H)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
    $g.DrawImageUnscaled($script:bg, 0, 0)

    # ---- 实景配图层 ----
    $tot = 0.0
    foreach ($p in $script:PHOTO) {
        $a = (Clamp01 (($t - $p.s) / 0.85)) * (Clamp01 (($p.e - $t) / 0.85))
        if ($a -le 0.004) { continue }
        $tot += $a
    }
    if ($tot -gt 0) {
        $i = 0
        foreach ($p in $script:PHOTO) {
            $a = (Clamp01 (($t - $p.s) / 0.85)) * (Clamp01 (($p.e - $t) / 0.85))
            if ($a -le 0.004) { $i++; continue }
            $dir = if ($i % 2 -eq 0) { 1.0 } else { -1.0 }
            Draw-Photo $g $t $p.n ([double]($a / $tot * $script:PW[$p.n])) $dir
            $i++
        }
    }

    # ---- 压暗：整体 + 左右两侧，保证文字与图表可读 ----
    $ob = [System.Drawing.SolidBrush]::new((Col 6 8 12 104))
    $g.FillRectangle($ob, 0, 0, $W, $H); $ob.Dispose()

    $lgL = [System.Drawing.Drawing2D.LinearGradientBrush]::new(
        [System.Drawing.Rectangle]::new(0, 0, 1180, $H), (Col 7 9 14 205), (Col 7 9 14 0), 0)
    $g.FillRectangle($lgL, 0, 0, 1180, $H); $lgL.Dispose()

    $lgR = [System.Drawing.Drawing2D.LinearGradientBrush]::new(
        [System.Drawing.Rectangle]::new(1060, 0, 860, $H), (Col 7 9 14 0), (Col 7 9 14 200), 0)
    $g.FillRectangle($lgR, 1060, 0, 860, $H); $lgR.Dispose()

    $lgT = [System.Drawing.Drawing2D.LinearGradientBrush]::new(
        [System.Drawing.Rectangle]::new(0, 0, $W, 420), (Col 6 8 12 190), (Col 6 8 12 0), 90)
    $g.FillRectangle($lgT, 0, 0, $W, 420); $lgT.Dispose()

    $lgB = [System.Drawing.Drawing2D.LinearGradientBrush]::new(
        [System.Drawing.Rectangle]::new(0, 760, $W, 320), (Col 6 8 12 0), (Col 6 8 12 225), 90)
    $g.FillRectangle($lgB, 0, 760, $W, 320); $lgB.Dispose()

    Txt $g "高炉炼铁工艺流程" 58 $INK 110 62 "la" $true
    Txt $g "Blast Furnace Ironmaking　·　还原 · 熔化 · 分离" 22 $MUTED 110 138

    # 温度条
    for ($y = 240; $y -lt 880; $y++) {
        $k = ($y - 240) / 640
        $c = Col ([int](110 + 145 * $k)) ([int](170 - 90 * $k)) ([int](255 - 215 * $k)) 165
        $pn = [System.Drawing.Pen]::new($c, 1)
        $g.DrawLine($pn, 150, $y, 174, $y); $pn.Dispose()
    }
    foreach ($item in @(@(300, "≈300℃"), @(560, "≈900℃"), @(800, "≈1500℃"))) {
        Txt $g $item[1] 19 $MUTED 202 $item[0] "lm"
    }
    Txt $g "温度" 19 $MUTED 148 204

    # 炉体
    $rect = [System.Drawing.RectangleF]::new(600, 200, 320, 700)
    $lg = [System.Drawing.Drawing2D.LinearGradientBrush]::new($rect, (Col 17 22 32 246), (Col 68 24 14 246), 90)
    $g.FillPath($lg, $script:fpath); $lg.Dispose()

    $state = $g.Save()
    $g.SetClip($script:fpath)
    $stripe = [System.Drawing.Pen]::new((Col 128 118 100 26), 1)
    for ($i = 0; $i -lt 24; $i++) { $yy = 214 + $i * 27; $g.DrawLine($stripe, 600, $yy, 920, $yy) }
    $stripe.Dispose()
    $pulse = 0.5 + 0.5 * [Math]::Sin($t * 3.0)
    for ($i = 0; $i -lt 6; $i++) {
        if ($i % 2 -eq 0) {
            $bb = [System.Drawing.SolidBrush]::new((Col 190 160 120 9))
            $g.FillRectangle($bb, 600, 224 + $i * 112, 320, 112); $bb.Dispose()
        }
    }
    foreach ($cfg in @(@(760, 800, 300, 250, [int](58 + 18 * $pulse)), @(760, 820, 200, 160, [int](48 + 14 * $pulse)))) {
        $ep = [System.Drawing.Drawing2D.GraphicsPath]::new()
        $ep.AddEllipse([float]($cfg[0] - $cfg[2] / 2), [float]($cfg[1] - $cfg[3] / 2), [float]$cfg[2], [float]$cfg[3])
        $pgb = [System.Drawing.Drawing2D.PathGradientBrush]::new($ep)
        $pgb.CenterPoint = [System.Drawing.PointF]::new([float]$cfg[0], [float]$cfg[1])
        $pgb.CenterColor = [System.Drawing.Color]::FromArgb([int]$cfg[4], 255, 150, 60)
        $pgb.SurroundColors = [System.Drawing.Color[]]@([System.Drawing.Color]::FromArgb(0, 255, 120, 40))
        $g.FillPath($pgb, $ep)
        $pgb.Dispose(); $ep.Dispose()
    }
    $g.Restore($state)

    $pen = [System.Drawing.Pen]::new((Col 120 176 240 130), 3)
    $g.DrawPath($pen, $script:fpath); $pen.Dispose()

    $idx = $null
    $al = @{}
    foreach ($p in $PH) {
        $a = (Clamp01 (($t - $p.s) / 0.45)) * (Clamp01 (($p.e - $t) / 0.3))
        $al[$p.n] = [double]$a
        if ($t -ge $p.s -and $t -lt $p.e) { $idx = $p.n }
    }

    if ($al["1"] -gt 0.01) {
        $a = Ease $al["1"]
        $st = $g.Save(); $g.SetClip($script:fpath)
        foreach ($p in $BURDEN) {
            $yy = 200 + ((($p.y - 200) + $p.sp * $t * 2.0) % 700)
            $b = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb([int](200 * $a), $p.c))
            $g.FillEllipse($b, [float]($p.x - $p.r), [float]($yy - $p.r), [float]($p.r * 2), [float]($p.r * 2)); $b.Dispose()
        }
        $g.Restore($st)
        $hp = [System.Drawing.PointF[]]@(
            [System.Drawing.PointF]::new(700, 96), [System.Drawing.PointF]::new(820, 96),
            [System.Drawing.PointF]::new(800, 152), [System.Drawing.PointF]::new(720, 152))
        $hpen = [System.Drawing.Pen]::new((Col 126 140 160 ([int](230 * $a))), 2)
        $g.DrawPolygon($hpen, $hp); $hpen.Dispose()
        $g.DrawLine([System.Drawing.Pen]::new((Col 126 140 160 ([int](190 * $a))), 2), 728, 152, 728, 178)
        $g.DrawLine([System.Drawing.Pen]::new((Col 126 140 160 ([int](190 * $a))), 2), 792, 152, 792, 178)
        for ($i = 0; $i -lt 3; $i++) {
            $pr = ($t * 0.9 + $i * 0.33) % 1.0
            $yy = 160 + ($pr * 36)
            $b = [System.Drawing.SolidBrush]::new((Col 200 150 110 ([int](180 * $a * (1 - $pr)))))
            $g.FillEllipse($b, 756, [float]$yy, 8, 8); $b.Dispose()
        }
        $lx = 110
        foreach ($item in @(@("铁矿石", (Col 150 78 60)), @("焦炭", (Col 86 92 104)), @("石灰石", (Col 170 170 160)))) {
            $b = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb([int](235 * $a), $item[1]))
            $g.FillEllipse($b, $lx, 926, 14, 14); $b.Dispose()
            Txt $g $item[0] 21 ([System.Drawing.Color]::FromArgb([int](210 * $a), $INK)) ($lx + 24) 933 "lm"
            $lx += 168
        }
    }

    if ($al["2"] -gt 0.01) {
        $a = Ease $al["2"]
        for ($i = 0; $i -lt 4; $i++) {
            $pr = ($t * 1.4 + $i * 0.25) % 1.0
            $x0 = 300 + (616 - 300) * $pr
            $ln = 56 * [Math]::Sin($pr * [Math]::PI)
            $aa = [int](200 * $a * [Math]::Sin($pr * [Math]::PI))
            if ($aa -gt 0) {
                $pn = [System.Drawing.Pen]::new((Col 92 168 255 $aa), 4)
                $g.DrawLine($pn, [float]$x0, $TUYY, [float]($x0 + $ln), $TUYY); $pn.Dispose()
            }
        }
        Txt $g "热风 1200℃" 21 ([System.Drawing.Color]::FromArgb([int](225 * $a), $STEEL)) 298 698 "la" $true
        Txt $g "风口" 19 ([System.Drawing.Color]::FromArgb([int](190 * $a), $MUTED)) 298 768
        $fl = 0.6 + 0.4 * [Math]::Sin($t * 20)
        $r = 24 + 7 * $fl
        $b = [System.Drawing.SolidBrush]::new((Col 255 170 60 ([int](185 * $a))))
        $g.FillEllipse($b, [float]($TUYX - $r), [float]($TUYY - $r), [float]($r * 2), [float]($r * 2)); $b.Dispose()
        $b2 = [System.Drawing.SolidBrush]::new((Col 255 245 200 ([int](215 * $a))))
        $g.FillEllipse($b2, [float]($TUYX - $r * .5), [float]($TUYY - $r * .5), [float]$r, [float]$r); $b2.Dispose()
    }

    if ($al["3"] -gt 0.01 -or $al["5"] -gt 0.01) {
        $a = [Math]::Max((Ease $al["3"]), (Ease $al["5"]) * 0.6)
        $st = $g.Save(); $g.SetClip($script:fpath)
        foreach ($p in $GAS) {
            $yy = 890 - ((($t * $p.sp + $p.y) % 670))
            $b = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb([int](150 * $a), $HOT))
            $g.FillEllipse($b, [float]($p.x - 3), [float]($yy - 3), 6, 6); $b.Dispose()
        }
        $g.Restore($st)
    }

    if ($al["4"] -gt 0.01) {
        $a = Ease $al["4"]
        $pts = @()
        for ($i = 0; $i -lt 24; $i++) {
            $k = $i / 23.0
            $x = [Math]::Pow(1 - $k, 2) * $TAPX + 2 * (1 - $k) * $k * 928 + $k * $k * 1000
            $y = [Math]::Pow(1 - $k, 2) * $TAPY + 2 * (1 - $k) * $k * 918 + $k * $k * 944
            $pts += [System.Drawing.PointF]::new([float]$x, [float]$y)
        }
        $pn = [System.Drawing.Pen]::new((Col 255 150 40 ([int](235 * $a))), 14)
        $pn.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
        $g.DrawLines($pn, [System.Drawing.PointF[]]$pts); $pn.Dispose()
        $pn2 = [System.Drawing.Pen]::new((Col 255 240 190 ([int](225 * $a))), 5)
        $g.DrawLines($pn2, [System.Drawing.PointF[]]$pts); $pn2.Dispose()
        $sp = [System.Drawing.Pen]::new((Col 200 180 122 ([int](215 * $a))), 7)
        $g.DrawLine($sp, $SLAGX, $SLAGY, 1016, 868); $sp.Dispose()
        RoundRect $g 972 942 156 60 10 (Col 26 24 22 235) (Col 255 116 32 ([int](150 * $a))) 2
        $fb = [System.Drawing.SolidBrush]::new((Col 255 140 40 ([int](75 * $a))))
        $g.FillRectangle($fb, 982, 950, 136, 46); $fb.Dispose()
        Txt $g "铁水 1450–1500℃" 18 ([System.Drawing.Color]::FromArgb([int](205 * $a), $HOT)) 1150 966 "lm"
    }

    if ($al["5"] -gt 0.01) {
        $a = Ease $al["5"]
        $gp = [System.Drawing.PointF[]]@(
            [System.Drawing.PointF]::new(760, 200), [System.Drawing.PointF]::new(760, 150),
            [System.Drawing.PointF]::new(1004, 150), [System.Drawing.PointF]::new(1004, 126))
        $pn = [System.Drawing.Pen]::new((Col 120 134 154 ([int](195 * $a))), 6)
        $pn.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
        $g.DrawLines($pn, $gp); $pn.Dispose()
        for ($i = 0; $i -lt 5; $i++) {
            $k = ($t * 0.55 + $i * 0.2) % 1.0
            if ($k -lt 0.5) { $x = 760; $y = 200 + (150 - 200) * ($k * 2) }
            else { $x = 760 + (1004 - 760) * (($k - 0.5) * 2); $y = 150 }
            $b = [System.Drawing.SolidBrush]::new((Col 255 196 92 ([int](215 * $a))))
            $g.FillEllipse($b, [float]($x - 5), [float]($y - 5), 10, 10); $b.Dispose()
        }
        Txt $g "高炉煤气" 20 ([System.Drawing.Color]::FromArgb([int](215 * $a), $INK)) 1016 128 "lm" $true
        Txt $g "除尘 → 热风炉 / 发电" 17 ([System.Drawing.Color]::FromArgb([int](195 * $a), $MUTED)) 1016 156 "lm"
    }

    foreach ($item in @(@(206, "炉喉"), @(330, "炉身"), @(500, "炉腰"), @(650, "炉腹"))) {
        $pn = [System.Drawing.Pen]::new((Col 138 152 172 60), 1)
        $g.DrawLine($pn, 908, $item[0], 946, $item[0]); $pn.Dispose()
        Txt $g $item[1] 19 $MUTED 952 $item[0] "lm"
    }

    # 右侧面板底衬
    RoundRect $g 1180 172 636 600 16 (Col 8 10 16 105) (Col 255 255 255 16) 1

    $pa = Clamp01 (($t - 0.4) / 0.8)
    Txt $g "工艺步骤" 19 ([System.Drawing.Color]::FromArgb([int](255 * $pa), $MUTED)) $PANEL_X 188
    $y = 244
    foreach ($p in $PH) {
        $act = ($p.n -eq $idx)
        if ($act) {
            RoundRect $g ($PANEL_X - 16) ($y - 12) 616 42 8 (Col 255 116 32 ([int](22 * $pa))) (Col 255 116 32 ([int](70 * $pa))) 1
        }
        $col = if ($act) { [System.Drawing.Color]::FromArgb(255, $ORANGE) } else { [System.Drawing.Color]::FromArgb([int](140 * $pa), $MUTED) }
        $db = [System.Drawing.SolidBrush]::new($col)
        $g.FillEllipse($db, $PANEL_X, $y + 3, 8, 8); $db.Dispose()
        Txt $g ("{0}　{1}" -f $p.n, $p.name) 26 $col ($PANEL_X + 24) $y "la" $act
        $y += 56
    }
    if ($idx) {
        $yy = 646
        foreach ($ln in (Wrap $g $CAP[$idx] 32 610)) {
            Txt $g $ln 32 ([System.Drawing.Color]::FromArgb([int](240 * $pa), $INK)) $PANEL_X $yy
            $yy += 50
        }
        $eq = ($PH | Where-Object { $_.n -eq $idx }).eq
        RoundRect $g ($PANEL_X - 6) ($yy + 22) 626 70 10 (Col 255 255 255 ([int](10 * $pa))) (Col 255 255 255 ([int](26 * $pa))) 1
        Txt $g $eq 25 ([System.Drawing.Color]::FromArgb([int](240 * $pa), $HOT)) ($PANEL_X + 18) ($yy + 57) "lm" $true
    }

    $pn = [System.Drawing.Pen]::new((Col 255 255 255 22), 3); $g.DrawLine($pn, 110, 1032, 1810, 1032); $pn.Dispose()
    $pw = 1700 * (Clamp01 ($t / $DUR))
    $pn2 = [System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb(220, $ORANGE), 3)
    $g.DrawLine($pn2, 110, 1032, [float](110 + $pw), 1032); $pn2.Dispose()
    Txt $g "高炉炼铁 · 工艺流程演示" 18 $MUTED 110 995
    Txt $g ("{0:00.0}s / {1:0.0}s" -f $t, $DUR) 18 $MUTED 1810 995 "ra"

    if ($t -gt 25.35) {
        $k = Ease (Clamp01 (($t - 25.35) / 0.4))
        $ob = [System.Drawing.SolidBrush]::new((Col 6 8 12 ([int](252 * $k))))
        $g.FillRectangle($ob, 0, 0, $W, $H); $ob.Dispose()
        $ca = [int](255 * (Ease (Clamp01 (($t - 25.7) / 0.6))))
        Txt $g "高炉的本质是三件事" 36 ([System.Drawing.Color]::FromArgb($ca, $MUTED)) 960 384 "mm"
        Txt $g "还原　·　熔化　·　分离" 84 ([System.Drawing.Color]::FromArgb($ca, $INK)) 960 478 "mm" $true
        $y2 = 604
        foreach ($s in @("Fe₂O₃ + 3CO → 2Fe + 3CO₂　　（还原）", "CaO + SiO₂ → CaSiO₃　　　　（造渣）", "C + O₂ → CO₂ + 热　　　　　（供热）")) {
            Txt $g $s 29 ([System.Drawing.Color]::FromArgb([int](235 * $ca / 255), $HOT)) 960 $y2 "mm"
            $y2 += 60
        }
    }

    $g.Dispose()
    return $bmp
}

# ---------- 执行 ----------
if ($Stills) {
    $sd = Join-Path $here "stills"
    New-Item -ItemType Directory -Path $sd -Force | Out-Null
    foreach ($ts in @(1.5, 7.0, 13.0, 18.5, 23.5, 27.2)) {
        $b = Render $ts
        $b.Save((Join-Path $sd ("still_{0:0000.0}.png" -f $ts)), [System.Drawing.Imaging.ImageFormat]::Png)
        $b.Dispose()
        Write-Host "still $ts"
    }
    return
}

if (-not (Test-Path $FrameDir)) { New-Item -ItemType Directory -Path $FrameDir -Force | Out-Null }
$sw = [System.Diagnostics.Stopwatch]::StartNew()
for ($i = $Start; $i -lt $End; $i++) {
    $b = Render ($i / $FPS)
    $b.Save((Join-Path $FrameDir ("f_{0:0000}.png" -f $i)), [System.Drawing.Imaging.ImageFormat]::Png)
    $b.Dispose()
    if ($i % 60 -eq 0) { Write-Host ("frame {0}/{1}  {2:N1}s" -f $i, $End, $sw.Elapsed.TotalSeconds) }
}
Write-Host ("frames done in {0:N1}s" -f $sw.Elapsed.TotalSeconds)

if ($Encode) {
    $ff = if ($env:FFMPEG) { $env:FFMPEG } else { "ffmpeg" }
    $outMp4 = $Out
    $outDir = Split-Path -Parent $outMp4
    if (-not (Test-Path -LiteralPath $outDir)) { New-Item -ItemType Directory -Path $outDir -Force | Out-Null }
    & $ff -hide_banner -loglevel error -y -framerate $FPS -i (Join-Path $FrameDir "f_%04d.png") `
        -c:v libx264 -preset slower -crf 16 -tune animation -pix_fmt yuv420p `
        -profile:v high -level 4.1 -movflags +faststart $outMp4
    if ($LASTEXITCODE -ne 0) { throw "x264 编码失败，ffmpeg 退出码 $LASTEXITCODE" }
    $wav = Join-Path $here "assets\score.wav"
    if (Test-Path -LiteralPath $wav) {
        $tmp = Join-Path $outDir "_mux.mp4"
        & $ff -hide_banner -loglevel error -y -i $outMp4 -i $wav -c:v copy -c:a aac -b:a 192k -shortest $tmp
        if ($LASTEXITCODE -eq 0) { Move-Item -LiteralPath $tmp -Destination $outMp4 -Force }
    }
    Write-Host ("mp4: {0}  {1:N1} MB" -f $outMp4, ((Get-Item $outMp4).Length / 1MB))
}
