using System;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Xml;
using System.Xml.Linq;
using System.Drawing;
using System.Drawing.Imaging;
using Windows.Data.Pdf;
using Windows.Storage;
using Windows.Storage.Streams;
using Windows.Foundation;

// Run document decoding outside the tray process. No file associations or external links.
internal static class DocumentPreview
{
    [MTAThread]
    static int Main(string[] args)
    {
        if (args.Length != 1) return 1;
        try
        {
            string path = args[0];
            using (var output = Console.OpenStandardOutput())
            {
                switch (Path.GetExtension(path).ToLowerInvariant())
                {
                    case ".pdf": RenderPdf(path, output); break;
                    case ".pptx": RenderOffice(path, output, true); break;
                    case ".docx": RenderOffice(path, output, false); break;
                    default: return 1;
                }
            }
            return 0;
        }
        catch (Exception) { return 2; }
    }

    static XDocument ReadXml(ZipArchive zip, string name)
    {
        var entry = zip.GetEntry(name);
        if (entry == null || entry.Length > 4194304) throw new InvalidDataException();
        var settings = new XmlReaderSettings {
            XmlResolver = null, DtdProcessing = DtdProcessing.Prohibit, MaxCharactersInDocument = 4194304
        };
        using (var stream = entry.Open())
        using (var reader = XmlReader.Create(stream, settings)) return XDocument.Load(reader);
    }

    // The first slide in the deck is not necessarily slide1.xml.
    static string FirstSlide(ZipArchive zip)
    {
        var first = ReadXml(zip, "ppt/presentation.xml").Descendants().First(e => e.Name.LocalName == "sldId");
        var id = first.Attributes().First(a => a.Name.LocalName == "id" && a.Name.NamespaceName != "").Value;
        var rel = ReadXml(zip, "ppt/_rels/presentation.xml.rels").Descendants().First(e =>
            (string)e.Attribute("Id") == id && (string)e.Attribute("TargetMode") != "External");
        string target = (string)rel.Attribute("Target");
        return target.StartsWith("/") ? target.TrimStart('/') : "ppt/" + target;
    }

    static void RenderOffice(string path, Stream output, bool slide)
    {
        using (var zip = ZipFile.OpenRead(path))
        {
            foreach (var ext in new[] { "jpeg", "png", "jpg" })
            {
                var preview = zip.GetEntry("docProps/thumbnail." + ext);
                if (preview == null || preview.Length < 16 || preview.Length > 4194304) continue;
                using (var input = preview.Open())
                {
                    byte[] data = new byte[preview.Length];
                    int pos = 0, count;
                    while (pos < data.Length && (count = input.Read(data, pos, data.Length-pos)) > 0) pos += count;
                    if (pos != data.Length || !((data[0] == 255 && data[1] == 216) ||
                        (data[0] == 137 && data[1] == 80))) continue;
                    output.Write(data, 0, pos);
                    return;
                }
            }
            // Text fallback for files saved without a thumbnail. Never extract parts to disk.
            var doc = ReadXml(zip, slide ? FirstSlide(zip) : "word/document.xml");
            var lines = doc.Descendants().Where(e => e.Name.LocalName == "t")
                .Select(e => e.Value.Trim()).Where(s => s.Length > 0).Take(120).ToArray();
            if (lines.Length == 0) throw new InvalidDataException();
            int width = slide ? 1080 : 810, height = slide ? 608 : 1050;
            using (var card = new Bitmap(width, height))
            using (var graphics = Graphics.FromImage(card))
            using (var title = new Font("Segoe UI", slide ? 34 : 24, FontStyle.Bold))
            using (var body = new Font("Segoe UI", 18))
            using (var accent = new SolidBrush(slide ? Color.FromArgb(190, 68, 34) : Color.FromArgb(32, 90, 160)))
            {
                graphics.Clear(Color.White);
                graphics.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
                graphics.FillRectangle(accent, 0, 0, width, 16);
                graphics.DrawString(slide ? "PPTX" : "DOCX", body, accent, 50, 50);
                string text = string.Join(slide ? "\n" : " ", lines);
                if (text.Length > 4096) text = text.Substring(0, 4096);
                graphics.DrawString(text, slide ? title : body, Brushes.Black, new RectangleF(50, 115, width-100, height-155));
                card.Save(output, ImageFormat.Png);
            }
        }
    }

    static void WaitFor(IAsyncInfo operation)
    {
        while (operation.Status == AsyncStatus.Started) System.Threading.Thread.Sleep(5);
        if (operation.Status != AsyncStatus.Completed) throw new IOException();
    }

    static void RenderPdf(string path, Stream output)
    {
        var open = StorageFile.GetFileFromPathAsync(path);
        WaitFor(open);
        var load = PdfDocument.LoadFromFileAsync(open.GetResults());
        WaitFor(load);
        var pdf = load.GetResults();
        using (var page = pdf.GetPage(0))
        using (var memory = new InMemoryRandomAccessStream())
        {
            var size = page.Size;
            double scale = 1200 / Math.Max(size.Width, size.Height);
            var options = new PdfPageRenderOptions {
                DestinationWidth = (uint)Math.Max(1, size.Width * scale),
                DestinationHeight = (uint)Math.Max(1, size.Height * scale)
            };
            var render = page.RenderToStreamAsync(memory, options);
            WaitFor(render);
            render.GetResults();
            memory.Seek(0);
            using (var reader = new DataReader(memory))
            {
                var read = reader.LoadAsync((uint)memory.Size);
                WaitFor(read);
                var bytes = new byte[read.GetResults()];
                reader.ReadBytes(bytes);
                output.Write(bytes, 0, bytes.Length);
            }
        }
    }
}
