# steel-process-viz

钢铁流程可视化：高炉炼铁与连铸工艺流程动画的**纯代码渲染管线**。

不是用三维软件建模，也不是用模板剪出来的：每一帧都是 PowerShell 调 GDI+ 现场画出来的圆、多边形、渐变和文字，再用 ffmpeg 编成 MP4，配乐也是 C# 实时算出来的。整个仓库没有任何第三方库依赖。

成品：1920×1080 / 30fps / 28.5s / H.264 High + AAC。

## 管线

1. **画**：`System.Drawing`（GDI+）逐帧画成 PNG，855 帧约 2 分钟。
2. **编**：ffmpeg 直读帧序列，libx264 `preset slower` / `CRF 16` / `tune animation`，855 帧约 13 秒。
3. **奏**：配乐不找素材，`Add-Type` 内联 C# 实时合成波形，0.7 秒算完 28.5 秒立体声。

这种内容（大面积纯色 + 渐变 + 文字）没有噪点，x264 的压缩效率极高：1080p 跑 CRF 16 只要 1.2 Mb/s 就能画得很干净，28.5 秒的成片不到 5 MB。

## 为什么还有一条“管道模式”

这套东西最初是在一台开了「智能应用控制」（Smart App Control，Windows 11 的驱动级应用白名单）的机器上被逼出来的：所有未签名可执行文件都被拦，Pillow 装不上，下载的 ffmpeg 跑不起来，`git.exe` 都直接以 `0xC0E90002` 退出。

当时能用的只有微软签名组件，而且系统里现成的 ffmpeg 没有 PNG 解码器，于是走了这条路：GDI+ 画图 → `LockBits` 取 BGRA 字节 → stdin rawvideo 管道 → ffmpeg 编码。现在 `stream_encode.ps1 -Pipe` 完整保留了它：需要时（比如又只能在锁死的环境里跑）仍能出片，而默认路径已经是正常的帧序列编码。

## 文件

| 文件 | 作用 |
| --- | --- |
| `render_film.ps1` | 高炉炼铁：上料 / 鼓风燃烧 / 还原熔化 / 出铁出渣 / 煤气回收 |
| `render_cast.ps1` | 连铸：钢包与中间包 / 结晶器一次冷却 / 二冷与拉矫 / 火焰切割 / 出坯 |
| `stream_encode.ps1` | 帧序列 → MP4（默认 x264；`-Pipe` 走 rawvideo 管道） |
| `make_music.ps1` | 纯代码合成 28.5s 配乐 WAV |

## 用法

```powershell
# 环境：ffmpeg 带 libx264（winget install Gyan.FFmpeg 或自备构建）
# ffmpeg 不在 PATH 时，用 -FFmpeg 参数或 $env:FFMPEG 指定路径

# 1) 渲染整片帧（约 2 分钟，855 帧）
.\render_film.ps1

# 2) 只看几个关键帧，快速检查构图
.\render_film.ps1 -Stills

# 3) 只重渲某一段（起止帧号）
.\render_cast.ps1 -Start 300 -End 480

# 4) 配乐
.\make_music.ps1 -Out .\assets\score.wav

# 5) 编码 + 合音轨（一步到位）
.\stream_encode.ps1 -FrameDir D:\steel-frames\film -Audio .\assets\score.wav -Out D:\steel-videos\blast-furnace.mp4

# 6) 也可以让渲染器自己收尾：x264 编码，并自动找 score.wav 合音轨
.\render_film.ps1 -Encode   # → D:\steel-videos\blast-furnace.mp4
.\render_cast.ps1 -Encode   # → D:\steel-videos\continuous-casting.mp4

# 7) 兼容模式：没有 png 解码器时，自己喂像素
.\stream_encode.ps1 -FrameDir D:\steel-frames\film -Out D:\steel-videos\out.mp4 -Pipe
```

`stream_encode.ps1` 也可单独调码控：`-Crf 14`、`-Preset veryslow` 等。三个脚本都支持 `-Out` 自定成片路径。

