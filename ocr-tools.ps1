# Companion local hardware routing, window calibration, JPG/PNG export, watermark cleaner, overlap detector, inline figure cropping & rich Text+Image PDF writer

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient -ErrorAction SilentlyContinue
Add-Type -AssemblyName UIAutomationTypes -ErrorAction SilentlyContinue

Add-Type -ReferencedAssemblies System.Drawing @"
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;

public static class MlpPillCaptureGuard {
    public const uint WDA_NONE = 0x00;
    public const uint WDA_EXCLUDEFROMCAPTURE = 0x11;

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool SetWindowDisplayAffinity(IntPtr hWnd, uint dwAffinity);

    public static bool ExcludeFromCapture(IntPtr hWnd) {
        if (hWnd == IntPtr.Zero) return false;
        try {
            return SetWindowDisplayAffinity(hWnd, WDA_EXCLUDEFROMCAPTURE);
        } catch {
            return false;
        }
    }
}

public static class MlpBitmapTools {
    // Fast safe Marshal.Copy pixel pass: pushes light watermarks (e.g. RUN TUTORIALS) to white
    // and sharpens mid-dark printed text strokes so Windows.Media.Ocr reads small PDF fonts cleanly.
    public static Bitmap CleanForOcr(Bitmap src, int watermarkWhiteLum = 196, int blackAnchorLum = 100) {
        if (src == null) throw new ArgumentNullException("src");
        int w = src.Width;
        int h = src.Height;
        Bitmap dst = new Bitmap(w, h, PixelFormat.Format24bppRgb);
        using (Graphics g = Graphics.FromImage(dst)) {
            g.Clear(Color.White);
            g.DrawImage(src, 0, 0, w, h);
        }

        Rectangle rect = new Rectangle(0, 0, w, h);
        BitmapData bd = dst.LockBits(rect, ImageLockMode.ReadWrite, PixelFormat.Format24bppRgb);
        try {
            int stride = bd.Stride;
            int totalBytes = Math.Abs(stride) * h;
            byte[] buf = new byte[totalBytes];
            Marshal.Copy(bd.Scan0, buf, 0, totalBytes);

            double span = Math.Max(20.0, (double)(watermarkWhiteLum - blackAnchorLum));
            for (int y = 0; y < h; y++) {
                int row = y * stride;
                for (int x = 0; x < w; x++) {
                    int idx = row + (x * 3);
                    int b = buf[idx];
                    int gr = buf[idx + 1];
                    int r = buf[idx + 2];
                    int lum = (299 * r + 587 * gr + 114 * b) / 1000;
                    // Also treat very low-saturation bright/pastel tints (light gray/cyan watermarks) as background
                    int maxC = Math.Max(r, Math.Max(gr, b));
                    int minC = Math.Min(r, Math.Min(gr, b));
                    int sat = maxC - minC;

                    byte outV;
                    if (lum >= watermarkWhiteLum || (lum >= 172 && sat <= 24)) {
                        outV = 255;
                    } else if (lum <= blackAnchorLum) {
                        outV = 0;
                    } else {
                        double t = (lum - blackAnchorLum) / span;
                        // Mild S-curve pushes dark text crisp black and mid-faint watermark noise toward white
                        double curved = t < 0.5 ? (1.8 * t * t) : (1.0 - (1.8 * (1.0 - t) * (1.0 - t)));
                        int v = (int)Math.Round(Math.Max(0.0, Math.Min(255.0, curved * 255.0)));
                        outV = (byte)v;
                    }
                    buf[idx] = outV;
                    buf[idx + 1] = outV;
                    buf[idx + 2] = outV;
                }
            }
            Marshal.Copy(buf, 0, bd.Scan0, totalBytes);
        } finally {
            dst.UnlockBits(bd);
        }
        return dst;
    }

