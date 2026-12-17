# 连铸工艺流程 · 配图版 —— GDI+ 逐帧渲染（含实景配图，绕开应用控制策略）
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
    $FrameDir = Join-Path $fb 'cast'
}
# 成片默认也写 D 盘：优先 -Out，其次 $env:STEEL_OUT，再次 D:\steel-videos，最后脚本同目录
if (-not $Out) {
    $ob = if ($env:STEEL_OUT) { $env:STEEL_OUT }
          elseif (Test-Path -LiteralPath 'D:\') { 'D:\steel-videos' }
          else { $here }
    $Out = Join-Path $ob 'continuous-casting.mp4'
}

function Col($r, $g, $b, $a = 255) { [System.Drawing.Color]::FromArgb($a, $r, $g, $b) }
$INK    = Col 232 238 246
$MUTED  = Col 138 152 172
$COOL   = Col 92 168 255
$ORANGE = Col 255 116 32
$HOT    = Col 255 196 92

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

function Build-BG() {
    $bmp = [System.Drawing.Bitmap]::new($W, $H)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $rect = [System.Drawing.Rectangle]::new(0, 0, $W, $H)
    $lg = [System.Drawing.Drawing2D.LinearGradientBrush]::new($rect, (Col 9 12 18), (Col 16 21 30), 90)
    $g.FillRectangle($lg, $rect); $lg.Dispose(); $g.Dispose()
    return $bmp
}
$script:bg = Build-BG

# ---------- 实景配图 ----------
$script:photos = @{}
foreach ($n in @('pour', 'mold', 'strand', 'torch', 'slab')) {
    $p = Join-Path $here "assets_cast\$n.jpg"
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
$script:PW  = @{ pour = 0.52; mold = 0.40; strand = 0.48; torch = 0.44; slab = 0.48 }
$script:PDX = @{ pour = -60; mold = -240; strand = 0; torch = -220; slab = 120 }
$script:PHOTO = @(
    @{ n = 'mold';   s = -1.0; e = 1.0 },
    @{ n = 'pour';   s = 0.5;  e = 6.1 },
    @{ n = 'mold';   s = 5.7;  e = 11.3 },
    @{ n = 'strand'; s = 10.9; e = 16.7 },
    @{ n = 'torch';  s = 16.3; e = 22.1 },
    @{ n = 'slab';   s = 21.7; e = 26.3 }
)

# ---------- 铸流中心线：竖直 → 90° 圆弧 → 水平 ----------
$R  = 140.0
$VX = 385.0; $VY0 = 566.0; $VY1 = 742.0
$CX = 525.0; $CY = 742.0
$HX0 = 525.0; $HX1 = 1040.0; $HY = 882.0
$SEG1 = $VY1 - $VY0
$SEG2 = $R * [Math]::PI / 2
$SEG3 = $HX1 - $HX0
$TOTL = $SEG1 + $SEG2 + $SEG3

function PathAt([double]$t) {
    $s = [Math]::Max(0.0, [Math]::Min(1.0, $t)) * $TOTL
    if ($s -le $SEG1) { return @{ x = $VX; y = $VY0 + $s; k = 0 } }
    $s -= $SEG1
    if ($s -le $SEG2) {
        $th = [Math]::PI - ($s / $R)
        return @{ x = $CX + $R * [Math]::Cos($th); y = $CY + $R * [Math]::Sin($th); k = 1 }
    }
    $s -= $SEG2
    return @{ x = $HX0 + $s; y = $HY; k = 2 }
}

function Heat([double]$t) {
    $stops = @(
        @(0.00, 255, 248, 214), @(0.10, 255, 226, 150), @(0.26, 255, 176, 74),
        @(0.46, 250, 122, 40), @(0.70, 206, 74, 28), @(1.00, 148, 52, 24)
    )
    for ($i = 0; $i -lt $stops.Count - 1; $i++) {
        $a = $stops[$i]; $b = $stops[$i + 1]
        if ($t -le $b[0]) {
            $f = ($t - $a[0]) / ($b[0] - $a[0])
            return Col ([int]($a[1] + ($b[1] - $a[1]) * $f)) ([int]($a[2] + ($b[2] - $a[2]) * $f)) ([int]($a[3] + ($b[3] - $a[3]) * $f))
        }
    }
    return Col 148 52 24
}

# ---------- 阶段 ----------
$PH = @(
    @{ s = 0.6;  e = 5.8;  n = "1"; name = "钢包与中间包"; eq = "液面稳定 · 控流" },
    @{ s = 5.8;  e = 11.0; n = "2"; name = "结晶器一次冷却"; eq = "坯壳 ≈ 10–15 mm" },
    @{ s = 11.0; e = 16.4; n = "3"; name = "二冷与拉矫"; eq = "凝固终点 · 液芯消失" },
    @{ s = 16.4; e = 21.8; n = "4"; name = "火焰切割"; eq = "定尺 6–12 m" },
    @{ s = 21.8; e = 25.8; n = "5"; name = "出坯与轧制"; eq = "铸坯 → 加热炉 → 轧制" }
)
$CAP = @{
    "1" = "钢水由钢包注入中间包，中间包稳压、分流，再经浸入式水口平稳进入结晶器。"
    "2" = "结晶器铜壁通水强冷，钢水表层迅速凝固成坯壳，芯部仍是液芯。"
    "3" = "二冷区喷水继续冷却，坯壳逐渐增厚直至液芯消失；拉矫机把弧线段矫直。"
    "4" = "铸坯按定尺长度用火焰切割机切断，切口平整，随后进入输出辊道。"
    "5" = "定尺铸坯送加热炉均温后轧制成板坯、方坯或圆坯，进入下道工序。"
}

function Clamp01([double]$v) { if ($v -lt 0) { 0.0 } elseif ($v -gt 1) { 1.0 } else { $v } }
function Ease([double]$t) { $t = Clamp01 $t; 1 - [Math]::Pow(1 - $t, 3) }

$destRect = [System.Drawing.Rectangle]::new(0, 0, $W, $H)
function Draw-Photo($g, [double]$t, [string]$name, [double]$alpha, [double]$dir) {
    if ($alpha -le 0.004) { return }
    $phaseLen = 5.6
    $k = Clamp01 (($t % $phaseLen) / $phaseLen)
    $z = 1.045 + 0.045 * $dir * $k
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

    $tot = 0.0
    foreach ($p in $script:PHOTO) {
        $a = (Clamp01 (($t - $p.s) / 0.85)) * (Clamp01 (($p.e - $t) / 0.85))
        if ($a -gt 0.004) { $tot += $a }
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

    Txt $g "连铸工艺流程" 58 $INK 110 62 "la" $true
    Txt $g "Continuous Casting　·　凝固 · 牵引 · 定尺" 22 $MUTED 110 138

    # 温度标尺
    for ($y = 240; $y -lt 880; $y++) {
        $k = ($y - 240) / 640
        $c = Col ([int](110 + 145 * $k)) ([int](170 - 90 * $k)) ([int](255 - 215 * $k)) 165
        $pn = [System.Drawing.Pen]::new($c, 1); $g.DrawLine($pn, 150, $y, 174, $y); $pn.Dispose()
    }
    foreach ($item in @(@(300, "≈1550℃"), @(560, "≈1200℃"), @(800, "≈900℃"))) {
        Txt $g $item[1] 19 $MUTED 202 $item[0] "lm"
    }
    Txt $g "温度" 19 $MUTED 148 204

    # 阶段透明度
    $idx = $null; $al = @{}
    foreach ($p in $PH) {
        $al[$p.n] = [double]((Clamp01 (($t - $p.s) / 0.45)) * (Clamp01 (($p.e - $t) / 0.3)))
        if ($t -ge $p.s -and $t -lt $p.e) { $idx = $p.n }
    }
    $pulse = 0.5 + 0.5 * [Math]::Sin($t * 3.0)
    $a2 = Ease $al["2"]; $a3 = Ease $al["3"]; $a4 = Ease $al["4"]; $a5 = Ease $al["5"]
    $intro = Ease (Clamp01 (($t - 0.45) / 2.0))   # 设备开机：整体淡入后常驻

    # ---- 钢包 ----
    if ($intro -gt 0.01) {
        $lp = 300.0 - 42.0 * (Clamp01 (($t - 0.7) / 2.2))   # 液面从底部升起并保持
        $lad = [System.Drawing.Drawing2D.GraphicsPath]::new()
        $lad.AddPolygon([System.Drawing.PointF[]]@(
            [System.Drawing.PointF]::new(300, 186), [System.Drawing.PointF]::new(470, 186),
            [System.Drawing.PointF]::new(470, 286), [System.Drawing.PointF]::new(452, 312),
            [System.Drawing.PointF]::new(318, 312), [System.Drawing.PointF]::new(300, 286)))
        $lad.CloseFigure()
        $lg2 = [System.Drawing.Drawing2D.LinearGradientBrush]::new(
            [System.Drawing.RectangleF]::new(300, 186, 170, 126), (Col 46 52 62 240), (Col 26 30 38 240), 0)
        $g.FillPath($lg2, $lad); $lg2.Dispose()
        $st2 = $g.Save(); $g.SetClip($lad)
        $lb = [System.Drawing.SolidBrush]::new((Col 255 190 90 ([int](215 * $intro))))
        $g.FillRectangle($lb, 306, [float]$lp, 158, 300); $lb.Dispose()
        $g.Restore($st2)
        $pnL = [System.Drawing.Pen]::new((Col 120 140 165 ([int](215 * $intro))), 3)
        $g.DrawPath($pnL, $lad); $pnL.Dispose(); $lad.Dispose()

        # 注流
        $sf = 0.6 + 0.4 * [Math]::Sin($t * 9)
        $spn = [System.Drawing.Pen]::new((Col 255 236 180 ([int](240 * $intro))), [float](7 + 2 * $sf))
        $g.DrawLine($spn, 385, 312, 385, 344); $spn.Dispose()
        for ($i = 0; $i -lt 4; $i++) {
            $yy = 314 + (($t * 260 + $i * 26) % 30)
            $b = [System.Drawing.SolidBrush]::new((Col 255 210 120 ([int](170 * $intro))))
            $g.FillEllipse($b, 381 + ($i % 2) * 5, [float]$yy, 5, 5); $b.Dispose()
        }

        # 中间包
        $td = [System.Drawing.Drawing2D.GraphicsPath]::new()
        $td.AddPolygon([System.Drawing.PointF[]]@(
            [System.Drawing.PointF]::new(306, 344), [System.Drawing.PointF]::new(464, 344),
            [System.Drawing.PointF]::new(442, 406), [System.Drawing.PointF]::new(328, 406)))
        $td.CloseFigure()
        $lg3 = [System.Drawing.Drawing2D.LinearGradientBrush]::new(
            [System.Drawing.RectangleF]::new(306, 344, 158, 62), (Col 44 50 60 240), (Col 24 28 36 240), 0)
        $g.FillPath($lg3, $td); $lg3.Dispose()
        $st3 = $g.Save(); $g.SetClip($td)
        $tb = [System.Drawing.SolidBrush]::new((Col 255 200 110 ([int](225 * $intro))))
        $g.FillRectangle($tb, 316, 356, 150, 52); $tb.Dispose()
        $g.Restore($st3)
        $pnT = [System.Drawing.Pen]::new((Col 120 140 165 ([int](215 * $intro))), 3)
        $g.DrawPath($pnT, $td); $pnT.Dispose(); $td.Dispose()

        # 浸入式水口
        $b2 = [System.Drawing.SolidBrush]::new((Col 120 128 140 ([int](235 * $intro))))
        $g.FillRectangle($b2, 372, 406, 26, 46); $b2.Dispose()
    }

    # ---- 结晶器 ----
    if ($intro -gt 0.01 -or $a2 -gt 0.01) {
        $am = [Math]::Max($intro, $a2)
        $mw = 80.0; $mx = 345.0; $my = 452.0; $mh = 114.0
        $lgm = [System.Drawing.Drawing2D.LinearGradientBrush]::new(
            [System.Drawing.RectangleF]::new([float]$mx, [float]$my, [float]$mw, [float]$mh),
            (Col 62 92 122 235), (Col 30 46 64 235), 0)
        $g.FillRectangle($lgm, [float]$mx, [float]$my, [float]$mw, [float]$mh); $lgm.Dispose()
        # 铜壁 + 冷却水
        $apia = [int]((150 + 90 * $pulse) * $am)
        $pw = [System.Drawing.Pen]::new((Col 92 168 255 $apia), 7)
        $g.DrawLine($pw, [float]$mx, [float]$my, [float]$mx, [float]($my + $mh)); $pw.Dispose()
        $pw2 = [System.Drawing.Pen]::new((Col 92 168 255 $apia), 7)
        $g.DrawLine($pw2, [float]($mx + $mw), [float]$my, [float]($mx + $mw), [float]($my + $mh)); $pw2.Dispose()
        $pnm = [System.Drawing.Pen]::new((Col 150 190 235 ([int](200 * $am))), 2)
        $g.DrawRectangle($pnm, [float]$mx, [float]$my, [float]$mw, [float]$mh); $pnm.Dispose()
        # 液面
        $b3 = [System.Drawing.SolidBrush]::new((Col 255 236 190 ([int](225 * $am))))
        $g.FillRectangle($b3, [float]($mx + 8), [float]($my + 6), [float]($mw - 16), 8); $b3.Dispose()
    }

    # ---- 铸流 ----
    $NSEG = 200
    $pts = @()
    for ($i = 0; $i -le $NSEG; $i++) { $pts += PathAt ($i / $NSEG) }
    $rise = $intro
    if ($rise -gt 0.01) {
        $cutGap = 0.0
        if ($a5 -gt 0.01) { $cutGap = 900.0 * $a5 }
        for ($i = 0; $i -lt $NSEG; $i++) {
            $kk = $i / $NSEG
            if ($kk -gt $rise * 0.98) { break }
            $pa = $pts[$i]; $pb = $pts[$i + 1]
            if ($pa.x -gt 880 -and $cutGap -gt 0) { continue }
            $pen2 = [System.Drawing.Pen]::new((Heat $kk), [float]34)
            $pen2.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
            $pen2.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
            $g.DrawLine($pen2, [float]$pa.x, [float]$pa.y, [float]$pb.x, [float]$pb.y); $pen2.Dispose()
        }
        # 热辉光
        for ($i = 0; $i -lt $NSEG; $i += 2) {
            $kk = $i / $NSEG
            if ($kk -gt 0.55) { break }
            $pa = $pts[$i]; $pb = $pts[$i + 1]
            $ga = [int](26 * (1 - $kk / 0.55))
            if ($ga -le 0) { continue }
            $pg = [System.Drawing.Pen]::new((Col 255 150 60 $ga), [float]62)
            $pg.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
            $pg.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
            $g.DrawLine($pg, [float]$pa.x, [float]$pa.y, [float]$pb.x, [float]$pb.y); $pg.Dispose()
        }
    }
    # 液芯（凝固进度）
    if ($a2 -gt 0.01 -or $a3 -gt 0.01) {
        $coreA = [Math]::Max($a2 * 0.75, $a3)
        $coreEnd = 0.66 - 0.12 * $a3
        for ($i = 0; $i -lt $NSEG; $i++) {
            $kk = $i / $NSEG
            if ($kk -gt $coreEnd) { break }
            $cw = 22.0 * (1 - [Math]::Pow($kk / $coreEnd, 1.6))
            if ($cw -lt 1.0) { continue }
            $pa = $pts[$i]; $pb = $pts[$i + 1]
            $pen3 = [System.Drawing.Pen]::new((Col 255 246 205 ([int](190 * $coreA))), [float]$cw)
            $g.DrawLine($pen3, [float]$pa.x, [float]$pa.y, [float]$pb.x, [float]$pb.y); $pen3.Dispose()
        }
    }

    # ---- 二冷喷淋 ----
    if ($a3 -gt 0.01) {
        foreach ($yy in @(604, 662, 720)) {
            foreach ($side in @(-1, 1)) {
                $nx = if ($side -lt 0) { 320 } else { 450 }
                $b4 = [System.Drawing.SolidBrush]::new((Col 92 168 255 ([int](200 * $a3))))
                $g.FillEllipse($b4, [float]($nx - 7), [float]($yy - 7), 14, 14); $b4.Dispose()
                for ($j = 0; $j -lt 3; $j++) {
                    $sph = (($t * 3.2 + $j * 0.33) % 1.0)
                    $xx = $nx + $side * (16 + 26 * $sph)
                    $pa2 = [int](150 * $a3 * (1 - $sph))
                    if ($pa2 -le 0) { continue }
                    $pn4 = [System.Drawing.Pen]::new((Col 150 210 255 $pa2), 3)
                    $g.DrawLine($pn4, [float]$xx, [float]$yy, [float]($xx + $side * 10), [float]($yy + 8)); $pn4.Dispose()
                }
            }
        }
        Txt $g "二冷区" 20 ([System.Drawing.Color]::FromArgb([int](225 * $a3), $COOL)) 476 640 "lm" $true
        $pn5 = [System.Drawing.Pen]::new((Col 92 168 255 ([int](90 * $a3))), 1)
        $g.DrawLine($pn5, 428, 640, 466, 640); $pn5.Dispose()
    }

    # ---- 拉矫辊 ----
    if ($a3 -gt 0.01) {
        foreach ($tt in @(0.34, 0.44, 0.54, 0.64, 0.74)) {
            $p0 = PathAt $tt; $p1 = PathAt ([Math]::Min(1.0, $tt + 0.004))
            $dx = $p1.x - $p0.x; $dy = $p1.y - $p0.y
            $L = [Math]::Sqrt($dx * $dx + $dy * $dy); if ($L -lt 0.001) { continue }
            $nx2 = -$dy / $L; $ny2 = $dx / $L
            foreach ($sgn in @(-1, 1)) {
                $rx = $p0.x + $nx2 * 32 * $sgn; $ry = $p0.y + $ny2 * 32 * $sgn
                $b5 = [System.Drawing.SolidBrush]::new((Col 38 44 54 ([int](235 * $a3))))
                $g.FillEllipse($b5, [float]($rx - 13), [float]($ry - 13), 26, 26); $b5.Dispose()
                $pn6 = [System.Drawing.Pen]::new((Col 130 150 175 ([int](220 * $a3))), 2.5)
                $g.DrawEllipse($pn6, [float]($rx - 13), [float]($ry - 13), 26, 26); $pn6.Dispose()
                $sd = ($t * 2.4) % ([Math]::PI * 2)
                $pn7 = [System.Drawing.Pen]::new((Col 150 170 195 ([int](170 * $a3))), 2)
                $g.DrawLine($pn7, [float]$rx, [float]$ry, [float]($rx + 10 * [Math]::Cos($sd)), [float]($ry + 10 * [Math]::Sin($sd))); $pn7.Dispose()
            }
        }
        Txt $g "拉矫机" 20 ([System.Drawing.Color]::FromArgb([int](225 * $a3), $MUTED)) 690 806 "lm" $true
    }

    # ---- 火焰切割 ----
    if ($a4 -gt 0.01) {
        $b6 = [System.Drawing.SolidBrush]::new((Col 52 58 68 ([int](240 * $a4))))
        $g.FillRectangle($b6, 866, 800, 28, 44); $b6.Dispose()
        $b7 = [System.Drawing.SolidBrush]::new((Col 90 98 110 ([int](240 * $a4))))
        $g.FillRectangle($b7, 874, 844, 12, 16); $b7.Dispose()
        # 焰流
        $fl2 = 0.7 + 0.3 * [Math]::Sin($t * 26)
        $flame = [System.Drawing.Drawing2D.GraphicsPath]::new()
        $flame.AddPolygon([System.Drawing.PointF[]]@(
            [System.Drawing.PointF]::new(880, 860),
            [System.Drawing.PointF]::new([float](880 - 13 * $fl2), 878),
            [System.Drawing.PointF]::new(880, 884),
            [System.Drawing.PointF]::new([float](880 + 13 * $fl2), 878)))
        $flame.CloseFigure()
        $pfb = [System.Drawing.Drawing2D.PathGradientBrush]::new($flame)
        $pfb.CenterColor = [System.Drawing.Color]::FromArgb([int](235 * $a4), 255, 250, 215)
        $pfb.SurroundColors = [System.Drawing.Color[]]@([System.Drawing.Color]::FromArgb([int](160 * $a4), 255, 120, 40))
        $g.FillPath($pfb, $flame); $pfb.Dispose(); $flame.Dispose()
        # 火花
        $rndS = [System.Random]::new(31)
        for ($i = 0; $i -lt 40; $i++) {
            $sp2 = 40 + $rndS.NextDouble() * 90
            $ang = ($rndS.NextDouble() - 0.5) * 2.4
            $life = (($t * 1.7 + $rndS.NextDouble()) % 1.0)
            $sx2 = 880 + [Math]::Sin($ang) * $sp2 * $life
            $sy2 = 878 + [Math]::Cos($ang) * $sp2 * $life + 60 * $life * $life
            $sa = [int](220 * $a4 * (1 - $life))
            if ($sa -le 0) { continue }
            $b8 = [System.Drawing.SolidBrush]::new((Col 255 200 ([int](90 + 60 * $life)) $sa))
            $g.FillEllipse($b8, [float]($sx2 - 2), [float]($sy2 - 2), 4, 4); $b8.Dispose()
        }
        Txt $g "火焰切割" 20 ([System.Drawing.Color]::FromArgb([int](225 * $a4), $HOT)) 916 806 "lm" $true
    }

    # ---- 出坯 ----
    if ($a5 -gt 0.01) {
        $off = 44.0 * $a5
        $sx3 = 890 + $off
        RoundRect $g $sx3 ($HY - 16) 146 32 6 (Col 176 62 26 ([int](245 * $a5))) (Col 255 150 60 ([int](150 * $a5))) 2
        for ($i = 0; $i -lt 5; $i++) {
            $gx = 700 + $i * 78
            $b9 = [System.Drawing.SolidBrush]::new((Col 40 46 56 ([int](220 * $a5))))
            $g.FillEllipse($b9, [float]($gx - 10), [float]($HY + 16), 20, 20); $b9.Dispose()
            $pn8 = [System.Drawing.Pen]::new((Col 120 138 160 ([int](190 * $a5))), 2)
            $g.DrawEllipse($pn8, [float]($gx - 10), [float]($HY + 16), 20, 20); $pn8.Dispose()
        }
        Txt $g "铸坯" 20 ([System.Drawing.Color]::FromArgb([int](225 * $a5), $HOT)) 1006 946 "lm" $true
        Txt $g "→ 加热炉 / 轧制" 17 ([System.Drawing.Color]::FromArgb([int](200 * $a5), $MUTED)) 1006 976 "lm"
    }

    # ---- 标注 ----
    foreach ($lb2 in @(
        @{ s = "钢包"; tx = 486; ty = 216; lx = 470; ly = 216; a = $intro },
        @{ s = "中间包"; tx = 486; ty = 372; lx = 464; ly = 372; a = $intro },
        @{ s = "结晶器"; tx = 448; ty = 508; lx = 426; ly = 508; a = [Math]::Max($intro, $a2) },
        @{ s = "铸流"; tx = 426; ty = 700; lx = 404; ly = 700; a = $a3 }
    )) {
        if ($lb2.a -le 0.02) { continue }
        $pn9 = [System.Drawing.Pen]::new((Col 138 152 172 ([int](110 * $lb2.a))), 1)
        $g.DrawLine($pn9, $lb2.lx, $lb2.ly, ($lb2.tx - 8), $lb2.ty); $pn9.Dispose()
        Txt $g $lb2.s 19 ([System.Drawing.Color]::FromArgb([int](210 * $lb2.a), $MUTED)) $lb2.tx $lb2.ty "lm"
    }

    # ---- 右侧面板 ----
    RoundRect $g 1180 172 636 600 16 (Col 8 10 16 105) (Col 255 255 255 16) 1
    $pa3 = Clamp01 (($t - 0.4) / 0.8)
    Txt $g "工艺步骤" 19 ([System.Drawing.Color]::FromArgb([int](255 * $pa3), $MUTED)) 1210 188
    $y = 244
    foreach ($p in $PH) {
        $act = ($p.n -eq $idx)
        if ($act) { RoundRect $g 1194 ($y - 12) 616 42 8 (Col 255 116 32 ([int](22 * $pa3))) (Col 255 116 32 ([int](70 * $pa3))) 1 }
        $col = if ($act) { [System.Drawing.Color]::FromArgb(255, $ORANGE) } else { [System.Drawing.Color]::FromArgb([int](140 * $pa3), $MUTED) }
        $db = [System.Drawing.SolidBrush]::new($col)
        $g.FillEllipse($db, 1210, $y + 3, 8, 8); $db.Dispose()
        Txt $g ("{0}　{1}" -f $p.n, $p.name) 26 $col 1234 $y "la" $act
        $y += 56
    }
    if ($idx) {
        $yy2 = 646
        foreach ($ln in (Wrap $g $CAP[$idx] 32 610)) {
            Txt $g $ln 32 ([System.Drawing.Color]::FromArgb([int](240 * $pa3), $INK)) 1210 $yy2
            $yy2 += 50
        }
        $eq = ($PH | Where-Object { $_.n -eq $idx }).eq
        RoundRect $g 1204 ($yy2 + 22) 626 70 10 (Col 255 255 255 ([int](10 * $pa3))) (Col 255 255 255 ([int](26 * $pa3))) 1
        Txt $g $eq 25 ([System.Drawing.Color]::FromArgb([int](240 * $pa3), $HOT)) 1228 ($yy2 + 57) "lm" $true
    }

    # ---- 进度 ----
    $pn10 = [System.Drawing.Pen]::new((Col 255 255 255 22), 3); $g.DrawLine($pn10, 110, 1032, 1810, 1032); $pn10.Dispose()
    $pw3 = 1700 * (Clamp01 ($t / $DUR))
    $pn11 = [System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb(220, $ORANGE), 3)
    $g.DrawLine($pn11, 110, 1032, [float](110 + $pw3), 1032); $pn11.Dispose()
    Txt $g "连铸 · 工艺流程演示" 18 $MUTED 110 995
    Txt $g ("{0:00.0}s / {1:0.0}s" -f $t, $DUR) 18 $MUTED 1810 995 "ra"

    # ---- 结尾卡 ----
    if ($t -gt 25.35) {
        $k = Ease (Clamp01 (($t - 25.35) / 0.4))
        $ob2 = [System.Drawing.SolidBrush]::new((Col 6 8 12 ([int](255 * $k))))
        $g.FillRectangle($ob2, 0, 0, $W, $H); $ob2.Dispose()
        $ca = [int](255 * (Ease (Clamp01 (($t - 25.7) / 0.6))))
        Txt $g "连铸的本质是三件事" 36 ([System.Drawing.Color]::FromArgb($ca, $MUTED)) 960 384 "mm"
        Txt $g "凝固　·　牵引　·　定尺" 84 ([System.Drawing.Color]::FromArgb($ca, $INK)) 960 478 "mm" $true
        $y3 = 604
        foreach ($s2 in @("钢水 → 坯壳 → 铸坯　　　　（凝固）", "拉速 × 时间 = 冶金长度　　（牵引）", "火焰切割 → 定尺铸坯　　　（定尺）")) {
            Txt $g $s2 29 ([System.Drawing.Color]::FromArgb([int](235 * $ca / 255), $HOT)) 960 $y3 "mm"
            $y3 += 60
        }
    }

    $g.Dispose()
    return $bmp
}

# ---------- 执行 ----------
if ($Stills) {
    $sd = Join-Path $here "stills"
    New-Item -ItemType Directory -Path $sd -Force | Out-Null
    foreach ($ts in @(3.2, 8.0, 13.5, 19.0, 23.5, 27.2)) {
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
    $wav = Join-Path $here "assets_cast\score.wav"
    if (Test-Path -LiteralPath $wav) {
        $tmp = Join-Path $outDir "_mux.mp4"
        & $ff -hide_banner -loglevel error -y -i $outMp4 -i $wav -c:v copy -c:a aac -b:a 192k -shortest $tmp
        if ($LASTEXITCODE -eq 0) { Move-Item -LiteralPath $tmp -Destination $outMp4 -Force }
    }
    Write-Host ("mp4: {0}  {1:N1} MB" -f $outMp4, ((Get-Item $outMp4).Length / 1MB))
}
