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
    static class Smoke
    {
        [STAThread]
        static int Main(string[] args)
        {
            try { Tray.RunTests(args[0],args[1]=="pl"); return 0; }
            catch (Exception e) { Console.Error.WriteLine(e); return 1; }
        }
    }
    internal sealed partial class Tray
    {
        internal static void RunTests(string root,bool polish)
        {
            var app = new Application{ShutdownMode=ShutdownMode.OnExplicitShutdown};
            using (var tray = new Tray(polish,root)) tray.CheckTray();
            app.Shutdown();
        }
        static void Check(bool ok,string message)
        {
            if (!ok) throw new Exception(message);
            Console.WriteLine("PASS "+message);
        }
        void WaitFor(Func<bool> ready)
        {
            var timeout = Stopwatch.StartNew();
            while (!ready())
            {
                if (timeout.ElapsedMilliseconds > 12000) throw new TimeoutException();
                panel.Dispatcher.Invoke(DispatcherPriority.ApplicationIdle,new Action(()=>{}));
                Thread.Sleep(10);
            }
        }
        void CheckPlacement()
        {
            string key = @"Software\DownloadsTrayTest-" + Guid.NewGuid().ToString("N");
            string exe = Path.Combine(downloads,"DownloadsTray.exe");
            using (var root = Registry.CurrentUser.CreateSubKey(key))
            try
            {
                using (var other = root.CreateSubKey("101"))
                using (var own = root.CreateSubKey("102"))
                {
                    other.SetValue("ExecutablePath",exe+".other");
                    other.SetValue("UID",1);
                    own.SetValue("ExecutablePath",exe);
                    own.SetValue("UID",2);
                    Check(PlaceIcon(root,exe)==Placement.Pending,"wait for own tray registration");
                    own.SetValue("UID",1);
                    Check(PlaceIcon(root,exe)==Placement.Refresh && Object.Equals(own.GetValue("IsPromoted"),1)
                        && other.GetValue("IsPromoted")==null,"only our icon is placed by the clock");
                    own.DeleteValue("IsPromoted");
                    Check(PlaceIcon(root,exe)==Placement.Ready && own.GetValue("IsPromoted")==null,
                        "preserve a subsequent manual move");
                }
            }
            finally { Registry.CurrentUser.DeleteSubKeyTree(key); }
        }
        void CheckTray()
        {
            Check(new[]{panel,menu,viewer,hint}.All(w=>!w.ShowInTaskbar),"tray only, no taskbar windows");
            CheckPlacement();
            Scan();
            panel.ShowActivated = false; panel.Opacity = 0; panel.Left = -6000; panel.Top = -6000;
            panel.Show(); panel.UpdateLayout();
            Check(Text(panel,"Heading").Text == T("Pobrane","Downloads") && files.Count == 7 && rows.Children.Count >= 3, "localized panel");
            Check(!browser && active == 1 && files[0].Active && Transfer(files[0],false) == null, "partial download excluded");
            Check(Find<ProgressBar>(slots[0],"Progress").IsIndeterminate, "unknown total");
            var part = files[0];
            Progress();
            var t = SampleFor(part);
            t.Total = 20;
            t.Update(10,t.Since+1000);
            PaintProgress(part,Find<ProgressBar>(slots[0],"Progress"),Text(slots[0],"Meta"),null);
            Check(Text(slots[0],"Meta").Text.Contains("50%") && Text(slots[0],"Meta").Text.Contains("~10 s"), "percentage and ETA");
            t.Update(10,t.Changed+5100);
            Check(t.Stalled && t.Rate == 0,"stalled download");
            Btn(menu,"BrowserProgress").RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            Check(browser && File.Exists(Setting("browser-progress")),"opt-in");
            Progress();
            WaitFor(()=>query != null && query.IsCompleted);
            Progress();
            Check(SampleFor(part).Total == 20 && Find<ProgressBar>(slots[0],"Progress").Value == 45,"local Chromium metadata");
            Btn(menu,"BrowserProgress").RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            Check(!browser && !File.Exists(Setting("browser-progress")),"opt-out");
            Check(Decode(files.Single(f=>f.Ext==".png"),680).PixelWidth == 680,"image thumbnail");
            foreach (var f in files.Where(f=>Has(Documents,f.Ext)))
                Check(Decode(f,680).PixelWidth > 0,"document preview "+f.Name);
            Check(ReadText(files.Single(f=>f.Ext==".txt")).Length == 32770,"bounded text");
            WaitFor(()=>cache.Count >= Math.Min(limit-1,5));
            Check(Find<Border>(slots[1],"Thumbnail").Visibility == Visibility.Visible,"async thumbnail");
            var render = Environment.GetEnvironmentVariable("TRAY_TEST_RENDER");
            if (!String.IsNullOrEmpty(render))
            {
                var content = (FrameworkElement)panel.Content;
                content.UpdateLayout();
                var bitmap = new RenderTargetBitmap((int)content.ActualWidth,(int)content.ActualHeight,96,96,PixelFormats.Pbgra32);
                bitmap.Render(content);
                var encoder = new PngBitmapEncoder();
                encoder.Frames.Add(BitmapFrame.Create(bitmap));
                using (var output=File.Create(Path.Combine(render,pl ? "native-pl.png" : "native-en.png"))) encoder.Save(output);
            }
            Toggle(files[1],false,false); Toggle(files[3],true,false);
            var data = Transfer(files[1],false);
            Check(data.GetFileDropList().Count == 3 && ((MemoryStream)data.GetData("Preferred DropEffect")).ToArray()[0] == 1,"multi-file copy");
            Check(((MemoryStream)Transfer(files[1],true).GetData("Preferred DropEffect")).ToArray()[0] == 2,"move drag");
            var dialog = Confirmation(Batch());
            Check(!dialog.ShowInTaskbar && Btn(dialog,"Cancel").IsDefault && Find<ItemsControl>(dialog,"Batch").Items.Count == 3,"tray-only recycle review and default cancellation");
            dialog.Close();
            var path = files[1].Full;
            File.Delete(path);
            Check(Transfer(files[2],false)==null,"changed batch rejected");
            ClearSelection();
            File.Move(part.Full,Path.Combine(folder,"done.xlsx"));
            Scan();
            Check(active == 0 && Find<ProgressBar>(slots[0],"Progress").Visibility == Visibility.Collapsed,"completion resets row");
            var other = Path.Combine(downloads,"Folder");
            ChangeFolder(other);
            Check(files.Count == 31 && scroll.Maximum == files.Count-limit && offset == 0,"folder and scrollbar");
            for (int i=0;i<8;i++)
            {
                SetSort(i);
                Check(files[0].Active && files.Skip(1).Zip(files.Skip(2),(a,b)=>Compare(a,b)<=0).All(x=>x),"sort "+sortNames[i]);
            }
            Toggle(files[1],false,false);
            scroll.Value = scroll.Maximum;
            Toggle(files.Last(),true,false);
            Check(offset > 0 && selected.Count == 30 && Transfer(files.Last(),false).GetFileDropList().Count == 30,"selection across pages");
            var ev = new MouseWheelEventArgs(Mouse.PrimaryDevice,Environment.TickCount,120){RoutedEvent=Mouse.PreviewMouseWheelEvent};
            panel.RaiseEvent(ev);
            Check(ev.Handled && (SystemParameters.WheelScrollLines==0 || offset < scroll.Maximum),"mouse wheel");
            ChangeFolder(downloads);
            Check(offset == 0 && selected.Count == 0 && !File.Exists(Setting("folder.txt")),"folder reset");
            MonitorFolder();
            File.WriteAllText(Path.Combine(folder,"new.part"),"demo");
            WaitFor(()=>dirty); Scan();
            Check(active == 1 && files[0].Name == "new","live folder watcher");
            panel.Hide();
        }
    }
}