    // Detects vertical pixel overlap between bottom of prev and top of curr (e.g. Page Down scroll overlap).
    // Returns 0 when frames represent distinct pages / full-page flip.
    public static int FindVerticalOverlapPx(Bitmap prev, Bitmap curr) {
        if (prev == null || curr == null) return 0;
        int w = Math.Min(prev.Width, curr.Width);
        int h = Math.Min(prev.Height, curr.Height);
        if (w < 80 || h < 120) return 0;

        int sampleCols = 64;
        int[] xs = new int[sampleCols];
        int startX = (int)(w * 0.06);
        int endX = (int)(w * 0.88); // skip right scrollbar area
        int usableW = Math.Max(1, endX - startX);
        for (int i = 0; i < sampleCols; i++) {
            xs[i] = startX + (int)((i / (double)(sampleCols - 1)) * (usableW - 1));
        }

        byte[] pPrev = ExtractLumaGrid(prev, xs, prev.Height);
        byte[] pCurr = ExtractLumaGrid(curr, xs, curr.Height);
        int pH = prev.Height;
        int cH = curr.Height;

        int minOverlap = Math.Max(28, (int)(h * 0.04));
        int maxOverlap = Math.Min(pH - 16, Math.Min(cH - 16, (int)(h * 0.58)));
        int bandRows = Math.Min(80, maxOverlap);

        int bestOverlap = 0;
        double bestErr = 999.0;

        // Coarse step 2px, then fine +-2px around best candidate
        for (int ov = minOverlap; ov <= maxOverlap; ov += 2) {
            int testRows = Math.Min(ov, bandRows);
            int pStart = pH - ov;
            int nonWhiteSamples = 0;
            long errSum = 0;
            long inkErrSum = 0;
            int strideRow = Math.Max(1, testRows / 24);
            int testedRows = 0;
            for (int r = 0; r < testRows; r += strideRow) {
                int prOff = (pStart + r) * sampleCols;
                int crOff = r * sampleCols;
                for (int c = 0; c < sampleCols; c++) {
                    int lv1 = pPrev[prOff + c];
                    int lv2 = pCurr[crOff + c];
                    int diff = Math.Abs(lv1 - lv2);
                    if (lv1 < 225 || lv2 < 225) {
                        nonWhiteSamples++;
                        inkErrSum += diff;
                    }
                    errSum += diff;
                }
                testedRows++;
            }
            // Require meaningful ink pixels AND matching ink (prevents false crops on shared light slide gradients)
            if (nonWhiteSamples < Math.Max(20, testedRows * 2)) continue;
            double inkAvgErr = inkErrSum / (double)nonWhiteSamples;
            if (inkAvgErr > 20.0) continue;
            double avgErr = errSum / (double)(testedRows * sampleCols);
            if (avgErr < bestErr) {
                bestErr = avgErr;
                bestOverlap = ov;
            }
        }

        if (bestOverlap == 0 || bestErr > 10.5) return 0;

        // Refine +-2px around bestOverlap
        int refineFrom = Math.Max(minOverlap, bestOverlap - 2);
        int refineTo = Math.Min(maxOverlap, bestOverlap + 2);
        for (int ov = refineFrom; ov <= refineTo; ov++) {
            int testRows = Math.Min(ov, bandRows);
            int pStart = pH - ov;
            long errSum = 0;
            long inkErrSum = 0;
            int inkSamples = 0;
            int tested = 0;
            for (int r = 0; r < testRows; r++) {
                int prOff = (pStart + r) * sampleCols;
                int crOff = r * sampleCols;
                for (int c = 0; c < sampleCols; c++) {
                    int lv1 = pPrev[prOff + c];
                    int lv2 = pCurr[crOff + c];
                    int diff = Math.Abs(lv1 - lv2);
                    if (lv1 < 225 || lv2 < 225) {
                        inkSamples++;
                        inkErrSum += diff;
                    }
                    errSum += diff;
                }
                tested++;
            }
            if (inkSamples < Math.Max(20, tested * 2)) continue;
            if ((inkErrSum / (double)inkSamples) > 20.0) continue;
            double avgErr = errSum / (double)(Math.Max(1, tested) * sampleCols);
            if (avgErr < bestErr) {
                bestErr = avgErr;
                bestOverlap = ov;
            }
        }
        return bestErr <= 11.0 ? bestOverlap : 0;
    }

    private static byte[] ExtractLumaGrid(Bitmap bmp, int[] xs, int rows) {
        int cols = xs.Length;
        byte[] outArr = new byte[rows * cols];
        Bitmap tmp = bmp.PixelFormat == PixelFormat.Format24bppRgb ? bmp : null;
        Bitmap owned = null;
        if (tmp == null) {
            owned = new Bitmap(bmp.Width, bmp.Height, PixelFormat.Format24bppRgb);
            using (Graphics g = Graphics.FromImage(owned)) {
                g.Clear(Color.White);
                g.DrawImage(bmp, 0, 0, bmp.Width, bmp.Height);
            }
            tmp = owned;
        }
        try {
            BitmapData bd = tmp.LockBits(new Rectangle(0, 0, tmp.Width, tmp.Height), ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
            try {
                int stride = bd.Stride;
                byte[] buf = new byte[Math.Abs(stride) * rows];
                Marshal.Copy(bd.Scan0, buf, 0, buf.Length);
                for (int y = 0; y < rows; y++) {
                    int rowOff = y * stride;
                    int dstOff = y * cols;
                    for (int c = 0; c < cols; c++) {
                        int idx = rowOff + xs[c] * 3;
                        outArr[dstOff + c] = (byte)((299 * buf[idx + 2] + 587 * buf[idx + 1] + 114 * buf[idx]) / 1000);
                    }
                }
            } finally {
                tmp.UnlockBits(bd);
            }
        } finally {
            if (owned != null) owned.Dispose();
        }
        return outArr;
    }

    // Detects non-text diagram / circuit / K-map / geometry figure bounding boxes by masking out
    // recognized OCR words and grouping remaining contiguous dark/colored ink blocks.
    public static Rectangle[] DetectFigureRegions(Bitmap src, int[] wordX, int[] wordY, int[] wordW, int[] wordH) {
        if (src == null) return new Rectangle[0];
        int w = src.Width;
        int h = src.Height;
        if (w < 120 || h < 120) return new Rectangle[0];

        Bitmap rgb = new Bitmap(w, h, PixelFormat.Format24bppRgb);
        try {
            using (Graphics g = Graphics.FromImage(rgb)) {
                g.Clear(Color.White);
                g.DrawImage(src, 0, 0, w, h);
                if (wordX != null && wordY != null && wordW != null && wordH != null) {
                    int n = Math.Min(wordX.Length, Math.Min(wordY.Length, Math.Min(wordW.Length, wordH.Length)));
                    for (int i = 0; i < n; i++) {
                        int pad = 5;
                        g.FillRectangle(Brushes.White, wordX[i] - pad, wordY[i] - pad, wordW[i] + pad * 2, wordH[i] + pad * 2);
                    }
                }
            }

            const int cell = 12;
            int gw = (w + cell - 1) / cell;
            int gh = (h + cell - 1) / cell;
            bool[] active = new bool[gw * gh];

            BitmapData bd = rgb.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
            try {
                int stride = bd.Stride;
                byte[] buf = new byte[Math.Abs(stride) * h];
                Marshal.Copy(bd.Scan0, buf, 0, buf.Length);
                int[] counts = new int[gw * gh];
                for (int y = 0; y < h; y++) {
                    int row = y * stride;
                    int gy = y / cell;
                    for (int x = 0; x < w; x++) {
                        int idx = row + x * 3;
                        int b = buf[idx], gr = buf[idx + 1], r = buf[idx + 2];
                        int lum = (299 * r + 587 * gr + 114 * b) / 1000;
                        int sat = Math.Max(r, Math.Max(gr, b)) - Math.Min(r, Math.Min(gr, b));
                        // Ignore white/light-gray watermark pixels; keep dark strokes or distinct colored shapes
                        if (lum < 150 || (lum < 215 && sat > 40)) {
                            counts[gy * gw + (x / cell)]++;
                        }
                    }
                }
                for (int i = 0; i < counts.Length; i++) {
                    if (counts[i] >= 10) active[i] = true;
                }
            } finally {
                rgb.UnlockBits(bd);
            }

            bool[] visited = new bool[gw * gh];
            var found = new List<Rectangle>();
            var q = new Queue<int>();
            int pageArea = w * h;

            for (int gy = 0; gy < gh; gy++) {
                for (int gx = 0; gx < gw; gx++) {
                    int start = gy * gw + gx;
                    if (!active[start] || visited[start]) continue;
                    visited[start] = true;
                    q.Enqueue(start);
                    int minGx = gx, maxGx = gx, minGy = gy, maxGy = gy;
                    int cells = 0;

                    while (q.Count > 0) {
                        int cur = q.Dequeue();
                        int cx = cur % gw;
                        int cy = cur / gw;
                        cells++;
                        if (cx < minGx) minGx = cx;
                        if (cx > maxGx) maxGx = cx;
                        if (cy < minGy) minGy = cy;
                        if (cy > maxGy) maxGy = cy;

                        // 2-cell bridge links dashed/broken geometry lines & axis ticks smoothly
                        for (int dy = -2; dy <= 2; dy++) {
                            int ny = cy + dy;
                            if (ny < 0 || ny >= gh) continue;
                            for (int dx = -2; dx <= 2; dx++) {
                                int nx = cx + dx;
                                if (nx < 0 || nx >= gw) continue;
                                int ni = ny * gw + nx;
                                if (active[ni] && !visited[ni]) {
                                    visited[ni] = true;
                                    q.Enqueue(ni);
                                }
                            }
                        }
                    }

                    int bx = Math.Max(0, minGx * cell - 8);
                    int by = Math.Max(0, minGy * cell - 8);
                    int br = Math.Min(w, (maxGx + 1) * cell + 8);
                    int bb = Math.Min(h, (maxGy + 1) * cell + 8);
                    int bw = br - bx;
                    int bh = bb - by;
                    int area = bw * bh;

                    // Keep legitimate figures/circuits/tables; skip tiny dots, thin horizontal divider rules & full-page borders
                    if (bw >= 76 && bh >= 48 && cells >= 8 && area < (int)(pageArea * 0.85)) {
                        double aspect = bw / (double)bh;
                        if (aspect <= 10.0 && aspect >= 0.12) {
                            found.Add(new Rectangle(bx, by, bw, bh));
                        }
                    }
                }
            }

            found.Sort((a, b) => a.Y != b.Y ? a.Y.CompareTo(b.Y) : a.X.CompareTo(b.X));
            return found.ToArray();
        } finally {
            rgb.Dispose();
        }
    }
}

public static class MlpTextPdfWriter {
    private static readonly Regex FigTokenRegex = new Regex(@"^\[\[FIGURE:([^|\]]+)(?:\|([^\]]*))?\]\]$", RegexOptions.Compiled);

