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
        sealed class Sample
        {
            public DateTime Created;
            public long Total, Received, Bytes, Since, Changed, Baseline;
            public bool Stalled, Sparse, Started;
            public double Rate;
            public void Update(long size,long now)
            {
                if (size > Total) Total = 0;
                if (Total > 0 && Sparse) size = Received;
                else if (Total > 0 && size == Total && Received < Total)
                    size = Started && Bytes < Total ? Math.Max(Bytes,Received) : Received;
                if (!Started || size < Bytes || now-Since > 10000)
                {
                    Started = true; Baseline = Bytes = size; Since = Changed = now; Rate = 0;
                }
                if (size != Bytes) { Changed = now; Bytes = size; }
                Stalled = now-Changed >= 5000;
                if (Stalled) { Rate = 0; Baseline = size; Since = now; }
                else if (now-Since >= 700 && size > Baseline)
                {
                    double speed = 1000.0*(size-Baseline)/(now-Since);
                    Rate = Rate > 0 ? Rate*.65+speed*.35 : speed;
                    Baseline = size; Since = now;
                }
            }
        }
        readonly Dictionary<string,Sample> transfers = new Dictionary<string,Sample>(CI);
        readonly Dictionary<string,Sample> pending = new Dictionary<string,Sample>(CI);
        Task<Dictionary<string,long[]>> query;
        long sampleAt, queryAt;
        void ResetTransfers()
        {
            transfers.Clear(); pending.Clear(); query = null; queryAt = sampleAt = 0;
        }
        Sample SampleFor(Entry f)
        {
            Sample t;
            if (!transfers.TryGetValue(f.Full,out t) || f.Created != t.Created)
            {
                transfers[f.Full] = t = new Sample { Created=f.Created, Bytes=f.Size };
                queryAt = 0;
            }
            return t;
        }
        void QueryBrowser(IEnumerable<Entry> items,long now)
        {
            if (!browser) return;
            if (query != null)
            {
                if (!query.IsCompleted) return;
                if (query.IsFaulted) { GC.KeepAlive(query.Exception); queryAt = now+30000; }
                else foreach (var pair in query.Result)
                {
                    Sample t, original;
                    if (transfers.TryGetValue(pair.Key,out t) && pending.TryGetValue(pair.Key,out original) &&
                        t == original && Math.Abs(t.Created.ToFileTimeUtc()/10000.0-pair.Value[2]) < 600000)
                    {
                        t.Total = pair.Value[0]; t.Received = pair.Value[1];
                    }
                }
                pending.Clear(); query = null;
            }
            if (now < queryAt) return;
            foreach (var f in items)
            {
                if (!f.Full.EndsWith(".crdownload",StringComparison.OrdinalIgnoreCase)) continue;
                var t = SampleFor(f);
                if ((t.Total == 0 && !t.Stalled) || ((t.Sparse || f.Size == t.Total) &&
                    t.Received < t.Total && now-t.Changed < 30000)) pending[f.Full] = t;
            }
            queryAt = now+2500;
            if (pending.Count > 0)
                query = BrowserProgress.ReadAsync(test ? config : Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),pending.Keys.ToArray());
        }
        void Progress()
        {
            long now = clock.ElapsedMilliseconds;
            sampleAt = now+1000;
            var items = files.Skip(panel.IsVisible ? offset : 0).Take(limit).TakeWhile(f=>f.Active).ToList();
            var preview = hint.IsVisible ? hint.Tag as Entry : null;
            if (preview != null && preview.Active && !items.Any(f=>CI.Equals(f.Full,preview.Full))) items.Add(preview);
            QueryBrowser(items,now);
            foreach (var f in items)
            {
                try
                {
                    var file = new FileInfo(f.Full);
                    if (!file.Exists || file.CreationTimeUtc != f.Created) { dirty = true; continue; }
                    var t = SampleFor(f);
                    t.Sparse = (file.Attributes & FileAttributes.SparseFile) != 0;
                    t.Update(f.Size = file.Length, now);
                    if (preview != null && CI.Equals(preview.Full,f.Full))
                        PaintProgress(f,Find<ProgressBar>(hint,"Progress"),Text(hint,"State"),null);
                }
                catch (IOException) { dirty = true; }
                catch (UnauthorizedAccessException) { }
            }
            if (panel.IsVisible || test)
            foreach (Grid row in rows.Children)
            {
                var f = (Entry)row.Tag;
                if (f.Active) PaintProgress(f,Find<ProgressBar>(row,"Progress"),Text(row,"Meta"),Btn(row,"FileBtn"));
            }
        }
        static string TimeLeft(double seconds)
        {
            double s = Math.Max(1,Math.Ceiling(seconds)), m = Math.Floor(s/60);
            if (s < 60) return "~"+s+" s";
            return m < 60 ? String.Format("~{0} min {1:00} s",m,s%60) : String.Format("~{0} h {1:00} min",Math.Floor(m/60),m%60);
        }
        void PaintProgress(Entry f,ProgressBar bar,TextBlock meta,Button button)
        {
            var t = SampleFor(f);
            const string sep = "  ·  ";
            bar.Visibility = Visibility.Visible;
            bar.IsIndeterminate = t.Total == 0;
            bar.Value = t.Total == 0 ? 0 : Math.Min(100,100.0*t.Bytes/t.Total);
            string detail = Bytes(t.Bytes), text = detail;
            if (t.Total > 0)
            {
                detail += " / "+Bytes(t.Total);
                text = Math.Floor(bar.Value)+"%"+sep+(t.Bytes >= t.Total ? T("Kończenie…","Finishing…") :
                    t.Rate > 0 ? TimeLeft((t.Total-t.Bytes)/t.Rate) : detail);
            }
            else if (!t.Stalled && t.Rate == 0) text = T("Pobieranie","Downloading")+sep+detail;
            if (t.Total == 0 || t.Bytes < t.Total)
            {
                if (t.Stalled) text += sep+T("Oczekiwanie","Waiting");
                else if (t.Rate > 0) text += sep+Bytes(t.Rate)+"/s";
            }
            meta.Text = text;
            if (button != null) button.ToolTip = f.Name+"\n"+detail;
        }
    }
}
