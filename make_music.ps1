# 纯代码合成配乐 —— 28.5s 工业氛围曲，输出 16bit/44.1k 立体声 WAV
# 不读任何音频素材：和弦、低音、琶音、鼓点、噪声全在 C# 里实时算
param(
    [string]$Out = "",
    [double]$Dur = 28.5
)
$ErrorActionPreference = "Stop"
if (-not $Out) { $Out = Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) "score.wav" }

$code = @'
using System;
using System.IO;
using System.Text;

public static class Score
{
    const int SR = 44100;

    // 直接写四条总线：干声 L/R + 混响发送 WL/WR
    static void Tone(double[] L, double[] R, double[] WL, double[] WR, double t0, double len,
                     double f, double amp, double pan, double atk, double rel, int harm, double vib, double wet)
    {
        int N = L.Length;
        int i0 = (int)(t0 * SR); if (i0 < 0) i0 = 0;
        int i1 = (int)((t0 + len) * SR); if (i1 > N) i1 = N;
        double gl = Math.Cos(pan * Math.PI / 2) * (1 - wet);
        double gr = Math.Sin(pan * Math.PI / 2) * (1 - wet);
        double wl = Math.Cos(pan * Math.PI / 2) * wet;
        double wr = Math.Sin(pan * Math.PI / 2) * wet;
        for (int i = i0; i < i1; i++)
        {
            double t = (double)(i - i0) / SR;
            double env = 1.0;
            if (t < atk && atk > 0) env = t / atk;
            double tail = (t0 + len) - (i / (double)SR);
            if (tail < rel && rel > 0) env *= Math.Max(0.0, tail / rel);
            if (env < 0) env = 0;
            env = env * env * (3 - 2 * env);
            double ph = 2 * Math.PI * f * t;
            double s = 0;
            for (int h = 1; h <= harm; h++)
                s += Math.Sin(ph * h + vib * h * t) / (h * h * 0.9 + 0.1);
            s *= amp * env;
            L[i] += s * gl; R[i] += s * gr;
            WL[i] += s * wl; WR[i] += s * wr;
        }
    }

    static void Kick(double[] L, double[] R, double[] WL, double[] WR, double t0, double amp)
    {
        int N = L.Length;
        int i0 = (int)(t0 * SR); if (i0 < 0) i0 = 0;
        double ph = 0;
        for (int i = i0; i < N; i++)
        {
            double t = (double)(i - i0) / SR;
            if (t > 1.2) break;
            double f = 46 + 110 * Math.Exp(-t * 32);
            ph += 2 * Math.PI * f / SR;
            double env = Math.Exp(-t * 7.5) * (1 - Math.Exp(-t * 400));
            double s = Math.Sin(ph) * env * amp;
            L[i] += s; R[i] += s;
            WL[i] += s * 0.18; WR[i] += s * 0.18;
        }
    }

    static void Noise(double[] L, double[] R, double[] WL, double[] WR, double t0, double len,
                      double amp, double pan, double decay, double lpCoef, Random rng, double sweepTo)
    {
        int N = L.Length;
        int i0 = (int)(t0 * SR); if (i0 < 0) i0 = 0;
        int i1 = (int)((t0 + len) * SR); if (i1 > N) i1 = N;
        double gl = Math.Cos(pan * Math.PI / 2);
        double gr = Math.Sin(pan * Math.PI / 2);
        double z = 0, z2 = 0;
        for (int i = i0; i < i1; i++)
        {
            double k = (double)(i - i0) / (i1 - i0);
            double c = lpCoef + (sweepTo - lpCoef) * k;
            double w = rng.NextDouble() * 2 - 1;
            z += c * (w - z);
            z2 += 0.12 * (z - z2);
            double s = (z - z2) * Math.Exp(-k * decay) * Math.Min(1.0, k * 40) * amp;
            L[i] += s * gl; R[i] += s * gr;
            WL[i] += s * gl * 0.35; WR[i] += s * gr * 0.35;
        }
    }