    private static string EscapePdfWinAnsi(string s) {
        if (string.IsNullOrEmpty(s)) return "";
        var sb = new StringBuilder(s.Length);
        foreach (char ch in s) {
            if (ch == '\\') sb.Append("\\\\");
            else if (ch == '(') sb.Append("\\(");
            else if (ch == ')') sb.Append("\\)");
            else if (ch >= 32 && ch <= 126) sb.Append(ch);
            else if (ch >= 160 && ch <= 255) sb.Append("\\" + Convert.ToString((int)ch, 8).PadLeft(3, '0'));
            else sb.Append(' ');
        }
        return sb.ToString();
    }

    private static byte[] EncodeImageAsJpeg(string path, out int imgW, out int imgH) {
        using (var src = Image.FromFile(path)) {
            imgW = src.Width;
            imgH = src.Height;
            using (var flat = new Bitmap(imgW, imgH, PixelFormat.Format24bppRgb)) {
                using (var g = Graphics.FromImage(flat)) {
                    g.Clear(Color.White);
                    g.DrawImage(src, 0, 0, imgW, imgH);
                }
                ImageCodecInfo jpgCodec = null;
                foreach (var c in ImageCodecInfo.GetImageEncoders()) {
                    if (string.Equals(c.MimeType, "image/jpeg", StringComparison.OrdinalIgnoreCase)) {
                        jpgCodec = c;
                        break;
                    }
                }
                using (var ms = new MemoryStream()) {
                    if (jpgCodec != null) {
                        using (var ep = new EncoderParameters(1)) {
                            ep.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, 90L);
                            flat.Save(ms, jpgCodec, ep);
                        }
                    } else {
                        flat.Save(ms, ImageFormat.Jpeg);
                    }
                    return ms.ToArray();
                }
            }
        }
    }

    private sealed class PdfBlock {
        public bool IsImage;
        public bool IsHeading;
        public string Text;
        public string ImagePath;
        public string Caption;
    }

