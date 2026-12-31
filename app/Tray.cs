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
    internal sealed partial class Tray : IDisposable
    {
        const string Signal = @"Local\DownloadsTray.PS.1";
        static readonly string Root = AppDomain.CurrentDomain.BaseDirectory;
        static readonly string LoginLink = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Startup), "Downloads Tray.lnk");
        static readonly StringComparer CI = StringComparer.OrdinalIgnoreCase;
        readonly string config, downloads;
        readonly bool pl, test;
        string folder;
        int sort;
        bool hints, browser, modal, dragging, exiting;
        readonly Window panel, hint, menu, viewer;
        readonly ScrollBar scroll;
        readonly StackPanel rows;
        readonly Forms.NotifyIcon icon = new Forms.NotifyIcon();
        readonly DispatcherTimer timer = new DispatcherTimer();
        readonly Stopwatch clock = Stopwatch.StartNew();
        long hideAt, closed = -1000, themeAt, feedbackUntil;
        readonly string[] sortNames = { "Newest","Oldest","NameAsc","NameDesc","Largest","Smallest","TypeAsc","TypeDesc" };
        readonly string[] sortLabels;

        static void Log(Exception e)
        {
            try { File.WriteAllText(Path.Combine(Root, "blad.txt"), DateTime.Now + " " + e.Message + "\n" + e.StackTrace); } catch { }
        }
        [STAThread]
        static int Main(string[] args)
        {
            try
            {
                if (args.Contains("-ExitApp"))
                {
                    EventWaitHandle existing;
                    if (EventWaitHandle.TryOpenExisting(Signal + ".Stop", out existing))
                    {
                        using (existing) existing.Set();
                        for (int i=0; i<60; i++)
                        {
                            Thread.Sleep(100);
                            if (!EventWaitHandle.TryOpenExisting(Signal,out existing)) return 0;
                            existing.Dispose();
                        }
                        return 2;
                    }
                    return 0;
                }
                bool first;
                using (var show = new EventWaitHandle(false, EventResetMode.AutoReset, Signal, out first))
                {
                    if (!first) { if (!args.Contains("-Login")) show.Set(); return 0; }
                    using (var stop = new EventWaitHandle(false, EventResetMode.AutoReset, Signal + ".Stop"))
                    {
                        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
                        app.DispatcherUnhandledException += (s,e) => { Log(e.Exception); e.Handled = true; };
                        bool polish = args.Contains("-pl") || (!args.Contains("-en") &&
                            System.Globalization.CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "pl");
                        using (var tray = new Tray(polish, null))
                        {
                            tray.timer.Tick += delegate {
                                if (stop.WaitOne(0)) { tray.Quit(); return; }
                                if (!tray.modal && show.WaitOne(0)) tray.ShowPanel(false);
                                tray.Tick();
                            };
                            tray.Start();
                            app.Run();
                        }
                    }
                }
                return 0;
            }
            catch (Exception e) { Log(e); return 1; }
        }

        string T(string pol, string eng) { return pl ? pol : eng; }
        static TControl Find<TControl>(FrameworkElement view, string name) where TControl : FrameworkElement
        {
            return (TControl)view.FindName(name);
        }
        static Button Btn(FrameworkElement view, string name) { return Find<Button>(view, name); }
        static TextBlock Text(FrameworkElement view, string name) { return Find<TextBlock>(view, name); }
        static Visibility Visible(bool show) { return show ? Visibility.Visible : Visibility.Collapsed; }
        TView Load<TView>(string name)
        {
            string markup;
            using (var input = typeof(Tray).Assembly.GetManifestResourceStream(name + ".xaml"))
            using (var reader = new StreamReader(input)) markup = reader.ReadToEnd();
            if (!pl) markup = markup
                .Replace("Odczytuj lokalnie rozmiar i postęp aktywnych pobrań z baz Vivaldi, Chrome, Edge i Brave.", "Read active download sizes and progress locally from Vivaldi, Chrome, Edge and Brave databases.")
                .Replace("Tu pojawią się pobrane pliki", "Your downloads will appear here")
                .Replace("Uruchamiaj przy logowaniu", "Start at sign-in")
                .Replace("Wyczyść zaznaczenie (Esc)", "Clear selection (Esc)")
                .Replace("Kopiuj zaznaczone pliki", "Copy selected files")
                .Replace("Pokazuj krótki podgląd", "Show download previews")
                .Replace("Otwórz folder Pobrane", "Open Downloads folder")
                .Replace("Postęp z przeglądarki", "Browser download progress")
                .Replace("Podgląd pobierania", "Download preview")
                .Replace("Przenieś do Kosza", "Move to Recycle Bin")
                .Replace("Opcje pobierania", "Download options")
                .Replace("Ostatnio pobrane", "Recent downloads")
                .Replace("Pokaż w folderze", "Show in folder")
                .Replace("Przywróć Pobrane", "Restore Downloads")
                .Replace("Wybierz folder…", "Choose folder…")
                .Replace("Ostatnie pliki", "Recent files")
                .Replace("Podgląd pliku", "File preview")
                .Replace("Otwórz folder", "Open folder")
                .Replace("Zaznacz plik", "Select file")
                .Replace("Odznacz plik", "Deselect file")
                .Replace("Otwórz plik", "Open file")
                .Replace("Sortowanie", "Sort by")
                .Replace("Zakończ", "Quit")
                .Replace("Pobrane", "Downloads")
                .Replace("Zamknij", "Close")
                .Replace("Spacja", "Space")
                .Replace("Anuluj", "Cancel")
                .Replace("Opcje", "Options");
            return (TView)System.Windows.Markup.XamlReader.Parse(markup);
        }
        string Setting(string name) { return Path.Combine(config,name); }
        string Read(string name)
        {
            try { return File.ReadAllText(Setting(name)).Trim(); } catch { return ""; }
        }
        void Save(string name, string value)
        {
            Directory.CreateDirectory(config);
            if (value == null) File.Delete(Setting(name));
            else File.WriteAllText(Setting(name), value);
        }
        Tray(bool polish, string fixture)
        {
            SynchronizationContext.SetSynchronizationContext(new DispatcherSynchronizationContext(Dispatcher.CurrentDispatcher));
            test = fixture != null;
            pl = polish;
            config = test ? Path.Combine(fixture,".settings") :
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"DownloadsTray");
            downloads = fixture ?? (Registry.GetValue(
                @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders",
                "{374DE290-123F-4565-9164-39C4925E467B}", null) as string ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),"Downloads"));
            folder = downloads;
            try { var saved = Read("folder.txt"); if (Path.IsPathRooted(saved)) folder = Path.GetFullPath(saved); } catch { }
            sort = Math.Max(0, Array.IndexOf(sortNames, Read("sort.txt")));
            hints = test || !File.Exists(Path.Combine(Root,"bez-podgladu"));
            browser = File.Exists(Setting("browser-progress"));
            sortLabels = pl ? new[]{"Najnowsze","Najstarsze","Nazwa A–Z","Nazwa Z–A","Największe","Najmniejsze","Typ A–Z","Typ Z–A"} :
                new[]{"Newest","Oldest","Name A–Z","Name Z–A","Largest","Smallest","Type A–Z","Type Z–A"};
            panel = Load<Window>("Panel");
            hint = Load<Window>("Preview");
            menu = Load<Window>("Options");
            viewer = Load<Window>("Viewer");
            viewer.Resources[typeof(Button)] = panel.Resources[typeof(Button)];
            rows = Find<StackPanel>(panel,"Rows");
            scroll = Find<ScrollBar>(panel,"FileScroll");
            foreach (var window in new[]{panel,menu,viewer,hint})
                window.Closing += (s,e) => { if (!exiting) { e.Cancel = true; ((Window)s).Hide(); } };
            WirePanel();
            WireMenu();
            Theme();
            Labels();
            icon.MouseClick += (s,e) => {
                if (modal) return;
                if (e.Button == Forms.MouseButtons.Right) Options(false);
                else if (e.Button == Forms.MouseButtons.Left && clock.ElapsedMilliseconds - closed > 240)
                {
                    if (panel.IsVisible) panel.Hide(); else ShowPanel(false);
                }
            };
            timer.Interval = TimeSpan.FromMilliseconds(250);
        }

        void Start()
        {
            icon.Visible = true;
            PlaceNewTrayIcon();
            MonitorFolder();
            Scan();
            timer.Start();
        }

        // Explorer creates a per-user entry asynchronously. This preference is
        // Windows-specific and optional. Never create shell keys or touch other icons.
        const string TraySettings = @"Control Panel\NotifyIconSettings";
        enum Placement { Pending, Ready, Refresh }
        Placement PlaceIcon(RegistryKey settings, string executable)
        {
            if (settings == null) return Placement.Pending;
            string match = null;
            foreach (string name in settings.GetSubKeyNames())
            {
                using (var entry = settings.OpenSubKey(name))
                {
                    if (!OurIcon(entry,executable)) continue;
                    if (match != null) return Placement.Ready;
                    match = name;
                }
            }
            if (match == null) return Placement.Pending;
            // Do this once per registration so a subsequent manual move is respected.
            if (Read("tray-entry.txt") == match) return Placement.Ready;
            bool changed = false;
            using (var entry = settings.OpenSubKey(match,true))
            {
                if (!OurIcon(entry,executable)) return Placement.Pending;
                if (entry.GetValue("IsPromoted") == null)
                {
                    entry.SetValue("IsPromoted",1,RegistryValueKind.DWord);
                    changed = true;
                }
            }
            Save("tray-entry.txt",match);
            return changed ? Placement.Refresh : Placement.Ready;
        }
        static bool OurIcon(RegistryKey entry,string executable)
        {
            return entry != null && CI.Equals(entry.GetValue("ExecutablePath") as string,executable)
                && Object.Equals(entry.GetValue("UID"),1);
        }
        async void PlaceNewTrayIcon()
        {
            if (test) return;
            string executable = Forms.Application.ExecutablePath;
            try
            {
                foreach (int delay in new[]{150,350,1000,2500,6000,12000})
                {
                    await Task.Delay(delay);
                    if (exiting) return;
                    var state = await Task.Run(delegate {
                        using (var root = Registry.CurrentUser.OpenSubKey(TraySettings))
                            return PlaceIcon(root,executable);
                    });
                    if (exiting) return;
                    if (state == Placement.Pending) continue;
                    if (state == Placement.Refresh)
                    {
                        icon.Visible = false;
                        icon.Visible = true;
                    }
                    return;
                }
            }
            catch (UnauthorizedAccessException) { }
            catch (System.Security.SecurityException) { }
            catch (IOException) { }
        }
        void Quit() { exiting = true; timer.Stop(); Application.Current.Shutdown(); }
        public void Dispose()
        {
            exiting = true;
            timer.Stop();
            if (watcher != null) watcher.Dispose();
            icon.Visible = false;
            icon.Dispose();
            foreach (var image in icons) image.Dispose();
        }
        void Tick()
        {
            long now = clock.ElapsedMilliseconds;
            if (hint.IsVisible && now >= hideAt) hint.Hide();
            if (modal || dragging || (panel.IsVisible && Mouse.LeftButton == MouseButtonState.Pressed)) return;
            if (now >= themeAt) Theme();
            if (feedbackUntil > 0 && now >= feedbackUntil) { feedbackUntil = 0; Heading(); }
            if (watcher == null && now >= retryAt) MonitorFolder();
            if (dirty || now >= scanAt) Scan();
            if (active > 0 && (panel.IsVisible || hint.IsVisible || now >= sampleAt)) Progress();
        }

        static void Position(Window w)
        {
            Rect area = SystemParameters.WorkArea;
            w.Left = Math.Max(area.Left+6, area.Right-w.ActualWidth-10);
            w.Top = Math.Max(area.Top+6, area.Bottom-w.ActualHeight-10);
        }
        void ShowPanel(bool keep)
        {
            menu.Hide(); hint.Hide();
            if (!keep) ClearSelection();
            offset = wheel = 0;
            fresh.Clear(); UpdateIcon();
            Bind();
            panel.Opacity = 0; panel.Show(); panel.UpdateLayout(); Position(panel);
            panel.Opacity = 1; panel.Activate();
            dirty = true;
        }
        void ShowHint(Entry item, int count)
        {
            hint.Tag = item;
            Text(hint,"Item").Text = item.Name;
            Text(hint,"StatusIcon").Text = item.Active ? "\uE896" : "\uE930";
            var bar = Find<ProgressBar>(hint,"Progress");
            bar.Visibility = Visible(item.Active);
            if (item.Active) PaintProgress(item,bar,Text(hint,"State"),null);
            else Text(hint,"State").Text = (CI.Equals(folder,downloads) ?
                T("Pobieranie zakończone","Download complete") : T("Nowy plik","New file")) +
                (count > 1 ? " ("+count+")" : "");
            Thumbnail(hint,item);
            hint.Opacity = 0; hint.Show(); hint.UpdateLayout(); Position(hint); hint.Opacity = 1;
            hideAt = clock.ElapsedMilliseconds + 4000;
        }

        Draw.Icon[] icons = new Draw.Icon[0];
        string theme;
        [System.Runtime.InteropServices.DllImport("user32.dll")]
        static extern bool DestroyIcon(IntPtr handle);
        static Draw.Icon Arrow(string ink, string rim, string badge)
        {
            using (var bitmap = new Draw.Bitmap(32,32))
            using (var g = Draw.Graphics.FromImage(bitmap))
            using (var pen = new Draw.Pen(Draw.ColorTranslator.FromHtml(ink),1.25f))
            {
                g.SmoothingMode = Draw.Drawing2D.SmoothingMode.AntiAlias;
                g.ScaleTransform(2,2);
                pen.StartCap = pen.EndCap = Draw.Drawing2D.LineCap.Round;
                pen.LineJoin = Draw.Drawing2D.LineJoin.Round;
                g.DrawLine(pen,8,1.7f,8,10);
                g.DrawLines(pen,new[]{new Draw.PointF(4.5f,6.8f),new Draw.PointF(8,10.3f),new Draw.PointF(11.5f,6.8f)});
                g.DrawLines(pen,new[]{new Draw.PointF(2,10.5f),new Draw.PointF(2,13.8f),new Draw.PointF(14,13.8f),new Draw.PointF(14,10.5f)});
                if (badge != null)
                using (var b = new Draw.SolidBrush(Draw.ColorTranslator.FromHtml(rim)))
                {
                    g.FillEllipse(b,9,9,7,7);
                    b.Color = Draw.ColorTranslator.FromHtml(badge);
                    g.FillEllipse(b,10,10,5,5);
                }
                var handle = bitmap.GetHicon();
                try { return (Draw.Icon)Draw.Icon.FromHandle(handle).Clone(); }
                finally { DestroyIcon(handle); }
            }
        }
        void Theme()
        {
            themeAt = clock.ElapsedMilliseconds + 3000;
            const string key = @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize";
            bool light = (int)Registry.GetValue(key,"AppsUseLightTheme",1) == 1;
            bool bar = (int)Registry.GetValue(key,"SystemUsesLightTheme",1) == 1;
            bool contrast = SystemParameters.HighContrast;
            var palette = Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\Accent","AccentPalette",null) as byte[];
            int i = light ? 16 : 4;
            string accent = palette != null && palette.Length >= 20 ?
                String.Format("#{0:X2}{1:X2}{2:X2}",palette[i],palette[i+1],palette[i+2]) : light ? "#005FB8" : "#60CDFF";
            string ink = bar ? "#1B1B1B" : "#FFFFFF", rim = bar ? "#F3F3F3" : "#242424";
            if (contrast)
            {
                ink = "#" + SystemColors.WindowTextColor.ToString().Substring(3);
                rim = "#" + SystemColors.WindowColor.ToString().Substring(3);
            }
            string id = accent + light + bar + contrast + ink + rim;
            if (theme == id) return;
            theme = id;
            var names = "Surface Footer Hover Pressed ControlFill Edge Ink Muted IconInk Rule Outline Accent".Split(' ');
            var colors = (light ? "#F9F9F9 #F3F3F3 #ECECEC #E5E5E5 #FFFFFF #CFCFCF #1B1B1B #5F5F5F #404040 #E5E5E5 #DADADA " :
                "#2C2C2C #272727 #3B3B3B #343434 #353535 #454545 #FFFFFF #C5C5C5 #E5E5E5 #404040 #484848 ").Split(' ');
            colors[11] = accent;
            for (int n=0; n<names.Length; n++)
            {
                var brush = new SolidColorBrush((Color)ColorConverter.ConvertFromString(contrast ? (n < 5 ? rim : ink) : colors[n]));
                brush.Freeze();
                foreach (var w in new[]{panel,menu,viewer,hint}) w.Resources[names[n]] = brush;
            }
            var old = icons;
            icons = new[]{Arrow(ink,rim,null), Arrow(ink,rim,contrast ? ink : bar ? "#0F7B0F" : "#6CCB5F"),
                Arrow(ink,rim,contrast ? ink : bar ? "#9D5D00" : "#FCE100")};
            UpdateIcon();
            foreach (var image in old) image.Dispose();
        }
        void UpdateIcon()
        {
            var next = icons[active > 0 ? 2 : fresh.Count > 0 ? 1 : 0];
            if (icon.Icon != next) icon.Icon = next;
            string title = active > 0 ? T("Pobieranie","Downloading")+" ("+active+")" :
                fresh.Count > 0 ? T("Nowe pliki","New files")+" ("+fresh.Count+")" : "Downloads Tray";
            if (files.Count > 0) title += "\n"+files[0].Name;
            icon.Text = title.Length > 62 ? title.Substring(0,61)+"…" : title;
        }
    }
}