    public static string Generate(string path, double dur)
    {
        int N = (int)(SR * dur);
        double[] L = new double[N]; double[] R = new double[N];
        double[] WL = new double[N]; double[] WR = new double[N];
        var rng = new Random(20261215);

        // 和声：Am - F - C - G，每和弦两小节
        double[][] ch = {
            new double[]{ 220.00, 261.63, 329.63 },
            new double[]{ 174.61, 220.00, 261.63 },
            new double[]{ 261.63, 329.63, 392.00 },
            new double[]{ 196.00, 246.94, 293.66 }
        };
        double[] bassN = { 55.00, 43.65, 65.41, 49.00 };
        double bar = dur / 8.0;

        for (int c = 0; c < 4; c++)
        {
            double t0 = c * 2 * bar;
            for (int k = 0; k < 3; k++)
            {
                Tone(L, R, WL, WR, t0, 2 * bar + 1.2, ch[c][k] * 0.998, 0.070, 0.28, 1.4, 1.8, 3, 0.35, 0.30);
                Tone(L, R, WL, WR, t0, 2 * bar + 1.2, ch[c][k] * 1.002, 0.070, 0.72, 1.4, 1.8, 3, 0.35, 0.30);
            }
            Tone(L, R, WL, WR, t0, 2 * bar + 0.7, bassN[c], 0.115, 0.5, 0.5, 1.2, 2, 0.0, 0.10);

            double[] pat = { 1.0, 2.0, 3.0, 2.0, 4.0, 3.0, 2.0, 1.5 };
            for (int b = 0; b < 2; b++)
                for (int e = 0; e < 8; e++)
                {
                    double t = t0 + b * bar + e * bar / 8.0;
                    if (t > dur - 0.8) continue;
                    double f = ch[c][(e + b) % 3] * (pat[e] >= 3.0 ? 2.0 : 1.0);
                    double a = 0.055 * (pat[e] >= 2.0 ? 1.0 : 0.75);
                    Tone(L, R, WL, WR, t, 1.1, f, a, 0.42, 0.006, 0.9, 2, 0.0, 0.42);
                }
        }

        for (double t = 1.9; t < dur - 1.2; t += bar / 2.0)
            Kick(L, R, WL, WR, t, 0.34);

        double[] clanks = { 5.70, 10.90, 16.30, 21.70 };
        for (int i = 0; i < clanks.Length; i++)
        {
            Noise(L, R, WL, WR, clanks[i], 1.6, 0.15, 0.62, 6.0, 0.55, rng, 0.02);
            Tone(L, R, WL, WR, clanks[i], 1.2, 1740.0, 0.028, 0.62, 0.002, 0.7, 1, 0.0, 0.45);
            Tone(L, R, WL, WR, clanks[i], 1.0, 2610.0, 0.016, 0.60, 0.002, 0.5, 1, 0.0, 0.45);
        }

        Noise(L, R, WL, WR, 13.2, 3.1, 0.10, 0.55, 0.9, 0.04, rng, 0.45);

        int[] d = { (int)(0.093 * SR), (int)(0.157 * SR), (int)(0.223 * SR), (int)(0.311 * SR) };
        double[] g = { 0.34, 0.24, 0.16, 0.10 };
        for (int k = 0; k < d.Length; k++)
            for (int i = d[k]; i < N; i++)
            {
                L[i] += WL[i - d[k]] * g[k];
                R[i] += WR[i - d[k]] * g[k];
            }

        double peak = 0;
        for (int i = 0; i < N; i++)
        {
            double t = (double)i / SR;
            double fade = 1.0;
            if (t < 1.4) fade = t / 1.4;
            double to = dur - 2.6;
            if (t > to) fade *= Math.Max(0.0, (dur - t) / 2.6);
            L[i] = Math.Tanh(L[i] * 1.15) * fade;
            R[i] = Math.Tanh(R[i] * 1.15) * fade;
            peak = Math.Max(peak, Math.Max(Math.Abs(L[i]), Math.Abs(R[i])));
        }
        double norm = peak > 0 ? 0.88 / peak : 1.0;

        using (var fs = new FileStream(path, FileMode.Create, FileAccess.Write))
        using (var bw = new BinaryWriter(fs, Encoding.ASCII))
        {
            int dataBytes = N * 4;
            bw.Write(Encoding.ASCII.GetBytes("RIFF"));
            bw.Write(36 + dataBytes);
            bw.Write(Encoding.ASCII.GetBytes("WAVEfmt "));
            bw.Write(16); bw.Write((short)1); bw.Write((short)2);
            bw.Write(SR); bw.Write(SR * 4); bw.Write((short)4); bw.Write((short)16);
            bw.Write(Encoding.ASCII.GetBytes("data"));
            bw.Write(dataBytes);
            for (int i = 0; i < N; i++)
            {
                bw.Write((short)Math.Max(-32767, Math.Min(32767, L[i] * norm * 32767)));
                bw.Write((short)Math.Max(-32767, Math.Min(32767, R[i] * norm * 32767)));
            }
        }
        return string.Format("peak_raw={0:F2}  norm={1:F2}", peak, norm);
    }
}
'@

Add-Type -TypeDefinition $code -Language CSharp
New-Item -ItemType Directory -Path (Split-Path $Out) -Force | Out-Null
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$r = [Score]::Generate($Out, $Dur)
Write-Host ("{0}  {1}" -f $r, $Out)
Write-Host ("耗时 {0:N1}s  大小 {1:N2} MB" -f $sw.Elapsed.TotalSeconds, ((Get-Item $Out).Length / 1MB))
