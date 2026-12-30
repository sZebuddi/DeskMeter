# Draws the background pictures of the supplied designs. They are calculated, nothing is taken from elsewhere. Author: ZebnClaude
Add-Type -ReferencedAssemblies System.Drawing @'
using System; using System.Drawing; using System.Drawing.Drawing2D; using System.Drawing.Imaging; using System.Runtime.InteropServices;
public static class Art {
  static double Hash(int x, int y, int s) { unchecked { uint h = (uint)(x * 374761393 + y * 668265263 + s * 982451653); h = (h ^ (h >> 13)) * 1274126177; return ((h ^ (h >> 16)) & 0xFFFFFF) / 16777215.0; } }
  static double Smooth(double t) { return t * t * (3 - 2 * t); }
  static double Noise(double x, double y, int s) {
    int i = (int)Math.Floor(x), j = (int)Math.Floor(y); double u = Smooth(x - i), v = Smooth(y - j);
    double a = Hash(i, j, s) + (Hash(i + 1, j, s) - Hash(i, j, s)) * u, b = Hash(i, j + 1, s) + (Hash(i + 1, j + 1, s) - Hash(i, j + 1, s)) * u; return a + (b - a) * v; }
  static double Cloud(double x, double y, int s) { double r = 0, k = 0.5; for (int o = 0; o < 6; o++) { r += k * Noise(x, y, s + o); x = x * 2.03 + 7; y = y * 2.03 + 3; k *= 0.5; } return r; }
  static double Clamp(double v) { return v < 0 ? 0 : v > 1 ? 1 : v; }
  static double[] Mix(double[] a, double[] b, double t) { t = Clamp(t); return new[] { a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t }; }
  static double[] C(int rgb) { return new[] { ((rgb >> 16) & 255) / 255.0, ((rgb >> 8) & 255) / 255.0, (rgb & 255) / 255.0 }; }
  static void Add(double[] c, double[] l, double k) { for (int i = 0; i < 3; i++) c[i] += l[i] * k; }
  delegate double[] Pixel(int x, int y);
  static void Render(string file, int w, int h, Pixel p, int quality) {
    var b = new Bitmap(w, h, PixelFormat.Format24bppRgb); var d = b.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.WriteOnly, b.PixelFormat); var row = new byte[d.Stride];
    for (int y = 0; y < h; y++) { for (int x = 0; x < w; x++) { var c = p(x, y); double n = (Hash(x, y, 99) - 0.5) / 255; for (int i = 0; i < 3; i++) row[x * 3 + 2 - i] = (byte)(Clamp(c[i] + n) * 255 + 0.5); } Marshal.Copy(row, 0, d.Scan0 + y * d.Stride, row.Length); }
    b.UnlockBits(d);
    if (quality == 0) b.Save(file, ImageFormat.Png);
    else { var e = new EncoderParameters(1); e.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, (long)quality); foreach (var c in ImageCodecInfo.GetImageEncoders()) if (c.MimeType == "image/jpeg") b.Save(file, c, e); }
  }
  // Deep space with a planet that is lit from the lower right
  public static void Space(string file) {
    int n = 1040;
    Render(file, n, n, (x, y) => {
      double u = x / (double)n, v = y / (double)n; var c = C(0x05070F);
      double cloud = Cloud(u * 3.2 + 1, v * 3.2, 5), cloud2 = Cloud(u * 2.4 + 9, v * 2.4 + 4, 21);
      Add(c, C(0x3A2A86), Math.Pow(Clamp((cloud - 0.38) * 2.4), 2) * 0.9); Add(c, C(0xB0405A), Math.Pow(Clamp((cloud2 - 0.46) * 2.6), 2) * 0.55); Add(c, C(0x0E6C8C), Math.Pow(Clamp((cloud - cloud2) * 2.2), 2) * 0.6);
      double star = Hash(x / 2, y / 2, 7); if (star > 0.9988) Add(c, C(0xDCE8FF), 0.25 + 0.75 * Hash(x / 2, y / 2, 8));
      double cx = 0.5, cy = 0.5, r = 0.205, dx = (u - cx) / r, dy = (v - cy) / r, q = dx * dx + dy * dy;
      if (q < 1) { double z = Math.Sqrt(1 - q), light = Clamp((dx * 0.55 + dy * 0.45 + z * 0.35) / 0.79), bands = Cloud(dx * 0.7 + 3, dy * 5.5 + Cloud(dx * 2, dy * 2, 60) * 1.2, 40);
        var g = Mix(C(0x10243C), C(0x3E7FA8), bands * 1.5 - 0.3); var s = new double[3]; double shade = 0.06 + 0.62 * Math.Pow(light, 1.3); for (int i = 0; i < 3; i++) s[i] = g[i] * shade; Add(s, C(0x6CC8FF), Math.Pow(1 - z, 3.2) * (0.10 + 0.8 * light)); double edge = Clamp((1 - Math.Sqrt(q)) * r * n); return Mix(c, s, edge); }
      double far = Math.Sqrt(q) - 1, side = Clamp((dx * 0.55 + dy * 0.45) / Math.Sqrt(q) + 0.35); Add(c, C(0x4AA8E8), Math.Exp(-far * 9) * 0.5 * side); return c;
    }, 88);
  }
  // Sunset over a grid
  public static void Sunset(string file) {
    int w = 1280, h = 760; double hor = 0.60;
    Render(file, w, h, (x, y) => {
      double u = (x + 0.5) / w, v = (y + 0.5) / h, a = w / (double)h; double[] c;
      if (v < hor) {
        double t = v / hor; c = t < 0.55 ? Mix(C(0x0B0524), C(0x3B0F63), t / 0.55) : Mix(C(0x3B0F63), C(0xE8367F), (t - 0.55) / 0.45);
        if (t < 0.6 && Hash(x / 2, y / 2, 3) > 0.9985) Add(c, C(0xFFFFFF), (0.6 - t) * Hash(x, y, 4) * 1.6);
        double sx = (u - 0.5) * a, sy = v - 0.40, r = 0.235, d = Math.Sqrt(sx * sx + sy * sy); Add(c, C(0xFF5A8A), Math.Exp(-Math.Max(0, d - r) * 9) * 0.32);
        if (d < r + 0.002) { double k = (sy + r) / (2 * r); var s = Mix(C(0xFFE066), C(0xFF2E88), k * 1.15); double stripe = (k - 0.45) / 0.55; bool gap = stripe > 0 && ((stripe * 7) % 1.0) < 0.16 + stripe * 0.34; if (!gap) c = Mix(c, s, Clamp((r - d) * h + 0.5)); }
        double ridge = hor - 0.015 - 0.17 * Math.Pow(Math.Abs(u - 0.5) * 2, 1.6) * (0.35 + Cloud(u * 7 + 2, 0.5, 70)) ;
        if (v > ridge) { c = Mix(C(0x2A0A4A), C(0x12042A), (v - ridge) * 12); Add(c, C(0xFF4FA0), Math.Exp(-(v - ridge) * h / 1.6) * 0.8); }
      } else {
        double z = 0.085 / (v - hor + 0.004), gx = (u - 0.5) * a * z * 7.5, gz = z * 3.2; c = Mix(C(0x3A0B52), C(0x0A0318), (v - hor) / (1 - hor) * 1.3);
        double wx = 0.011 * z * 7.5 / 10 + 0.006, fx = Math.Abs(gx - Math.Round(gx)), fz = Math.Abs(gz - Math.Round(gz)), wz = z * z * 3.2 / 0.085 / h * 1.1; double fade = Clamp(1.25 - z / 9);
        double lx = Math.Exp(-Math.Pow(fx / (z * 7.5 / h * 1.3), 2)), lz = Math.Exp(-Math.Pow(fz / wz, 2)); double line = Math.Max(lx, lz) * fade; Add(c, C(0x28D8FF), line * 0.75); Add(c, C(0xFF3FA8), Math.Exp(-(v - hor) * 34) * 0.75);
      }
      return c;
    }, 90);
  }
  // Brushed dark metal, worn at the edges
  public static void Metal(string file) {
    int w = 1200, h = 760;
    Render(file, w, h, (x, y) => {
      double u = x / (double)w, v = y / (double)h, brush = Noise(x * 0.012, y * 1.3, 11) * 0.6 + Noise(x * 0.05, y * 2.1, 12) * 0.4, dirt = Cloud(u * 5, v * 4, 31);
      var c = Mix(C(0x23282A), C(0x3A4142), 0.25 + 0.5 * brush); double light = 1.12 - 0.42 * v - 0.55 * Math.Pow(Math.Abs(u - 0.42), 1.7); for (int i = 0; i < 3; i++) c[i] *= light;
      Add(c, C(0x5A3A1C), Math.Pow(Clamp((dirt - 0.52) * 3), 2) * 0.35); if (Hash(x / 9, y, 17) > 0.9985) Add(c, C(0xFFFFFF), 0.06); return c;
    }, 88);
  }
  // Carbon fibre, repeats without a seam
  public static void Carbon(string file) {
    int n = 16; Render(file, n, n, (x, y) => {
      bool even = ((x / 8) + (y / 8)) % 2 == 0; double k = even ? Math.Sin((x % 8 + 0.5) / 8 * Math.PI) : Math.Sin((y % 8 + 0.5) / 8 * Math.PI), g = (even ? 0.055 : 0.035) + k * (even ? 0.075 : 0.045); return new[] { g, g * 1.02, g * 1.08 };
    }, 0);
  }
}
'@
[Art]::Space("$PSScriptRoot\space.jpg"); [Art]::Sunset("$PSScriptRoot\sunset.jpg"); [Art]::Metal("$PSScriptRoot\metal.jpg"); [Art]::Carbon("$PSScriptRoot\carbon.png")
# The five small icons of "Zeb Classic", the same drawings as in DeskMeter.pb, 20 x 20 units at four times the size
function Save-Icon($name, $draw) {
    $b = New-Object Drawing.Bitmap 80, 80; $g = [Drawing.Graphics]::FromImage($b); $g.SmoothingMode = 'AntiAlias'; $g.ScaleTransform(4, 4)
    function Box($x, $y, $w, $h, $c) { $q = New-Object Drawing.SolidBrush ([Drawing.ColorTranslator]::FromHtml($c)); $g.FillRectangle($q, [float]$x, [float]$y, [float]$w, [float]$h) }
    function Disc($x, $y, $r, $c) { $q = New-Object Drawing.SolidBrush ([Drawing.ColorTranslator]::FromHtml($c)); $g.FillEllipse($q, [float]($x - $r), [float]($y - $r), [float](2 * $r), [float](2 * $r)) }
    function Path($points, $c, $w) { $p = New-Object Drawing.Pen ([Drawing.ColorTranslator]::FromHtml($c)), ([float]$w); $g.DrawLines($p, [Drawing.PointF[]]@(for ($i = 0; $i -lt $points.Count; $i += 2) { New-Object Drawing.PointF $points[$i], $points[$i + 1] })) }
    & $draw; $g.Dispose(); $b.Save("$PSScriptRoot\$name.png", [Drawing.Imaging.ImageFormat]::Png); $b.Dispose()
}
Add-Type -AssemblyName System.Drawing
Save-Icon 'cpu' { 0..3 | ForEach-Object { $k = 5 + $_ * 3.4; Path @($k, 0, $k, 20) '#B0B0B0' 1.2; Path @(0, $k, 20, $k) '#B0B0B0' 1.2 }; Box 2.5 2.5 15 15 '#3A7A3A'; Box 5.5 5.5 9 9 '#D8D8D8' }
Save-Icon 'gpu' { Box 0 4 20 11 '#3A8A3A'; Path @(0.75, 2, 0.75, 18) '#C8C8C8' 1.5; Box 4 15 10 2.5 '#E0C040'; 6.5, 14.5 | ForEach-Object { Disc $_ 9.5 3.8 '#202020'; Disc $_ 9.5 1.4 '#C0C0C0' } }
Save-Icon 'net' { 0, 7 | ForEach-Object { Box (7 - $_) $_ 13 9 '#D8D8D8'; Box (8 - $_) (1 + $_) 11 7 '#3080E0'; Box (11 - $_) (9 + $_) 5 2.4 '#B0B0B0' } }
Save-Icon 'drives' { Box 2 0 16 20 '#C0C0C0'; Disc 10 8 6.2 '#A0D8F0'; Disc 10 8 1.6 '#606060'; Path @(5, 16.5, 9, 10) '#404040' 1.5 }
Save-Icon 'list' { Box 0 1 20 14 '#D0D0D0'; Box 1.5 2.5 17 11 '#FFFFFF'; Path @(2.5, 11, 7, 6, 10.5, 9.5, 17, 4) '#2070D0' 1.8; Box 6 16.5 8 2 '#B0B0B0' }
Get-ChildItem $PSScriptRoot | Select-Object Name, Length
