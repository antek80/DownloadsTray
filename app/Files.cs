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
        sealed class Entry
        {
            public readonly string Full, Name, Ext;
            public readonly bool Active;
            public readonly DateTime Created, Modified, Time;
            public readonly FileAttributes Attributes;
            public long Size;
            public Entry(FileInfo f)
            {
                Full = f.FullName;
                Active = Has("crdownload opdownload download part partial", f.Extension);
                Name = Active ? Path.GetFileNameWithoutExtension(f.Name) : f.Name;
                Ext = Path.GetExtension(Name).ToLowerInvariant();
                Created = f.CreationTimeUtc; Modified = f.LastWriteTimeUtc;
                Time = Created > Modified ? Created : Modified;
                Size = f.Length; Attributes = f.Attributes;
            }
            public string CacheKey { get { return Full+"|"+Created.Ticks+"|"+Modified.Ticks+"|"+Size; } }
        }
        static bool Has(string list, string ext)
        {
            return ext.Length > 1 && (" "+list+" ").IndexOf(" "+ext.Substring(1)+" ",StringComparison.OrdinalIgnoreCase) >= 0;
        }
        List<Entry> files = new List<Entry>();
        readonly HashSet<string> fresh = new HashSet<string>(CI);
        readonly List<Grid> slots = new List<Grid>();
        FileSystemWatcher watcher;
        volatile bool dirty;
        bool firstScan = true, error, syncing;
        long scanAt, retryAt;
        int offset, limit = 8, wheel, active;
        void MonitorFolder()
        {
            retryAt = clock.ElapsedMilliseconds + 15000;
            if (watcher != null) watcher.Dispose();
            try
            {
                watcher = new FileSystemWatcher(folder) { NotifyFilter = NotifyFilters.FileName };
                watcher.Created += delegate { dirty = true; };
                watcher.Deleted += delegate { dirty = true; };
                watcher.Renamed += delegate { dirty = true; };
                watcher.Error += (s,e) => panel.Dispatcher.BeginInvoke(new Action(delegate {
                    if (watcher == s) { watcher.Dispose(); watcher = null; dirty = true; }
                }));
                watcher.EnableRaisingEvents = true;
            }
            catch { if (watcher != null) watcher.Dispose(); watcher = null; }
        }
        int Compare(Entry a, Entry b)
        {
            if (a.Active != b.Active) return a.Active ? -1 : 1;
            int k;
            if (a.Active || sort == 0) k = b.Time.CompareTo(a.Time);
            else if (sort == 1) k = a.Time.CompareTo(b.Time);
            else if (sort < 4) k = CI.Compare(a.Name,b.Name);
            else if (sort < 6) k = a.Size.CompareTo(b.Size);
            else k = CI.Compare(a.Ext,b.Ext);
            if (k == 0) k = CI.Compare(a.Name,b.Name);
            return !a.Active && (sort == 3 || sort == 4 || sort == 7) ? -k : k;
        }
        void Scan(bool quiet = false)
        {
            dirty = false;
            scanAt = clock.ElapsedMilliseconds + (watcher == null ? 2000 : 15000);
            var next = new List<Entry>();
            try
            {
                foreach (var f in new DirectoryInfo(folder).EnumerateFiles())
                {
                    if ((f.Attributes & (FileAttributes.Hidden | FileAttributes.System)) != 0 ||
                        f.Name.StartsWith(".") || f.Name.StartsWith("~$") || CI.Equals(f.Name,"desktop.ini") || CI.Equals(f.Extension,".tmp")) continue;
                    try { next.Add(new Entry(f)); } catch (IOException) { }
                }
                error = false;
            }
            catch (Exception e)
            {
                if (!(e is IOException || e is UnauthorizedAccessException || e is ArgumentException)) throw;
                error = true; next.Clear(); firstScan = true;
            }
            var known = new HashSet<string>(files.Select(f=>f.Full),CI);
            var found = new HashSet<string>(next.Select(f=>f.Full),CI);
            fresh.IntersectWith(found);
            foreach (var key in transfers.Keys.Where(k=>!found.Contains(k)).ToArray()) transfers.Remove(key);
            foreach (var key in selected.Keys.Where(k=>!found.Contains(k)).ToArray()) selected.Remove(key);
            foreach (var item in next)
                if (selected.ContainsKey(item.Full) && selected[item.Full].Created != item.Created) selected.Remove(item.Full);
            if (anchor != null && !found.Contains(anchor)) anchor = null;
            var top = offset > 0 && offset < files.Count ? files[offset].Full : null;
            next.Sort(Compare);
            files = next;
            active = files.TakeWhile(f=>f.Active).Count();
            if (active == 0) { query = null; pending.Clear(); queryAt = 0; }
            limit = Math.Max(3, Math.Min(8, (int)((SystemParameters.WorkArea.Height-160)/54)));
            if (top != null)
            {
                int index = files.FindIndex(f=>CI.Equals(f.Full,top));
                if (index >= 0) offset = index;
            }
            offset = Math.Min(offset,Math.Max(0,files.Count-limit));
            if (hint.IsVisible && !found.Contains(((Entry)hint.Tag).Full)) hint.Hide();
            if (panel.IsVisible || test) Bind();
            else if (!firstScan && !quiet)
            {
                var added = files.Where(f=>!known.Contains(f.Full)).OrderByDescending(f=>f.Time).ToArray();
                foreach (var f in added) if (!f.Active) fresh.Add(f.Full);
                if (hints && added.Length > 0) ShowHint(added[0],added.Length);
            }
            firstScan = error;
            UpdateIcon();
        }
        static string Bytes(double value)
        {
            int n=0;
            while (value >= 1024 && n < 4) { value /= 1024; n++; }
            return value.ToString("0.#")+" "+new[]{"B","KB","MB","GB","TB"}[n];
        }
        string Details(Entry item)
        {
            var when = item.Time.ToLocalTime();
            string time = when.Date == DateTime.Today ? T("dzisiaj, ","today, ")+when.ToString("HH:mm") :
                when.Date == DateTime.Today.AddDays(-1) ? T("wczoraj, ","yesterday, ")+when.ToString("HH:mm") : when.ToString("d MMM yyyy");
            return Bytes(item.Size)+"  ·  "+time;
        }
        static string Glyph(Entry item)
        {
            if (item.Active) return "\uE896";
            if (Has("jpg jpeg png gif webp heic avif bmp svg",item.Ext)) return "\uE91B";
            if (Has("zip 7z rar tar gz",item.Ext)) return "\uF012";
            if (Has("mp4 mov mkv webm avi",item.Ext)) return "\uE714";
            if (Has("mp3 wav m4a flac ogg",item.Ext)) return "\uE8D6";
            if (Has("xlsx xls csv ods",item.Ext)) return "\uE80A";
            if (Has("txt docx doc odt rtf md",item.Ext)) return "\uE8A5";
            return item.Ext == ".pdf" ? "\uEA90" : "\uE7C3";
        }
        Grid NewRow()
        {
            var row = Load<Grid>("File");
            var button = Btn(row,"FileBtn");
            Find<CheckBox>(row,"Pick").Click += delegate { ActionFor((Entry)row.Tag,true); };
            button.Click += delegate { ActionFor((Entry)row.Tag,false); };
            Btn(row,"SelectBtn").Click += delegate { Open((Entry)row.Tag,true); };
            Btn(row,"LookBtn").Click += delegate { View((Entry)row.Tag); };
            Point? start = null;
            button.PreviewMouseLeftButtonDown += (s,e) => start = e.GetPosition(panel);
            button.PreviewMouseLeftButtonUp += delegate { start = null; };
            button.LostMouseCapture += delegate { start = null; };
            button.PreviewMouseMove += (s,e) => {
                if (dragging || start == null || e.LeftButton != MouseButtonState.Pressed) return;
                Vector distance = e.GetPosition(panel)-start.Value;
                if (Math.Abs(distance.X) < SystemParameters.MinimumHorizontalDragDistance &&
                    Math.Abs(distance.Y) < SystemParameters.MinimumVerticalDragDistance) return;
                start = null;
                bool move = Keyboard.Modifiers.HasFlag(ModifierKeys.Shift);
                var data = Transfer((Entry)row.Tag,move);
                if (data == null) return;
                e.Handled = true;
                dragging = true;
                try
                {
                    button.ReleaseMouseCapture();
                    var result = DragDrop.DoDragDrop(button,data,move ? DragDropEffects.Move : DragDropEffects.Copy);
                    if (result != DragDropEffects.None) { ClearSelection(); panel.Hide(); }
                }
                finally { dragging = false; dirty = true; }
            };
            return row;
        }
        void Bind()
        {
            syncing = true;
            scroll.Maximum = Math.Max(0,files.Count-limit);
            scroll.LargeChange = scroll.ViewportSize = limit;
            scroll.Value = offset;
            scroll.Visibility = Visible(scroll.Maximum > 0);
            syncing = false;
            Text(panel,"Empty").Visibility = Visible(files.Count == 0);
            Text(panel,"Empty").Text = error ? T("Folder jest niedostępny","Folder unavailable") :
                CI.Equals(folder,downloads) ? T("Tu pojawią się pobrane pliki","Your downloads will appear here") : T("Brak plików w tym folderze","No files in this folder");
            int count = Math.Min(limit,files.Count);
            while (rows.Children.Count > count) rows.Children.RemoveAt(rows.Children.Count-1);
            for (int i=0; i<count; i++)
            {
                if (slots.Count == i) slots.Add(NewRow());
                var row = slots[i];
                if (rows.Children.Count == i) rows.Children.Add(row);
                var f = files[offset+i];
                var previous = row.Tag as Entry;
                row.Tag = f;
                var button = Btn(row,"FileBtn");
                var meta = Text(row,"Meta");
                var bar = Find<ProgressBar>(row,"Progress");
                if (f.Active) PaintProgress(f,bar,meta,button);
                else { meta.Text = Details(f); bar.IsIndeterminate = false; bar.Visibility = Visibility.Collapsed; }
                if (previous != null && previous.CacheKey == f.CacheKey && previous.Attributes == f.Attributes) continue;
                Text(row,"FileName").Text = f.Name;
                Text(row,"Ext").Text = Glyph(f);
                Text(row,"Ext").SetResourceReference(TextBlock.ForegroundProperty,f.Active ? "Accent" : "IconInk");
                meta.SetResourceReference(TextBlock.ForegroundProperty,f.Active ? "Accent" : "Muted");
                Find<CheckBox>(row,"Pick").Visibility = Btn(row,"LookBtn").Visibility = f.Active ? Visibility.Hidden : Visibility.Visible;
                Grid.SetColumnSpan(button,f.Active ? 2 : 1);
                if (!f.Active) button.ToolTip = f.Name + T("\nCtrl + klik wybiera pliki. Shift + klik zaznacza zakres.\nPrzeciągnij, aby skopiować. Shift + przeciągnięcie przenosi.",
                    "\nCtrl+click to select, Shift+click for a range.\nDrag to copy or Shift+drag to move.");
                Thumbnail(row,f);
            }
            Selection();
            if (panel.IsVisible) { panel.UpdateLayout(); Position(panel); }
        }
        void Move(int index)
        {
            if (modal || dragging) return;
            index = Math.Max(0,Math.Min(index,(int)scroll.Maximum));
            if (index != offset) { offset = index; Bind(); }
        }
    }
}
