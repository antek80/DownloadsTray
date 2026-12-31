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
        void Labels()
        {
            bool custom = !CI.Equals(folder,downloads);
            Text(panel,"FolderText").Text = Text(menu,"OpenFolderText").Text = custom ?
                T("Otwórz folder","Open folder") : T("Otwórz folder Pobrane","Open Downloads folder");
            Text(panel,"Heading").ToolTip = Btn(panel,"Folder").ToolTip = Btn(menu,"OpenFolder").ToolTip = folder;
            Btn(menu,"ResetFolder").Visibility = Visible(custom);
            Text(menu,"RecentText").Text = sort != 0 ? T("Pokaż listę plików","Show file list") :
                custom ? T("Ostatnie pliki","Recent files") : T("Ostatnio pobrane","Recent downloads");
            Text(menu,"SortSummary").Text = sortLabels[sort];
            foreach (Button b in Find<StackPanel>(menu,"SortChoices").Children)
                ((StackPanel)b.Content).Children[0].Visibility = (int)b.Tag == sort ? Visibility.Visible : Visibility.Hidden;
            Heading();
        }
        void PlaceMenu(Point at)
        {
            menu.UpdateLayout();
            var area = SystemParameters.WorkArea;
            menu.Left = Math.Max(area.Left+8,Math.Min(at.X,area.Right-menu.ActualWidth-8));
            menu.Top = Math.Max(area.Top+8,Math.Min(at.Y,area.Bottom-menu.ActualHeight-8));
        }
        void SortOptions(bool show)
        {
            Find<StackPanel>(menu,"MainOptions").Visibility = Visible(!show);
            Find<StackPanel>(menu,"SortOptions").Visibility = Visible(show);
            if (!menu.IsVisible) return;
            PlaceMenu(new Point(menu.Left,menu.Top));
            if (show) Find<StackPanel>(menu,"SortChoices").Children[sort].Focus();
            else Btn(menu,"SortBy").Focus();
        }
        bool fromPanel;
        void Options(bool keyboard)
        {
            hint.Hide();
            fromPanel = panel.IsVisible;
            var cursor = Forms.Cursor.Position;
            var pt = keyboard ? panel.PointToScreen(new Point(32,40)) : new Point(cursor.X,cursor.Y);
            Text(menu,"HintGlyph").Visibility = hints ? Visibility.Visible : Visibility.Hidden;
            Text(menu,"BrowserGlyph").Visibility = browser ? Visibility.Visible : Visibility.Hidden;
            Text(menu,"LoginGlyph").Visibility = File.Exists(LoginLink) ? Visibility.Visible : Visibility.Hidden;
            panel.Hide();
            SortOptions(false);
            menu.Opacity = 0; menu.Show();
            var at = PresentationSource.FromVisual(menu).CompositionTarget.TransformFromDevice.Transform(pt);
            PlaceMenu(new Point(at.X-20,at.Y+4));
            menu.Opacity = 1; menu.Activate();
            if (keyboard) Btn(menu,"ChooseFolder").Focus();
        }
        void ChangeFolder(string path)
        {
            path = new DirectoryInfo(path).FullName;
            if (CI.Equals(path,folder)) return;
            using (var probe = Directory.EnumerateFiles(path).GetEnumerator()) probe.MoveNext();
            Save("folder.txt",CI.Equals(path,downloads) ? null : path);
            folder = path;
            firstScan = true; offset = wheel = 0;
            hint.Hide(); fresh.Clear(); ClearSelection(); ResetTransfers();
            if (!test) MonitorFolder();
            Labels(); Scan(true);
        }
        void Choose(bool reset)
        {
            menu.Hide(); modal = true;
            try
            {
                if (reset) ChangeFolder(downloads);
                else using (var picker = new Forms.FolderBrowserDialog { Description=T("Wybierz folder…","Choose folder…"), SelectedPath=folder })
                    if (picker.ShowDialog() == Forms.DialogResult.OK) ChangeFolder(picker.SelectedPath);
            }
            catch { MessageBox.Show(T("Nie można otworzyć lub zapamiętać folderu.","Cannot open or save this folder."),"Downloads Tray"); }
            finally { modal = false; }
            ShowPanel(false);
        }
        void SetSort(int mode)
        {
            Save("sort.txt",mode == 0 ? null : sortNames[mode]);
            sort = mode; offset = wheel = 0; Labels(); Scan(true);
        }
        void WireMenu()
        {
            for (int i=0; i<sortLabels.Length; i++)
            {
                int index = i;
                var check = new TextBlock { Text="\uE73E",FontFamily=new FontFamily("Segoe Fluent Icons"),FontSize=16,Margin=new Thickness(10,0,12,0) };
                check.SetResourceReference(TextBlock.ForegroundProperty,"Accent");
                var block = new StackPanel { Orientation=Orientation.Horizontal };
                block.Children.Add(check);
                block.Children.Add(new TextBlock { Text=sortLabels[i] });
                var choice = new Button { Height=34, Tag=i, Content=block };
                choice.Click += delegate { menu.Hide(); SetSort(index); ShowPanel(fromPanel); };
                Find<StackPanel>(menu,"SortChoices").Children.Add(choice);
            }
            menu.Deactivated += delegate { menu.Hide(); };
            menu.PreviewKeyDown += (s,e) => {
                if ((e.Key == Key.Escape || e.Key == Key.Left) && Find<StackPanel>(menu,"SortOptions").IsVisible) SortOptions(false);
                else if (e.Key == Key.Right && Btn(menu,"SortBy").IsKeyboardFocused) SortOptions(true);
                else if (e.Key == Key.Escape) menu.Hide();
                else return;
                e.Handled = true;
            };
            Btn(menu,"SortBy").Click += delegate { SortOptions(true); };
            Btn(menu,"SortBack").Click += delegate { SortOptions(false); };
            Btn(menu,"ChooseFolder").Click += delegate { Choose(false); };
            Btn(menu,"ResetFolder").Click += delegate { Choose(true); };
            Btn(menu,"Recent").Click += delegate { ShowPanel(false); };
            Btn(menu,"OpenFolder").Click += delegate { menu.Hide(); Open(null,false); };
            Btn(menu,"Hint").Click += delegate {
                menu.Hide();
                string path = Path.Combine(Root,"bez-podgladu");
                if (hints) File.WriteAllText(path,""); else File.Delete(path);
                hints = !hints;
            };
            Btn(menu,"BrowserProgress").Click += delegate {
                menu.Hide(); Save("browser-progress",browser ? null : ""); browser = !browser; ResetTransfers();
            };
            Btn(menu,"Login").Click += delegate {
                menu.Hide();
                if (File.Exists(LoginLink)) File.Delete(LoginLink);
                else
                {
                    dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell"));
                    dynamic link = shell.CreateShortcut(LoginLink);
                    link.TargetPath = Forms.Application.ExecutablePath;
                    link.Arguments = "-Login";
                    link.WorkingDirectory = Root;
                    link.Description = "Downloads Tray";
                    link.Save();
                }
            };
            Btn(menu,"ExitApp").Click += delegate { menu.Hide(); Quit(); };
        }
    }
}