## 帧缓存与成片放哪

855 张 1080p PNG 约 900 MB，两套加起来近 2 GB，不适合放系统盘，因此**帧缓存和成片默认都不落 C 盘**。优先级：

| 类别 | 默认目录 | 可用参数 | 可用环境变量 |
| --- | --- | --- | --- |
| 帧缓存 | `D:\steel-frames\film` / `cast` | `-FrameDir` | `STEEL_FRAMES` |
| 成片 MP4 | `D:\steel-videos` | `-Out` | `STEEL_OUT` |

只有 D 盘不存在时才退回脚本同目录。想换到其他盘，不用改脚本：

```powershell
$env:STEEL_FRAMES = 'E:\viz-cache'    # 帧缓存根目录，脚本在其下建 film / cast
$env:STEEL_OUT    = 'E:\viz-videos'   # 成片目录
```

## 设计要点

**阶段系统**。两个文件用同一套结构：`$PH` 定义五个阶段的时间窗、名称、公式，`$CAP` 是对应解说。每帧根据 `$t` 算出各阶段透明度，由此驱动粒子、液流、标注的出入场。

**设备常驻 vs 阶段出现**。高炉是间歇式的，炉体固定、铁水只在出铁段出现；连铸是连续式的，钢包 / 中间包 / 结晶器全程在场，只让喷淋、拉矫辊、割枪按阶段登场。这个区别用一个 `$intro` 总体淡入变量就表达了。

**铸流是一条带温度的路径**。`PathAt()` 把竖直段 → 90° 圆弧 → 水平段参数化成 0–1，`Heat()` 把位置映射到 1500℃ 黄白 → 900℃ 暗红的颜色标尺，沿路径采样 200 段逐段画。液芯宽度沿程收窄到零，就是凝固终点。

**配图不抢字**。实景照片按阶段交叉淡入，每张单独配亮度权重（天光亮的压得狠，暗的工业夜景留更多），再叠左 / 右 / 上 / 下四向渐变，保证文字和小图在任何一帧上都读得清。

**配乐是算出来的**。Am–F–C–G 四和弦铺底 + 低音 + 八分音符琶音 + 每两拍低频脉冲 + 段落转折处金属撞击 + 出铁前噪声爬升 + 多抽头混响。在 C# 里直接算四路总线（干声 L/R + 混响发送），最后 `tanh` 软限幅归一。

## 两个踩过的坑

**PowerShell 变量名大小写不敏感**。喷淋循环里写 `$ph`，直接覆盖了阶段数组 `$PH`（同理 `$w` 覆盖了画布宽度 `$W`），现象是“某一帧右侧面板整段空白”。遇到“莫名其妙丢东西”，先查变量名是不是撞了。

**`Pen` 没有 `(color, width, LineCap)` 这个重载**。得先 `new` 再分别赋 `StartCap` / `EndCap`。

## 关于配图

`assets/` 与 `assets_cast/` 里的实景照片没有入库（体积太大，且仅供本仓库演示用）。脚本找不到图会直接报错退出；想跑配图版，自备同名 JPG（或把 `$script:PHOTO` 改空，跑纯向量版）。

## 编码器选择的一点记录

同一批帧换过三种编法，可以拿来当参考：

| 编码方式 | 帧率 | 码率 | 体积 | 观感 |
| --- | --- | --- | --- | --- |
| MediaFoundation `h264_mf` 固定码率 | 30 | 2.9 Mb/s | 10.5 MB | 暗部渐变有泥斑 |
| `h264_mf` quality VBR | 30 | 2.1 Mb/s | 8.1 MB | 更差，不可用 |
| libx264 CRF 16 `tune animation` | 30 | 1.2 Mb/s | 4.7 MB | 干净 |

`h264_mf` 输出的是 Constrained Baseline（无 CABAC / 无 B 帧 / 无 AQ），压缩效率天然吃亏，只能抬码率硬顶。