    public static void WriteTextPdf(string outputPath, string text, string title = "MLPocr Exported Text") {
        if (string.IsNullOrWhiteSpace(text)) throw new ArgumentException("No text provided for PDF export.");
        var objs = new List<byte[]>();
        Action<byte[]> addObj = (b) => objs.Add(b);
        Func<string, byte[]> ascii = (s) => Encoding.ASCII.GetBytes(s);

        addObj(null); // 1 Catalog
        addObj(null); // 2 Pages
        addObj(ascii("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>")); // 3
        addObj(ascii("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>")); // 4

        const int pageW = 595;
        const int pageH = 842;
        const double marginX = 48.0;
        const double maxContentW = pageW - (marginX * 2.0);
        const double topY = 786.0;
        const double bottomY = 54.0;
        const double fontSize = 10.5;
        const double lineHeight = 14.5;
        const int maxCharsPerLine = 86;

        var blocks = new List<PdfBlock>();
        string[] rawParas = text.Replace("\r\n", "\n").Replace("\r", "\n").Split('\n');
        foreach (string rawLine in rawParas) {
            string trimmedEnd = rawLine.TrimEnd();
            string trimmed = trimmedEnd.Trim();
            Match fm = FigTokenRegex.Match(trimmed);
            if (fm.Success) {
                string figPath = fm.Groups[1].Value.Trim();
                string caption = fm.Groups[2].Success ? fm.Groups[2].Value.Trim() : "";
                if (File.Exists(figPath)) {
                    blocks.Add(new PdfBlock { IsImage = true, ImagePath = figPath, Caption = caption });
                    continue;
                }
            }
            if (string.IsNullOrWhiteSpace(trimmedEnd)) {
                blocks.Add(new PdfBlock { Text = "" });
                continue;
            }
            bool isHeading = (trimmedEnd.StartsWith("=====") && trimmedEnd.EndsWith("=====")) || trimmedEnd.StartsWith("# ");
            string work = trimmedEnd;
            while (work.Length > maxCharsPerLine) {
                int splitAt = work.LastIndexOf(' ', maxCharsPerLine);
                if (splitAt <= 24) splitAt = maxCharsPerLine;
                blocks.Add(new PdfBlock { Text = work.Substring(0, splitAt).TrimEnd(), IsHeading = isHeading });
                work = work.Substring(splitAt).TrimStart();
                isHeading = false;
            }
            blocks.Add(new PdfBlock { Text = work, IsHeading = isHeading });
        }

        var pageStreams = new List<StringBuilder>();
        var pageImgMaps = new List<List<Tuple<string, int>>>();
        int imgCounter = 0;

        StringBuilder curSb = new StringBuilder();
        var curImgs = new List<Tuple<string, int>>();
        pageStreams.Add(curSb);
        pageImgMaps.Add(curImgs);
        double curY = topY;

        Action startNewPage = () => {
            curSb = new StringBuilder();
            curImgs = new List<Tuple<string, int>>();
            pageStreams.Add(curSb);
            pageImgMaps.Add(curImgs);
            curY = topY;
        };

        foreach (var blk in blocks) {
            if (blk.IsImage) {
                int iw, ih;
                byte[] jpg;
                try {
                    jpg = EncodeImageAsJpeg(blk.ImagePath, out iw, out ih);
                } catch {
                    continue;
                }
                double maxImgW = maxContentW * 0.92;
                double maxImgH = 340.0;
                double scale = Math.Min(1.0, Math.Min(maxImgW / Math.Max(1.0, (double)iw), maxImgH / Math.Max(1.0, (double)ih)));
                // Also scale up tiny crops slightly only up to 1.0x native for crisp look
                double drawW = Math.Max(40.0, iw * scale);
                double drawH = Math.Max(28.0, ih * scale);
                double extraCaption = string.IsNullOrWhiteSpace(blk.Caption) ? 10.0 : 22.0;

                if (curY - drawH - extraCaption < bottomY && curY < topY - 10.0) {
                    startNewPage();
                }

                imgCounter++;
                string imName = "Im" + imgCounter.ToString(CultureInfo.InvariantCulture);
                int imgObjId = objs.Count + 1;
                using (var ims = new MemoryStream()) {
                    byte[] ihdr = ascii(string.Format(CultureInfo.InvariantCulture,
                        "<< /Type /XObject /Subtype /Image /Width {0} /Height {1} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length {2} >>\nstream\n",
                        iw, ih, jpg.Length));
                    ims.Write(ihdr, 0, ihdr.Length);
                    ims.Write(jpg, 0, jpg.Length);
                    byte[] iftr = ascii("\nendstream");
                    ims.Write(iftr, 0, iftr.Length);
                    addObj(ims.ToArray());
                }
                curImgs.Add(Tuple.Create(imName, imgObjId));

                double drawX = marginX + Math.Max(0.0, (maxContentW - drawW) / 2.0);
                double drawY = curY - drawH;
                curSb.AppendFormat(CultureInfo.InvariantCulture, "0.86 0.89 0.94 RG 0.5 w {0:F1} {1:F1} {2:F1} {3:F1} re S\n", drawX - 2.0, drawY - 2.0, drawW + 4.0, drawH + 4.0);
                curSb.AppendFormat(CultureInfo.InvariantCulture, "q {0:F2} 0 0 {1:F2} {2:F2} {3:F2} cm /{4} Do Q\n", drawW, drawH, drawX, drawY, imName);
                curY = drawY - 8.0;
                if (!string.IsNullOrWhiteSpace(blk.Caption)) {
                    curSb.Append("BT\n/F1 8.5 Tf 0.40 0.45 0.54 rg ");
                    curSb.AppendFormat(CultureInfo.InvariantCulture, "1 0 0 1 {0:F1} {1:F1} Tm ({2}) Tj\nET\n", drawX, curY - 4.0, EscapePdfWinAnsi(blk.Caption));
                    curY -= 14.0;
                }
                curY -= 6.0;
            } else {
                if (curY - lineHeight < bottomY) {
                    startNewPage();
                }
                if (!string.IsNullOrEmpty(blk.Text)) {
                    string safe = EscapePdfWinAnsi(blk.Text);
                    curSb.Append("BT\n0.08 0.10 0.14 rg ");
                    if (blk.IsHeading) {
                        curSb.AppendFormat(CultureInfo.InvariantCulture, "/F2 {0:F1} Tf 1 0 0 1 {1:F1} {2:F1} Tm ({3}) Tj\nET\n", fontSize + 1.0, marginX, curY, safe);
                    } else {
                        curSb.AppendFormat(CultureInfo.InvariantCulture, "/F1 {0:F1} Tf 1 0 0 1 {1:F1} {2:F1} Tm ({3}) Tj\nET\n", fontSize, marginX, curY, safe);
                    }
                }
                curY -= lineHeight;
            }
        }

        int totalPages = pageStreams.Count;
        var pageObjIds = new List<int>();
        string hdrLeft = EscapePdfWinAnsi(string.IsNullOrWhiteSpace(title) ? "MLPocr Extracted Document" : title);

        for (int p = 0; p < totalPages; p++) {
            var fullSb = new StringBuilder();
            string hdrRight = string.Format(CultureInfo.InvariantCulture, "Page {0} of {1}", p + 1, totalPages);
            fullSb.Append("BT\n/F2 8.5 Tf 0.42 0.46 0.55 rg ");
            fullSb.AppendFormat(CultureInfo.InvariantCulture, "1 0 0 1 {0:F1} {1:F1} Tm ({2}) Tj ", marginX, 810.0, hdrLeft);
            fullSb.AppendFormat(CultureInfo.InvariantCulture, "1 0 0 1 {0:F1} {1:F1} Tm ({2}) Tj\nET\n", pageW - marginX - 58.0, 810.0, hdrRight);
            fullSb.AppendFormat(CultureInfo.InvariantCulture, "0.86 0.89 0.94 RG 0.6 w {0:F1} 802 m {1:F1} 802 l S\n", marginX, pageW - marginX);
            fullSb.Append(pageStreams[p].ToString());

            byte[] contentBytes = ascii(fullSb.ToString());
            int contentObjId = objs.Count + 1;
            using (var cs = new MemoryStream()) {
                byte[] hdr = ascii(string.Format(CultureInfo.InvariantCulture, "<< /Length {0} >>\nstream\n", contentBytes.Length));
                cs.Write(hdr, 0, hdr.Length);
                cs.Write(contentBytes, 0, contentBytes.Length);
                byte[] ftr = ascii("\nendstream");
                cs.Write(ftr, 0, ftr.Length);
                addObj(cs.ToArray());
            }

            var xobjRes = new StringBuilder();
            if (pageImgMaps[p].Count > 0) {
                xobjRes.Append(" /XObject << ");
                foreach (var im in pageImgMaps[p]) {
                    xobjRes.AppendFormat(CultureInfo.InvariantCulture, "/{0} {1} 0 R ", im.Item1, im.Item2);
                }
                xobjRes.Append(">>");
            }

            int pageObjId = objs.Count + 1;
            addObj(ascii(string.Format(CultureInfo.InvariantCulture,
                "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {0} {1}] /Resources << /Font << /F1 3 0 R /F2 4 0 R >>{2} >> /Contents {3} 0 R >>",
                pageW, pageH, xobjRes.ToString(), contentObjId)));
            pageObjIds.Add(pageObjId);
        }

        objs[0] = ascii("<< /Type /Catalog /Pages 2 0 R >>");
        var kids = new StringBuilder();
        foreach (int id in pageObjIds) kids.Append(id).Append(" 0 R ");
        objs[1] = ascii(string.Format(CultureInfo.InvariantCulture, "<< /Type /Pages /Kids [{0}] /Count {1} >>", kids.ToString().Trim(), pageObjIds.Count));

        using (var fs = new FileStream(outputPath, FileMode.Create, FileAccess.Write, FileShare.None)) {
            byte[] header = new byte[] { (byte)'%', (byte)'P', (byte)'D', (byte)'F', (byte)'-', (byte)'1', (byte)'.', (byte)'4', (byte)'\n' };
            fs.Write(header, 0, header.Length);

            var offsets = new long[objs.Count + 1];
            for (int i = 0; i < objs.Count; i++) {
                offsets[i + 1] = fs.Position;
                byte[] prefix = ascii((i + 1).ToString(CultureInfo.InvariantCulture) + " 0 obj\n");
                fs.Write(prefix, 0, prefix.Length);
                fs.Write(objs[i], 0, objs[i].Length);
                byte[] suffix = ascii("\nendobj\n");
                fs.Write(suffix, 0, suffix.Length);
            }

            long xrefPos = fs.Position;
            byte[] xrefHdr = ascii(string.Format(CultureInfo.InvariantCulture, "xref\n0 {0}\n0000000000 65535 f \n", objs.Count + 1));
            fs.Write(xrefHdr, 0, xrefHdr.Length);
            for (int i = 1; i <= objs.Count; i++) {
                byte[] entry = ascii(string.Format(CultureInfo.InvariantCulture, "{0:D10} 00000 n \n", offsets[i]));
                fs.Write(entry, 0, entry.Length);
            }
            byte[] trailer = ascii(string.Format(CultureInfo.InvariantCulture, "trailer\n<< /Size {0} /Root 1 0 R >>\nstartxref\n{1}\n%%EOF\n", objs.Count + 1, xrefPos));
            fs.Write(trailer, 0, trailer.Length);
        }
    }
}
"@

