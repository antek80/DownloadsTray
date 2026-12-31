using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Microsoft.Win32;
using Forms = System.Windows.Forms;
using Draw = System.Drawing;
using Path = System.IO.Path;

namespace DownloadsTray
{
    internal sealed partial class Tray
    {
        const string Images = "jpg jpeg png gif bmp tif tiff webp heic avif ico";
        const string Documents = "pdf pptx docx";
        readonly Dictionary<string,BitmapSource> cache = new Dictionary<string,BitmapSource>();
        readonly Queue<string> recent = new Queue<string>();
        readonly SemaphoreSlim decode = new SemaphoreSlim(2);
        static MemoryStream RenderDocument(string path)
        {
            var info = new ProcessStartInfo(Path.Combine(Root,"DocumentPreview.exe"),"\""+path+"\"") {
                CreateNoWindow=true, UseShellExecute=false, RedirectStandardOutput=true
            };
            using (var worker = Process.Start(info))
            {
                var output = new MemoryStream();
                var copying = worker.StandardOutput.BaseStream.CopyToAsync(output);
                if (!worker.WaitForExit(6000)) { worker.Kill(); throw new TimeoutException(); }
                copying.GetAwaiter().GetResult();
                if (worker.ExitCode != 0) throw new InvalidDataException();
                output.Position = 0;
                return output;
            }
        }
        static BitmapSource Decode(Entry f,int limit)
        {
            using (Stream stream = Has(Documents,f.Ext) ? (Stream)RenderDocument(f.Full) :
                File.Open(f.Full, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
            {
                if (stream.Length > 67108864) throw new InvalidDataException();
                var frame = BitmapDecoder.Create(stream,BitmapCreateOptions.DelayCreation,BitmapCacheOption.None).Frames[0];
                int w = frame.PixelWidth, h = frame.PixelHeight;
                if (w <= 0 || h <= 0 || (long)w*h > 80000000) throw new InvalidDataException();
                var image = new BitmapImage();
                image.BeginInit();
                image.CacheOption = BitmapCacheOption.OnLoad;
                image.CreateOptions = BitmapCreateOptions.IgnoreColorProfile;
                try
                {
                    var metadata = frame.Metadata as BitmapMetadata;
                    int orientation = metadata == null ? 0 : Convert.ToInt32(metadata.GetQuery("/app1/ifd/{ushort=274}"));
                    if (orientation == 6) image.Rotation = Rotation.Rotate90;
                    if (orientation == 3) image.Rotation = Rotation.Rotate180;
                    if (orientation == 8) image.Rotation = Rotation.Rotate270;
                }
                catch { }
                if (w >= h && w > limit) image.DecodePixelWidth = limit;
                else if (h > limit) image.DecodePixelHeight = limit;
                stream.Position = 0;
                image.StreamSource = stream;
                image.EndInit(); image.Freeze();
                return image;
            }
        }
        async void Thumbnail(FrameworkElement view,Entry item)
        {
            var box = Find<Border>(view,"Thumbnail");
            var glyph = Text(view,view == hint ? "StatusIcon" : "Ext");
            var tip = view == hint ? null : (ToolTip)view.Resources["PhotoTip"];
            box.Background = null; box.Visibility = Visibility.Collapsed; box.Tag = null;
            glyph.Visibility = Visibility.Visible;
            if (tip != null) tip.Content = null;
            if (item.Active || (!Has(Images,item.Ext) && !Has(Documents,item.Ext)) || item.Size > 67108864 ||
                item.Full.StartsWith(@"\\") || (item.Attributes & (FileAttributes)0x441400) != 0) return;
            string key = item.CacheKey;
            box.Tag = key;
            BitmapSource picture;
            if (!cache.TryGetValue(key,out picture))
            {
                await decode.WaitAsync();
                try
                {
                    if (exiting || !key.Equals(box.Tag)) return;
                    picture = await Task.Run(()=>Decode(item,680));
                    if (!cache.ContainsKey(key))
                    {
                        if (recent.Count >= 10) cache.Remove(recent.Dequeue());
                        recent.Enqueue(key); cache.Add(key,picture);
                    }
                }
                catch { return; }
                finally { decode.Release(); }
            }
            if (exiting || !key.Equals(box.Tag)) return;
            box.Background = new ImageBrush(picture){Stretch=Stretch.UniformToFill};
            box.Visibility = Visibility.Visible; glyph.Visibility = Visibility.Collapsed;
            if (tip != null)
            {
                tip.Content = picture;
                Btn(view,"FileBtn").ToolTip = tip;
            }
        }
        static string ReadText(Entry item)
        {
            using (var reader = new StreamReader(item.Full,true))
            {
                var buffer = new char[32769];
                int read = reader.ReadBlock(buffer,0,buffer.Length);
                return new string(buffer,0,Math.Min(32768,read))+(read > 32768 ? "\n…" : "");
            }
        }
        async void LoadPreview(Entry item)
        {
            Text(viewer,"TitleText").Text = item.Name;
            Text(viewer,"TitleText").ToolTip = item.Full;
            Text(viewer,"Details").Text = Details(item);
            Text(viewer,"OpenLabel").Text = CanOpen(item) ? T("Otwórz plik","Open file") : T("Pokaż w folderze","Show in folder");
            var info = Text(viewer,"InfoText");
            info.Text = T("Wczytywanie…","Loading…");
            try
            {
                if (Has(Images,item.Ext) || Has(Documents,item.Ext))
                {
                    var image = await Task.Run(()=>Decode(item,1600));
                    if (viewer.Tag != item) return;
                    var picture = Find<Image>(viewer,"Picture");
                    picture.Source = image; picture.Visibility = Visibility.Visible;
                }
                else if (Has("txt md log csv tsv ini yaml yml json xml html htm css js ts ps1 py cs sql svg toml srt",item.Ext))
                {
                    string value = await Task.Run(()=>ReadText(item));
                    if (viewer.Tag != item) return;
                    var doc = Find<TextBox>(viewer,"Document");
                    doc.Text = value; doc.Visibility = Visibility.Visible; doc.ScrollToHome();
                }
                else { info.Text = T("Brak podglądu tego formatu.","No preview available for this format."); return; }
                Find<StackPanel>(viewer,"Info").Visibility = Visibility.Collapsed;
            }
            catch { if (viewer.Tag == item) info.Text = T("Nie można wyświetlić podglądu.","Unable to display preview."); }
        }
        void View(Entry item)
        {
            if (modal || dragging || !Current(item)) return;
            modal = true;
            try
            {
                viewer.Width = Math.Min(720,SystemParameters.WorkArea.Width-24);
                viewer.Height = Math.Min(520,SystemParameters.WorkArea.Height-24);
                viewer.Owner = panel; viewer.Tag = item;
                LoadPreview(item);
                viewer.ShowDialog();
            }
            finally
            {
                modal = false; viewer.Tag = null;
                Find<Image>(viewer,"Picture").Source = null;
                Find<TextBox>(viewer,"Document").Clear();
                Find<Image>(viewer,"Picture").Visibility = Find<TextBox>(viewer,"Document").Visibility = Visibility.Collapsed;
                Find<StackPanel>(viewer,"Info").Visibility = Visibility.Visible;
                if (panel.IsVisible) panel.Activate();
            }
        }
        void ViewSelected()
        {
            if (selected.Count == 1) View(selected.Values.First());
            else if (selected.Count == 0)
                foreach (Grid row in rows.Children)
                    if (row.IsMouseOver || row.IsKeyboardFocusWithin) { View((Entry)row.Tag); break; }
        }
        void WireViewer()
        {
            Find<DockPanel>(viewer,"TitleBar").MouseLeftButtonDown += delegate { if (!Btn(viewer,"CloseViewer").IsMouseOver) viewer.DragMove(); };
            Btn(viewer,"CloseViewer").Click += delegate { viewer.Hide(); };
            Btn(viewer,"OpenFile").Click += delegate {
                var item = (Entry)viewer.Tag;
                viewer.Hide();
                if (Current(item)) Open(item,false);
            };
            viewer.PreviewKeyDown += (s,e) => { if (e.Key == Key.Escape || e.Key == Key.Space) { e.Handled = true; viewer.Hide(); } };
        }
    }
}
