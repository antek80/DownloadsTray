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
        readonly Dictionary<string,Entry> selected = new Dictionary<string,Entry>(CI);
        string anchor;
        bool copied;
        void Heading()
        {
            int n = selected.Count;
            bool feedback = n > 0 && clock.ElapsedMilliseconds < feedbackUntil;
            Text(panel,"Heading").Text = feedback ? (copied ? T("Skopiowano","Copied") : T("Nie udało się skopiować","Copy failed")) :
                n > 0 ? T("Zaznaczono "+n,n+" selected") : CI.Equals(folder,downloads) ? T("Pobrane","Downloads") : new DirectoryInfo(folder).Name;
            Text(panel,"CopyGlyph").Text = feedback && copied ? "\uE73E" : "\uE8C8";
            foreach (string key in new[]{"CopySelection","Trash","ClearSelection"}) Btn(panel,key).Visibility = Visible(n > 0);
            Btn(panel,"Inspect").Visibility = Visible(n == 1);
        }
        void Selection()
        {
            foreach (Grid row in rows.Children)
            {
                var item = (Entry)row.Tag;
                var pick = Find<CheckBox>(row,"Pick");
                bool chosen = selected.ContainsKey(item.Full);
                pick.IsChecked = chosen;
                string tip = chosen ? T("Odznacz plik","Deselect file") : T("Zaznacz plik","Select file");
                pick.ToolTip = tip;
                System.Windows.Automation.AutomationProperties.SetName(pick,tip+" "+item.Name);
                Find<Border>(row,"Highlight").Visibility = Visible(chosen);
            }
            Heading();
        }
        void ClearSelection() { selected.Clear(); anchor = null; feedbackUntil = 0; Selection(); }
        void Toggle(Entry f, bool range, bool add)
        {
            if (f.Active) return;
            if (range)
            {
                int from = files.FindIndex(x=>CI.Equals(x.Full,anchor)), to = files.IndexOf(f);
                if (to < 0) return;
                if (from < 0) { from = to; anchor = f.Full; }
                if (!add) selected.Clear();
                for (int i=Math.Min(from,to); i<=Math.Max(from,to); i++)
                    if (!files[i].Active) selected[files[i].Full] = files[i];
            }
            else
            {
                if (!selected.Remove(f.Full)) selected.Add(f.Full,f);
                anchor = selected.Count == 0 ? null : f.Full;
            }
            feedbackUntil = 0;
            Selection();
        }
        void ActionFor(Entry f,bool picker)
        {
            if (dragging) return;
            var keys = Keyboard.Modifiers;
            bool shift = keys.HasFlag(ModifierKeys.Shift), ctrl = keys.HasFlag(ModifierKeys.Control);
            if (picker || shift || ctrl || selected.Count > 0) Toggle(f,shift,ctrl);
            else Open(f,false);
        }
        bool Current(Entry f)
        {
            if (f == null || f.Active) return false;
            var file = new FileInfo(f.Full);
            return file.Exists && CI.Equals(file.DirectoryName,folder) && file.CreationTimeUtc == f.Created;
        }
        Entry[] Batch()
        {
            return files.Where(f=>selected.ContainsKey(f.Full)).Select(f=>selected[f.Full]).ToArray();
        }
        DataObject Transfer(Entry f,bool move)
        {
            if (!Current(f)) return null;
            bool group = selected.ContainsKey(f.Full);
            var batch = group ? Batch() : new[]{f};
            if ((group && batch.Length != selected.Count) || !batch.All(Current)) return null;
            var paths = new System.Collections.Specialized.StringCollection();
            paths.AddRange(batch.Select(x=>x.Full).ToArray());
            var data = new DataObject();
            data.SetFileDropList(paths);
            data.SetData("Preferred DropEffect",new MemoryStream(BitConverter.GetBytes((int)(move ? DragDropEffects.Move : DragDropEffects.Copy))),false);
            return data;
        }
        void Copy()
        {
            if (selected.Count == 0) return;
            var data = Transfer(selected.Values.First(),false);
            copied = false;
            try { if (data != null) { Clipboard.SetDataObject(data,true); copied = true; } }
            catch (System.Runtime.InteropServices.COMException) { }
            feedbackUntil = clock.ElapsedMilliseconds+1600;
            Heading();
        }
        static bool CanOpen(Entry f)
        {
            return !f.Active && Has("txt pdf docx xlsx pptx odt ods odp csv jpg jpeg webp png gif bmp heic avif mp3 wav mp4 mov m4a mkv webm zip",f.Ext);
        }
        void Open(Entry f,bool reveal)
        {
            panel.Hide();
            try
            {
                if (f == null) Process.Start("explorer.exe","\""+folder+"\"");
                else if (File.Exists(f.Full))
                {
                    if (reveal || !CanOpen(f)) Process.Start("explorer.exe","/select,\""+f.Full+"\"");
                    else if (Current(f)) Process.Start(new ProcessStartInfo(f.Full){UseShellExecute=true});
                }
            }
            catch { MessageBox.Show(T("Nie można otworzyć pliku lub folderu.","Unable to open the file or folder."),"Downloads Tray"); }
        }
        Window Confirmation(Entry[] batch)
        {
            var dialog = Load<Window>("Confirm");
            if (panel.IsVisible) dialog.Owner = panel;
            foreach (object key in panel.Resources.Keys) if (key is string) dialog.Resources[key] = panel.Resources[key];
            int n = batch.Length;
            Text(dialog,"Question").Text = T(n == 1 ? "Przenieść plik do Kosza?" :
                "Przenieść "+n+(n%10 >= 2 && n%10 <= 4 && (n%100 < 12 || n%100 > 14) ? " pliki" : " plików")+" do Kosza?",
                n == 1 ? "Move this file to the Recycle Bin?" : "Move "+n+" files to the Recycle Bin?");
            Text(dialog,"Location").Text = folder;
            Text(dialog,"Location").ToolTip = folder;
            foreach (var f in batch)
            {
                var row = rows.Children.Cast<Grid>().FirstOrDefault(r=>CI.Equals(((Entry)r.Tag).Full,f.Full));
                var picture = row == null ? null : Find<Border>(row,"Thumbnail").Background;
                Find<ItemsControl>(dialog,"Batch").Items.Add(new {Name=f.Name,Details=Details(f),Picture=picture,Glyph=picture == null ? Glyph(f) : ""});
            }
            dialog.ContentRendered += delegate { Btn(dialog,"Cancel").Focus(); };
            Btn(dialog,"Cancel").Click += delegate { dialog.DialogResult = false; };
            Btn(dialog,"Recycle").Click += delegate { dialog.DialogResult = true; };
            return dialog;
        }
        bool Recyclable(Entry f)
        {
            return Current(f) && (File.GetAttributes(f.Full) & (FileAttributes)0x441400) == 0;
        }
        void Recycle()
        {
            if (modal || dragging || selected.Count == 0 || test) return;
            var batch = Batch();
            if (batch.Length != selected.Count) return;
            modal = true;
            try
            {
                if (folder.StartsWith(@"\\") || new DriveInfo(Path.GetPathRoot(folder)).DriveType != DriveType.Fixed ||
                    !batch.All(Recyclable))
                {
                    MessageBox.Show(panel,T("Do Kosza można przenieść tylko gotowe pliki na lokalnym dysku stałym.",
                        "Only completed local files on fixed drives can be recycled."),"Downloads Tray");
                    return;
                }
                if (Confirmation(batch).ShowDialog() != true) return;
                if (!batch.All(Recyclable)) throw new IOException();
                foreach (var f in batch)
                {
                    if (!Recyclable(f)) throw new IOException();
                    Microsoft.VisualBasic.FileIO.FileSystem.DeleteFile(f.Full, Microsoft.VisualBasic.FileIO.UIOption.AllDialogs,
                        Microsoft.VisualBasic.FileIO.RecycleOption.SendToRecycleBin, Microsoft.VisualBasic.FileIO.UICancelOption.ThrowException);
                }
            }
            catch (OperationCanceledException) { }
            catch { MessageBox.Show(panel,T("Nie udało się przenieść wszystkich plików do Kosza.","Some files could not be recycled."),"Downloads Tray"); }
            finally { modal = false; Scan(true); }
        }
        void WirePanel()
        {
            panel.Deactivated += delegate { if (!modal && !dragging) { panel.Hide(); closed = clock.ElapsedMilliseconds; } };
            hint.MouseLeftButtonUp += delegate { ShowPanel(false); };
            Btn(panel,"Folder").Click += delegate { Open(null,false); };
            Btn(panel,"Trash").Click += delegate { Recycle(); };
            Btn(panel,"ClearSelection").Click += delegate { ClearSelection(); };
            Btn(panel,"CopySelection").Click += delegate { Copy(); };
            Btn(panel,"Inspect").Click += delegate { ViewSelected(); };
            Find<DockPanel>(panel,"Header").PreviewMouseRightButtonUp += (s,e) => { e.Handled = true; Options(false); };
            scroll.ValueChanged += delegate { if (!syncing) Move((int)Math.Round(scroll.Value)); };
            panel.PreviewMouseWheel += (s,e) => {
                if (scroll.Maximum == 0) return;
                e.Handled = true;
                if (wheel*e.Delta < 0) wheel = 0;
                int lines = SystemParameters.WheelScrollLines;
                wheel += e.Delta*(lines < 0 ? limit : Math.Min(lines,limit));
                Move(offset-wheel/120);
                wheel %= 120;
            };
            panel.PreviewKeyDown += (s,e) => {
                var key = e.Key == Key.System ? e.SystemKey : e.Key;
                e.Handled = true;
                switch (key)
                {
                    case Key.Up: Move(offset-1); break;
                    case Key.Down: Move(offset+1); break;
                    case Key.Home: Move(0); break;
                    case Key.End: Move((int)scroll.Maximum); break;
                    case Key.PageUp: Move(offset-limit); break;
                    case Key.PageDown: Move(offset+limit); break;
                    case Key.Delete: if (!e.IsRepeat) Recycle(); break;
                    case Key.Space: if (!e.IsRepeat) ViewSelected(); break;
                    case Key.Escape: if (selected.Count > 0) ClearSelection(); else panel.Hide(); break;
                    case Key.Apps: Options(true); break;
                    case Key.F10: if (Keyboard.Modifiers == ModifierKeys.Shift) Options(true); else e.Handled = false; break;
                    case Key.C: if (Keyboard.Modifiers == ModifierKeys.Control) Copy(); else e.Handled = false; break;
                    case Key.A:
                        if (Keyboard.Modifiers != ModifierKeys.Control) { e.Handled = false; break; }
                        ClearSelection();
                        foreach (var f in files.Skip(offset).Take(limit)) if (!f.Active) selected[f.Full] = f;
                        anchor = selected.Keys.FirstOrDefault();
                        Selection(); break;
                    default: e.Handled = false; break;
                }
            };
            WireViewer();
        }
    }
}