function Export-EditedTextToPdf {
    param(
        [Parameter(Mandatory)][string]$Text,
        [Parameter(Mandatory)][string]$OutputPath,
        [string]$Title = "MLPocr Exported Text"
    )
    [MlpTextPdfWriter]::WriteTextPdf($OutputPath, $Text, $Title)
}

function Export-BitmapsToImages {
    param(
        [Parameter(Mandatory)][object[]]$Items,
        [Parameter(Mandatory)][string]$TargetDir,
        [ValidateSet("png", "jpg")][string]$Format = "png",
        [int]$JpegQuality = 92
    )
    if (-not (Test-Path $TargetDir)) { New-Item -ItemType Directory -Path $TargetDir -Force | Out-Null }
    $saved = New-Object System.Collections.Generic.List[string]
    $jpgCodec = if ($Format -eq "jpg") {
        [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq "image/jpeg" } | Select-Object -First 1
    } else { $null }

    for ($i = 0; $i -lt $Items.Count; $i++) {
        $entry = $Items[$i]
        $bmp = if ($entry -is [System.Drawing.Bitmap]) { $entry } else { $entry.Bitmap }
        $lbl = if ($entry -is [System.Drawing.Bitmap]) { "page" } else { [string]$entry.Label }
        if ($null -eq $bmp) { continue }
        $safe = ($lbl -replace "[^a-zA-Z0-9_-]", "_").Trim("_")
        if ([string]::IsNullOrEmpty($safe)) { $safe = "page" }
        if ($safe.Length -gt 48) { $safe = $safe.Substring(0, 48) }
        $ext = if ($Format -eq "jpg") { "jpg" } else { "png" }
        $outPath = Join-Path $TargetDir ("{0:D2}-{1}.{2}" -f ($i + 1), $safe, $ext)
        if ($Format -eq "jpg") {
            $flat = New-Object System.Drawing.Bitmap($bmp.Width, $bmp.Height, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
            $gf = [System.Drawing.Graphics]::FromImage($flat)
            try {
                $gf.Clear([System.Drawing.Color]::White)
                $gf.DrawImage($bmp, 0, 0, $bmp.Width, $bmp.Height)
                if ($jpgCodec) {
                    $ep = New-Object System.Drawing.Imaging.EncoderParameters(1)
                    $ep.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::Quality, [long]$JpegQuality)
                    try { $flat.Save($outPath, $jpgCodec, $ep) } finally { $ep.Dispose() }
                } else {
                    $flat.Save($outPath, [System.Drawing.Imaging.ImageFormat]::Jpeg)
                }
            } finally {
                $gf.Dispose()
                $flat.Dispose()
            }
        } else {
            $bmp.Save($outPath, [System.Drawing.Imaging.ImageFormat]::Png)
        }
        $saved.Add($outPath)
    }
    return ,([string[]]$saved.ToArray())
}

function ConvertTo-CleanOcrBitmap {
    param(
        [Parameter(Mandatory)][System.Drawing.Bitmap]$Bitmap,
        [int]$WatermarkWhiteLum = 196,
        [int]$BlackAnchorLum = 100
    )
    return [MlpBitmapTools]::CleanForOcr($Bitmap, $WatermarkWhiteLum, $BlackAnchorLum)
}

function Get-VerticalImageOverlapPx {
    param(
        [Parameter(Mandatory)][System.Drawing.Bitmap]$PreviousBitmap,
        [Parameter(Mandatory)][System.Drawing.Bitmap]$CurrentBitmap
    )
    return [MlpBitmapTools]::FindVerticalOverlapPx($PreviousBitmap, $CurrentBitmap)
}

function Crop-BitmapTopPx {
    param(
        [Parameter(Mandatory)][System.Drawing.Bitmap]$Bitmap,
        [int]$CropTopPx
    )
    if ($CropTopPx -le 0 -or $CropTopPx -ge ($Bitmap.Height - 40)) { return $Bitmap }
    $newH = $Bitmap.Height - $CropTopPx
    $out = New-Object System.Drawing.Bitmap($Bitmap.Width, $newH, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $g = [System.Drawing.Graphics]::FromImage($out)
    try {
        $g.Clear([System.Drawing.Color]::White)
        $srcRect = New-Object System.Drawing.Rectangle(0, $CropTopPx, $Bitmap.Width, $newH)
        $dstRect = New-Object System.Drawing.Rectangle(0, 0, $Bitmap.Width, $newH)
        $g.DrawImage($Bitmap, $dstRect, $srcRect, [System.Drawing.GraphicsUnit]::Pixel)
    } finally {
        $g.Dispose()
    }
    return $out
}

# Fuzzy overlap deduplication between consecutive pages' OCR text lines
function Remove-ConsecutivePageTextOverlap {
    param(
        [string]$PrevText = "",
        [string]$CurrText = "",
        [int]$MaxLines = 8
    )
    if ([string]::IsNullOrWhiteSpace($PrevText) -or [string]::IsNullOrWhiteSpace($CurrText)) { return $CurrText }
    $prevLines = @($PrevText -split "\r?\n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $currLines = @($CurrText -split "\r?\n")
    if ($prevLines.Count -eq 0 -or $currLines.Count -eq 0) { return $CurrText }

    $norm = {
        param([string]$s)
        return (($s.ToLowerInvariant() -replace '[^a-z0-9]', '').Trim())
    }
    $tailSet = New-Object System.Collections.Generic.List[string]
    $take = [Math]::Min($MaxLines, $prevLines.Count)
    for ($i = $prevLines.Count - $take; $i -lt $prevLines.Count; $i++) {
        $nv = & $norm $prevLines[$i]
        if ($nv.Length -ge 6) { $tailSet.Add($nv) }
    }
    if ($tailSet.Count -eq 0) { return $CurrText }

    $dropUntil = 0
    $maxCheck = [Math]::Min($MaxLines, $currLines.Count)
    for ($j = 0; $j -lt $maxCheck; $j++) {
        $raw = $currLines[$j]
        if ([string]::IsNullOrWhiteSpace($raw)) {
            if ($j -eq $dropUntil) { $dropUntil = $j + 1 }
            continue
        }
        $nc = & $norm $raw
        if ($nc.Length -lt 6) { break }
        $matched = $false
        foreach ($pt in $tailSet) {
            if ($pt -eq $nc) { $matched = $true; break }
            # Prefix/substring fuzzy match handles minor OCR typos (e.g. Mdch vs Md&l)
            $minLen = [Math]::Min($pt.Length, $nc.Length)
            if ($minLen -ge 10) {
                $sameChars = 0
                for ($k = 0; $k -lt $minLen; $k++) {
                    if ($pt[$k] -eq $nc[$k]) { $sameChars++ }
                }
                if (($sameChars / [double]$minLen) -ge 0.72) {
                    $matched = $true; break
                }
            }
        }
        if ($matched) { $dropUntil = $j + 1 } else { break }
    }
    if ($dropUntil -le 0) { return $CurrText }
    if ($dropUntil -ge $currLines.Count) { return "" }
    return (($currLines[$dropUntil..($currLines.Count - 1)]) -join [Environment]::NewLine).TrimStart()
}

# Crops detected non-text diagrams/figures/circuits/K-maps into PNGs and inserts [[FIGURE:path|label]] markers
function Invoke-AutoCropFiguresFromPage {
    param(
        [Parameter(Mandatory)][System.Drawing.Bitmap]$Bitmap,
        [object[]]$Words = @(),
        [Parameter(Mandatory)][string]$OutputDir,
        [int]$PageNumber = 1,
        [string]$RawText = ""
    )
    if (-not (Test-Path $OutputDir)) { New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null }
    $wx = New-Object System.Collections.Generic.List[int]
    $wy = New-Object System.Collections.Generic.List[int]
    $ww = New-Object System.Collections.Generic.List[int]
    $wh = New-Object System.Collections.Generic.List[int]
    foreach ($wd in @($Words)) {
        if ($null -eq $wd) { continue }
        $wx.Add([int][Math]::Round($wd.X))
        $wy.Add([int][Math]::Round($wd.Y))
        $ww.Add([int][Math]::Round($wd.Width))
        $wh.Add([int][Math]::Round($wd.Height))
    }
    $rects = [MlpBitmapTools]::DetectFigureRegions($Bitmap, $wx.ToArray(), $wy.ToArray(), $ww.ToArray(), $wh.ToArray())
    if (-not $rects -or $rects.Count -eq 0) {
        return [PSCustomObject]@{ Text = $RawText; FigurePaths = @() }
    }

    $figPaths = New-Object System.Collections.Generic.List[string]
    $markers = New-Object System.Collections.Generic.List[object]
    $maxFigs = [Math]::Min(6, $rects.Count)
    for ($i = 0; $i -lt $maxFigs; $i++) {
        $r = $rects[$i]
        $crop = New-Object System.Drawing.Bitmap($r.Width, $r.Height, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
        $g = [System.Drawing.Graphics]::FromImage($crop)
        try {
            $g.Clear([System.Drawing.Color]::White)
            $g.DrawImage($Bitmap, (New-Object System.Drawing.Rectangle(0, 0, $r.Width, $r.Height)), $r, [System.Drawing.GraphicsUnit]::Pixel)
            $figFile = Join-Path $OutputDir ("fig-p{0}-{1}.png" -f $PageNumber, ($i + 1))
            $crop.Save($figFile, [System.Drawing.Imaging.ImageFormat]::Png)
            $figPaths.Add($figFile)
            $ratioY = $r.Y / [double][Math]::Max(1, $Bitmap.Height)
            $markers.Add([PSCustomObject]@{
                RatioY = $ratioY
                Token  = "[[FIGURE:$figFile|Figure $($i + 1) (Page $PageNumber)]]"
            })
        } finally {
            $g.Dispose()
            $crop.Dispose()
        }
    }

    # Insert figure markers at approximate matching vertical line position inside RawText
    $lines = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($RawText)) {
        foreach ($ln in ($RawText -split "\r?\n")) { $lines.Add($ln) }
    }
    $inserted = 0
    foreach ($mk in ($markers | Sort-Object RatioY)) {
        $idx = [int][Math]::Round($mk.RatioY * $lines.Count) + $inserted
        $idx = [Math]::Max(0, [Math]::Min($lines.Count, $idx))
        $lines.Insert($idx, $mk.Token)
        $inserted++
    }
    return [PSCustomObject]@{
        Text        = ($lines -join [Environment]::NewLine)
        FigurePaths = $figPaths.ToArray()
    }
}

# Dictionary-free OCR corruption score (catches Windows.Media.Ocr glitches on watermarked/math PDFs)
function Measure-OcrNoiseScore {
    param([string]$Text = "")
    if ([string]::IsNullOrWhiteSpace($Text)) { return 0.0 }
    $tokens = @($Text.Trim() -split '\s+' | Where-Object { $_ -ne '' })
    if ($tokens.Count -lt 5) { return 0.0 }

    $weird = 0
    foreach ($t in $tokens) {
        # Corrupted OCR symbols fused inside words (e.g. Md&l, Ct•ooæ, pa±ola, Li<2, RüN, tra€a, Nds•l)
        if ($t -match '[a-zA-Z][\u00E0-\u00FF\u2022\u20AC\u00B1<>~`|][a-zA-Z]' -or
            $t -match '[\u00E6\u0153\u00C5\u00D8\u00E4\u00F6\u00FC\u2022\u20AC]' -or
            $t -cmatch '^[a-z]{1,4}[A-Z][a-z]{1,4}$' -or
            $t -cmatch '[A-Z]{2}[a-z]+[A-Z][a-z]+' -or
            $t -match '[bcdfghjklmnpqrstvwxzBCDFGHJKLMNPQRSTVWXZ]{5,}' -or
            $t -match '[a-zA-Z][&<>][a-zA-Z]') {
            $weird++
        }
    }
    return [Math]::Round(($weird / [double]$tokens.Count), 3)
}

function Test-BitmapHasVisualContentFast {
    param([Parameter(Mandatory)][System.Drawing.Bitmap]$Bitmap)
    try {
        $w = [Math]::Max(1, $Bitmap.Width)
        $h = [Math]::Max(1, $Bitmap.Height)
        $stepX = [Math]::Max(1, [int]($w / 20))
        $stepY = [Math]::Max(1, [int]($h / 20))
        $minLum = 255
        $maxLum = 0
        for ($y = [int]($stepY / 2); $y -lt $h; $y += $stepY) {
            for ($x = [int]($stepX / 2); $x -lt $w; $x += $stepX) {
                $p = $Bitmap.GetPixel($x, $y)
                $lum = [int]((299 * $p.R + 587 * $p.G + 114 * $p.B) / 1000)
                if ($lum -lt $minLum) { $minLum = $lum }
                if ($lum -gt $maxLum) { $maxLum = $lum }
            }
        }
        return (($maxLum - $minLum) -ge 28)
    } catch {
        return $true
    }
}

function Test-ShouldEscalateToAiVision {
    param(
        [string]$LocalText = "",
        [System.Drawing.Bitmap]$Bitmap = $null,
        [string]$MathFormat = "unicode",
        [string]$TranslateTo = "Off",
        [bool]$HasAiVisionConfigured = $false
    )
    if (-not $HasAiVisionConfigured) {
        return [PSCustomObject]@{ Escalate = $false; Reason = "Local Hardware Only" }
    }
    if (-not [string]::IsNullOrWhiteSpace($TranslateTo) -and $TranslateTo -ne "Off") {
        return [PSCustomObject]@{ Escalate = $true; Reason = "Translation requested ($TranslateTo)" }
    }
    if ($MathFormat -eq "latex" -or $MathFormat -eq "table") {
        return [PSCustomObject]@{ Escalate = $true; Reason = "Structured $MathFormat formatting" }
    }
    $trimmed = if ($LocalText) { $LocalText.Trim() } else { "" }
    if ($trimmed.Length -lt 12) {
        $hasInk = if ($Bitmap) { Test-BitmapHasVisualContentFast -Bitmap $Bitmap } else { $true }
        if ($hasInk) {
            return [PSCustomObject]@{ Escalate = $true; Reason = "Low local text density (likely handwriting/diagram)" }
        }
        return [PSCustomObject]@{ Escalate = $false; Reason = "Blank frame" }
    }
    if (Test-LikelyMathOrMatrixContent -Text $trimmed) {
        return [PSCustomObject]@{ Escalate = $true; Reason = "Math or matrix notation detected" }
    }
    $noiseScore = Measure-OcrNoiseScore -Text $trimmed
    if ($noiseScore -ge 0.09) {
        return [PSCustomObject]@{ Escalate = $true; Reason = "Watermarked/noisy OCR ($([Math]::Round($noiseScore * 100))% glitch tokens)" }
    }
    $tokens = @($trimmed -split '\s+' | Where-Object { $_ -ne '' })
    if ($tokens.Count -ge 6) {
        $singleCharCount = @($tokens | Where-Object { $_.Length -eq 1 -and $_ -notmatch '^[aAI0-9.,;:?!]$' }).Count
        $garbledCount = @($tokens | Where-Object { $_ -match '[^\w\s.,;:!?()\-\/+*=%@#$&\u0900-\u097F\u0B80-\u0BFF\u0980-\u09FF\u00B1\u221A\u00D7\u00F7\u00B2\u00B3]' }).Count
        if (($singleCharCount / [double]$tokens.Count) -gt 0.42 -or ($garbledCount / [double]$tokens.Count) -gt 0.25) {
            return [PSCustomObject]@{ Escalate = $true; Reason = "Noisy/handwritten tokens detected" }
        }
    }
    return [PSCustomObject]@{ Escalate = $false; Reason = "Clean printed text (Hardware OCR)" }
}

function Get-OpenAppWindows {
    param([IntPtr]$IgnoreHandle = [IntPtr]::Zero)
    $list = New-Object System.Collections.Generic.List[object]
    foreach ($p in (Get-Process -ErrorAction SilentlyContinue)) {
        try {
            if ($p.MainWindowHandle -eq [IntPtr]::Zero -or $p.MainWindowHandle -eq $IgnoreHandle) { continue }
            $title = [string]$p.MainWindowTitle
            if ([string]::IsNullOrWhiteSpace($title)) { continue }
            $ae = [System.Windows.Automation.AutomationElement]::FromHandle($p.MainWindowHandle)
            if (-not $ae) { continue }
            $rect = $ae.Current.BoundingRectangle
            $w = [int]$rect.Width
            $h = [int]$rect.Height
            if ($w -ge 260 -and $h -ge 180) {
                $list.Add([PSCustomObject]@{
                    Handle    = $p.MainWindowHandle
                    ProcessId = $p.Id
                    Title     = $title.Trim()
                    X         = [int]$rect.X
                    Y         = [int]$rect.Y
                    Width     = $w
                    Height    = $h
                })
            }
        } catch {}
    }
    return ,$list.ToArray()
}

function Get-WindowCaptureRegion {
    param(
        [IntPtr]$Handle,
        [int]$TopChromeInset = 0,
        [int]$RightScrollbarInset = 18
    )
    $ae = [System.Windows.Automation.AutomationElement]::FromHandle($Handle)
    $r = $ae.Current.BoundingRectangle
    $dwmMargin = 8
    $x = [int]$r.X + $dwmMargin
    $y = [int]$r.Y + [Math]::Max($dwmMargin, $TopChromeInset)
    $w = [Math]::Max(80, [int]$r.Width - ($dwmMargin * 2) - [Math]::Max(0, $RightScrollbarInset))
    $h = [Math]::Max(80, [int]$r.Height - [Math]::Max($dwmMargin, $TopChromeInset) - $dwmMargin)
    return (New-Object System.Drawing.Rectangle($x, $y, $w, $h))
}
