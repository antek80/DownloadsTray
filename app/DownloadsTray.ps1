using namespace System.Windows
using namespace System.Windows.Threading
using namespace System.Windows.Forms
using namespace System.IO
#requires -Version 7.2
param(
    [string]$TestFolder, [switch]$Login, [switch]$SetStartup, [switch]$ExitApp,
    [ValidateSet('auto','pl','en')][string]$Language='auto'
)
$ErrorActionPreference='Stop'
$test=[bool]$TestFolder
$root=$PSScriptRoot
$polish=$Language -eq 'pl' -or ($Language -eq 'auto' -and [Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName -eq 'pl')
$en=@{
    'Opcje pobierania'='Download options'
    'Podgląd pobierania'='Download preview'
    'Ostatnio pobrane'='Recent downloads'
    'Otwórz folder Pobrane'='Open Downloads folder'
    'Pokazuj krótki podgląd'='Show download previews'
    'Uruchamiaj przy logowaniu'='Start at sign-in'
    'Zakończ'='Quit'
    'Wyczyść zaznaczenie (Esc)'='Clear selection (Esc)'
    'Kopiuj zaznaczone pliki'='Copy selected files'
    'Pokaż w folderze'='Show in folder'
    'Zaznacz plik'='Select file'
    'Odznacz plik'='Deselect file'
    'Tu pojawią się pobrane pliki'='Your downloads will appear here'
    'Pobrane'='Downloads'
    'Opcje'='Options'
}
function Read-View([string]$name){
    $markup=[File]::ReadAllText((Join-Path $root $name))
    if(!$polish){
        foreach($key in ($en.Keys | Sort-Object Length -Descending)){
            $markup=$markup.Replace($key,$en[$key])
        }
    }
    return $markup
}
function Localize([string]$key){if($polish){return $key};return $en[$key]}
function Save-Failure($failure) {
    try { [File]::WriteAllText("$root\blad.txt",("$(Get-Date -Format s) "+$failure.Exception.Message+[Environment]::NewLine+$failure.ScriptStackTrace)) } catch {}
}
trap {if($test){throw $_};Save-Failure $_;exit 1}
$link=Join-Path ([Environment]::GetFolderPath('Startup')) 'Downloads Tray.lnk'
function Set-LoginShortcut {
    $shell=New-Object -ComObject WScript.Shell
    $shortcut=$shell.CreateShortcut($link)
    $shortcut.TargetPath="$PSHOME\pwsh.exe"
    $shortcut.Arguments='-NoLogo -NoProfile -STA -WindowStyle Hidden -File "'+$root+'\DownloadsTray.ps1" -Login'
    $shortcut.WorkingDirectory=$root
    $shortcut.WindowStyle=7
    $shortcut.IconLocation="$root\DownloadsTray.ico,0"
    $shortcut.Description='Downloads Tray'
    $shortcut.Save()
}
if($SetStartup -and !$test){Set-LoginShortcut;exit 0}
$signalName='Local\DownloadsTray.PS.1'
if($test){$signalName+='.Test.'+[guid]::NewGuid().ToString('N')}
$stopName=$signalName+'.Stop'
if($ExitApp){
    $event=$null
    if([Threading.EventWaitHandle]::TryOpenExisting($stopName,[ref]$event)){
        [void]$event.Set()
        $event.Dispose()
    }
    exit 0
}
$first=$false
$signal=[Threading.EventWaitHandle]::new($false,[Threading.EventResetMode]::AutoReset,$signalName,[ref]$first)
if(!$first) {if(!$Login){[void]$signal.Set()};exit 0}
$stopSignal=[Threading.EventWaitHandle]::new($false,[Threading.EventResetMode]::AutoReset,$stopName)
Add-Type -AssemblyName System.Windows.Forms,PresentationFramework,PresentationCore,WindowsBase,System.Drawing
$folder=if($test){[Path]::GetFullPath($TestFolder)}else{
    $key=[Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders')
    try{$key.GetValue('{374DE290-123F-4565-9164-39C4925E467B}',(Join-Path $env:USERPROFILE 'Downloads'))}finally{$key.Close()}
}
$hideFile=Join-Path $root 'bez-podgladu'
function New-TrayGlyph([string]$ink,[string]$badge,[string]$rim,[int]$pixels=32) {
    $bmp=[Drawing.Bitmap]::new($pixels,$pixels)
    $gfx=[Drawing.Graphics]::FromImage($bmp)
    $pen=[Drawing.Pen]::new([Drawing.ColorTranslator]::FromHtml($ink),1.25)
    $stream=[MemoryStream]::new()
    $out=[MemoryStream]::new()
    $bw=[BinaryWriter]::new($out)
    try{
        $gfx.SmoothingMode='AntiAlias'
        $gfx.PixelOffsetMode='Half'
        $gfx.ScaleTransform($pixels/16.0,$pixels/16.0)
        $pen.StartCap='Round';$pen.EndCap='Round';$pen.LineJoin='Round'
        $gfx.DrawLine($pen,[single]8,[single]1.7,[single]8,[single]10.1)
        $gfx.DrawLines($pen,[Drawing.PointF[]]@([Drawing.PointF]::new(4.5,6.8),[Drawing.PointF]::new(8,10.3),[Drawing.PointF]::new(11.5,6.8)))
        $gfx.DrawLines($pen,[Drawing.PointF[]]@([Drawing.PointF]::new(2,10.5),[Drawing.PointF]::new(2,13.8),[Drawing.PointF]::new(14,13.8),[Drawing.PointF]::new(14,10.5)))
        if($badge){
            $fill=[Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml($rim))
            try{
                $gfx.FillEllipse($fill,[single]9,[single]9,[single]7,[single]7)
                $fill.Color=[Drawing.ColorTranslator]::FromHtml($badge)
                $gfx.FillEllipse($fill,[single]10,[single]10,[single]5,[single]5)
            }finally{$fill.Dispose()}
        }
        $bmp.Save($stream,[Drawing.Imaging.ImageFormat]::Png)
        $bw.Write([byte[]](0,0,1,0,1,0,$pixels,$pixels,0,0,1,0,32,0))
        $bw.Write([int]$stream.Length);$bw.Write([int]22);$bw.Write($stream.ToArray());$bw.Flush();$out.Position=0
        $result=[Drawing.Icon]::new($out)
        try{return $result.Clone()}finally{$result.Dispose()}
    }finally{$stream.Dispose();$bw.Dispose();$out.Dispose();$pen.Dispose();$gfx.Dispose();$bmp.Dispose()}
}
$tray=[NotifyIcon]::new()
$tray.Text='Downloads Tray'
$icons=@()
$themeCache=@{key='';next=[datetime]::MinValue}
function Update-Theme {
    $themeCache.next=[datetime]::UtcNow.AddSeconds(3)
    $personal='HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
    $light=[Microsoft.Win32.Registry]::GetValue($personal,'AppsUseLightTheme',1) -eq 1
    $lightBar=[Microsoft.Win32.Registry]::GetValue($personal,'SystemUsesLightTheme',1) -eq 1
    $palette=[Microsoft.Win32.Registry]::GetValue('HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\Accent','AccentPalette',$null)
    $contrast=[SystemParameters]::HighContrast
    $accent=if($light){'#005FB8'}else{'#60CDFF'}
    if($palette.Length -ge 20){
        $offset=if($light){16}else{4}
        $accent='#{0:X2}{1:X2}{2:X2}' -f $palette[$offset],$palette[$offset+1],$palette[$offset+2]
    }
    $key="$light,$lightBar,$accent,$contrast"
    if($themeCache.key -eq $key){return}
    if($light){
        $colors=@{Surface='#F9F9F9';Footer='#F3F3F3';Edge='#CFCFCF';Ink='#1B1B1B';Muted='#5F5F5F';IconInk='#404040';Rule='#E5E5E5';Hover='#ECECEC';Pressed='#E5E5E5';ControlFill='#FFFFFF';Outline='#DADADA';Accent=$accent}
    }else{
        $colors=@{Surface='#2C2C2C';Footer='#272727';Edge='#454545';Ink='#FFFFFF';Muted='#C5C5C5';IconInk='#E5E5E5';Rule='#404040';Hover='#3B3B3B';Pressed='#343434';ControlFill='#353535';Outline='#484848';Accent=$accent}
    }
    if($lightBar){$ink='#1B1B1B';$rim='#F3F3F3';$ready='#0F7B0F';$busy='#9D5D00'}
    else{$ink='#FFFFFF';$rim='#242424';$ready='#6CCB5F';$busy='#FCE100'}
    if($contrast){
        $ink=[System.Windows.SystemColors]::WindowTextColor.ToString().Remove(1,2)
        $rim=[System.Windows.SystemColors]::WindowColor.ToString().Remove(1,2)
        $ready=$busy=$ink
        foreach($name in @($colors.Keys)){$colors[$name]=if($name -in 'Surface','Footer','Hover','Pressed','ControlFill'){$rim}else{$ink}}
    }
    foreach($name in $colors.Keys){
        $brush=[Media.BrushConverter]::new().ConvertFromString($colors[$name])
        $brush.Freeze()
        foreach($window in $panel,$preview,$menu){$window.Resources[$name]=$brush}
    }
    $old=$script:icons
    $script:icons=@((New-TrayGlyph $ink '' $rim);(New-TrayGlyph $ink $ready $rim);(New-TrayGlyph $ink $busy $rim))
    $tray.Icon=$script:icons[$state.style]
    foreach($i in $old){$i.Dispose()}
    $themeCache.key=$key
}
$panel=[Markup.XamlReader]::Parse((Read-View 'Panel.xaml'))
$preview=[Markup.XamlReader]::Parse((Read-View 'Preview.xaml'))
$rowMarkup=Read-View 'File.xaml'
$menu=[Markup.XamlReader]::Parse((Read-View 'Options.xaml'))
$rows=$panel.FindName('Rows')
$empty=$panel.FindName('Empty')
$state=@{files=$null;fresh=@{};items=@();first=$true;until=[datetime]::MinValue;closed=[datetime]::MinValue;style=0;exit=$false;error=$false;next=[datetime]::MinValue;preview=![File]::Exists($hideFile);dirty=$true}
function Set-Position($win) {
    $area=[SystemParameters]::WorkArea
    $win.Left=$area.Right-$win.Width-12
    $win.Top=[math]::Max($area.Top+6,$area.Bottom-$win.ActualHeight-10)
}
function Show-View($win) {
    $win.Opacity=0
    $win.Show()
    $win.UpdateLayout()
    Set-Position $win
    $win.Opacity=1
}
function Show-Hint($item,$number) {

    $label=if($item.Active){'Pobieranie…'}else{'Pobieranie zakończone'}
    if(!$polish){$label=if($item.Active){'Downloading…'}else{'Download complete'}}
    if($number -gt 1){$label+=" ($number)"}

    $preview.FindName('StatusIcon').Text=if($item.Active){[char]0xE896}else{[char]0xE930}
    $preview.FindName('State').Text=$label

    $preview.FindName('Item').Text=$item.Name
    Show-View $preview
    $state.until=[datetime]::UtcNow.AddSeconds(4)
}
function Open-Item($entry,[bool]$reveal) {
    $panel.Hide()
    try{
        if(!$entry){[void][Diagnostics.Process]::Start('explorer.exe',('"{0}"' -f $folder));return}
        if(![File]::Exists($entry.Path)){return}
        if($reveal -or $entry.Active -or $entry.Name -notmatch '\.(txt|pdf|docx|xlsx|pptx|odt|ods|odp|csv|jpg|jpeg|webp|png|gif|bmp|heic|avif|mp3|wav|mp4|mov|m4a|mkv|webm|zip)$'){
            [void][Diagnostics.Process]::Start('explorer.exe',('/select,"{0}"' -f $entry.Path))
        }else{
            $info=[Diagnostics.ProcessStartInfo]::new()
            $info.FileName=$entry.Path;$info.UseShellExecute=$true;$info.Verb='open'
            [void][Diagnostics.Process]::Start($info)
        }
    }catch{
        $message=if($polish){'Nie można otworzyć pliku lub folderu.'}else{'Unable to open the file or folder.'}
        [void][System.Windows.MessageBox]::Show($message,'Downloads Tray')
    }
}
function Format-Details($entry){
    $size=[double]$entry.Size;$i=0
    while($size -ge 1024 -and $i -lt 4){$size/=1024;$i++}
    $text=$size.ToString('0.#')+' '+@('B','KB','MB','GB','TB')[$i]
    if($entry.Active){if(!$polish){return "Downloading  ·  $text"};return "Pobieranie  ·  $text"}
    $day=$entry.Time.ToLocalTime()
    $when=if($day.Date -eq [datetime]::Today){'dzisiaj, '+$day.ToString('HH:mm')}elseif($day.Date -eq [datetime]::Today.AddDays(-1)){'wczoraj, '+$day.ToString('HH:mm')}else{$day.ToString('d MMM yyyy')}
    if(!$polish){$when=$when.Replace('dzisiaj, ','today, ').Replace('wczoraj, ','yesterday, ')}
    return "$text  ·  $when"
}
$gesture=@{button=$null;point=$null;dragging=$false}
$selection=@{paths=@{};anchor=$null}
$feedback=@{until=[datetime]::MinValue;message='';paths=''}
function Update-Heading {
    $count=$selection.paths.Count
    $active=$count -and [datetime]::UtcNow -lt $feedback.until
    $panel.FindName('Heading').Text=if($active){$feedback.message}elseif($count -and !$polish){"$count selected"}elseif($count){"Zaznaczono $count"}else{Localize 'Pobrane'}
    $panel.FindName('CopyGlyph').Text=if($active -and $feedback.ok){[char]0xE73E}else{[char]0xE8C8}
    $visibility=if($count){'Visible'}else{'Collapsed'}
    $panel.FindName('CopySelection').Visibility=$visibility
    $panel.FindName('ClearSelection').Visibility=$visibility
}
function Update-Selection {
    $paths=''
    foreach($row in $rows.Children){
        $check=$row.Tag.Pick
        $chosen=$selection.paths.ContainsKey($check.Tag.Path)
        if($chosen){$paths+='|'+$check.Tag.Path}
        if($row.Tag.Selected -eq $chosen -and $check.IsChecked -eq $chosen){continue}
        $row.Tag.Selected=$chosen
        $check.IsChecked=$chosen
        $check.ToolTip=if($chosen){Localize 'Odznacz plik'}else{Localize 'Zaznacz plik'}
        $row.Tag.Highlight.Visibility=if($chosen){'Visible'}else{'Collapsed'}
    }
    if($feedback.paths -ne $paths){$feedback.paths=$paths;$feedback.until=[datetime]::MinValue}
    Update-Heading
}
function Clear-FileSelection {
    $selection.paths.Clear()
    $selection.anchor=$null
    Update-Selection
}
function Select-VisibleFiles {
    $selection.paths.Clear()
    $selection.anchor=$null
    foreach($item in $state.items){
        if(!$item.Active){
            $selection.paths[$item.Path]=$true
            if(!$selection.anchor){$selection.anchor=$item.Path}
        }
    }
    Update-Selection
}
function Switch-SelectedFile($entry,[bool]$range,[bool]$add){
    if(!$entry -or $entry.Active){return}
    $path=$entry.Path
    if($range){
        $visible=@(foreach($item in $state.items){if(!$item.Active){$item.Path}})
        $from=[array]::IndexOf($visible,$selection.anchor)
        $to=[array]::IndexOf($visible,$path)
        if($to -lt 0){return}
        if($from -lt 0){$from=$to;$selection.anchor=$path}
        if(!$add){$selection.paths.Clear()}
        foreach($i in $from..$to){$selection.paths[$visible[$i]]=$true}
    }else{
        if($selection.paths.ContainsKey($path)){$selection.paths.Remove($path)}
        else{$selection.paths[$path]=$true}
        $selection.anchor=if($selection.paths.Count){$path}else{$null}
    }
    Update-Selection
}
function Invoke-RowAction($entry,[bool]$picker,[System.Windows.Input.ModifierKeys]$keys){
    if($gesture.dragging){return}
    $ctrl=($keys -band [System.Windows.Input.ModifierKeys]::Control) -ne 0
    $shift=($keys -band [System.Windows.Input.ModifierKeys]::Shift) -ne 0
    if($picker -or $ctrl -or $shift -or $selection.paths.Count){
        Switch-SelectedFile $entry $shift $ctrl
    }else{Open-Item $entry $false}
}
function New-FileTransfer($entry,[bool]$move) {
    if(!$entry -or $entry.Active -or ![File]::Exists($entry.Path)){return}
    $files=[System.Collections.Specialized.StringCollection]::new()
    if($selection.paths.ContainsKey($entry.Path)){
        foreach($item in $state.items){
            if(!$item.Active -and $selection.paths.ContainsKey($item.Path)){
                if(![File]::Exists($item.Path)){return}
                [void]$files.Add($item.Path)
            }
        }
        if(!$files.Count -or $files.Count -ne $selection.paths.Count){return}
    }else{[void]$files.Add($entry.Path)}
    $data=[System.Windows.DataObject]::new()
    $data.SetFileDropList($files)
    $effect=if($move){[System.Windows.DragDropEffects]::Move}else{[System.Windows.DragDropEffects]::Copy}
    $preferred=[MemoryStream]::new([BitConverter]::GetBytes([int]$effect))
    $data.SetData('Preferred DropEffect',$preferred,$false)
    [pscustomobject]@{Data=$data;Effect=$effect}
}
function Write-FileClipboard($data){
    [System.Windows.Clipboard]::SetDataObject($data,$true)
}
function Copy-SelectedFiles {
    if(!$selection.paths.Count -or $gesture.dragging){return}
    $feedback.ok=$false
    try {
        $firstSelected=$state.items | Where-Object {$selection.paths.ContainsKey($_.Path)} | Select-Object -First 1
        $transfer=New-FileTransfer $firstSelected $false
        if(!$transfer){
            $feedback.message=if($polish){'Brak pliku w folderze'}else{'File no longer available'}
            $state.stamp=$null
        }else{
            Write-FileClipboard $transfer.Data
            $feedback.ok=$true
            $feedback.message=if($polish){"Skopiowano $($selection.paths.Count)"}else{"Copied $($selection.paths.Count)"}
        }
    }catch{
        $feedback.message=if($polish){'Nie udało się skopiować'}else{'Could not copy files'}
    }
    $feedback.until=[datetime]::UtcNow.AddSeconds(1.7)
    Update-Heading
}
function Test-DragDistance($start,$current) {
    return ([math]::Abs($current.X-$start.X) -ge [SystemParameters]::MinimumHorizontalDragDistance -or
            [math]::Abs($current.Y-$start.Y) -ge [SystemParameters]::MinimumVerticalDragDistance)
}
function Send-FileDrop($button,$transfer){
    if([System.Windows.Input.Mouse]::LeftButton -ne 'Pressed'){return [System.Windows.DragDropEffects]::None}
    return [System.Windows.DragDrop]::DoDragDrop($button,$transfer.Data,$transfer.Effect)
}
function Start-FileDrag($button,[bool]$move){
    $gesture.dragging=$true
    $gesture.button=$null
    try {
        $button.ReleaseMouseCapture()
        $transfer=New-FileTransfer $button.Tag $move
        if(!$transfer){$state.stamp=$null;return}
        $panel.Hide()
        [void](Send-FileDrop $button $transfer)
    }catch{Save-Failure $_}
    finally{
        $gesture.dragging=$false
        $state.stamp=$null
    }
}
function Enable-FileDrag($button){
    $button.Add_PreviewMouseLeftButtonDown({
        if(!$gesture.dragging -and !$this.Tag.Active){
            $gesture.point=$_.GetPosition($panel)
            $gesture.button=$this
        }
    })
    $button.Add_PreviewMouseMove({
        if($gesture.dragging -or $gesture.button -ne $this){return}
        if($_.LeftButton -ne 'Pressed'){$gesture.button=$null;return}
        if(Test-DragDistance $gesture.point ($_.GetPosition($panel))){
            $_.Handled=$true
            $move=([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Shift) -ne 0
            Start-FileDrag $this $move
        }
    })
    $button.Add_PreviewMouseLeftButtonUp({$gesture.button=$null})
    $button.Add_LostMouseCapture({if($gesture.button -eq $this){$gesture.button=$null}})
}
$dragTip=if($polish){
    'Ctrl + klik wybiera pliki. Shift + klik zaznacza zakres.'+[Environment]::NewLine+'Przeciągnij, aby skopiować. Shift + przeciągnięcie przenosi.'
}else{
    'Ctrl+click to select, Shift+click for a range.'+[Environment]::NewLine+'Drag to copy or Shift+drag to move.'
}
# The panel shows at most eight rows. Bind events once per slot and keep
# the current file on the control, never in a closure from an earlier scan.
$slots=[Collections.Generic.List[object]]::new(8)
function New-FileRow {
    $row=[Markup.XamlReader]::Parse($rowMarkup)
    $ui=@{Selected=$null;Day=$null}
    foreach($part in 'FileName','Ext','Meta','FileBtn','Pick','SelectBtn','Highlight'){
        $ui[$part]=$row.FindName($part)
    }
    $row.Tag=$ui
    Enable-FileDrag $ui.FileBtn
    $ui.Pick.Add_Click({Invoke-RowAction $this.Tag $true ([System.Windows.Input.Keyboard]::Modifiers)})
    $ui.FileBtn.Add_Click({Invoke-RowAction $this.Tag $false ([System.Windows.Input.Keyboard]::Modifiers)})
    $ui.SelectBtn.Add_Click({Open-Item $this.Tag $true})
    return $row
}
function Update-List {
    $state.dirty=$false
    $state.day=[datetime]::Today
    $empty.Visibility=if($state.error -or !$state.items.Count){'Visible'}else{'Collapsed'}
    $visible=@{}
    foreach($item in $state.items){if(!$item.Active){$visible[$item.Path]=$true}}
    foreach($path in @($selection.paths.Keys)){if(!$visible.ContainsKey($path)){$selection.paths.Remove($path)}}
    if($selection.anchor -and !$visible.ContainsKey($selection.anchor)){$selection.anchor=$null}
    if($state.error){
        $rows.Children.Clear()
        $empty.Text=if($polish){'Folder Pobrane jest niedostępny'}else{'Downloads folder unavailable'}
        Clear-FileSelection;return
    }
    $empty.Text=Localize 'Tu pojawią się pobrane pliki'
    $count=$state.items.Count
    while($rows.Children.Count -gt $count){$rows.Children.RemoveAt($rows.Children.Count-1)}
    for($i=0;$i -lt $count;$i++){
        if($i -eq $slots.Count){$slots.Add((New-FileRow))}
        $row=$slots[$i]
        if($rows.Children.Count -eq $i){[void]$rows.Children.Add($row)}
        $entry=$state.items[$i]
        $ui=$row.Tag
        $btn=$ui.FileBtn
        $previous=$btn.Tag
        $same=$previous -and $previous.Path -ceq $entry.Path
        if(!$same -or $entry.Size -ne $previous.Size -or $entry.Time -ne $previous.Time -or $ui.Day -ne $state.day){
            $ui.Meta.Text=Format-Details $entry
            $ui.Day=$state.day
        }
        $btn.Tag=$ui.Pick.Tag=$ui.SelectBtn.Tag=$entry
        if($same){continue}
        $ui.FileName.Text=$entry.Name
        $ext=[Path]::GetExtension($entry.Name).TrimStart('.').ToUpperInvariant()
        $mark=$ui.Ext
        $glyph=switch($ext){
            {$_ -in 'JPG','JPEG','PNG','GIF','WEBP','HEIC','AVIF','BMP','SVG'} {0xE91B;break}
            {$_ -in 'ZIP','7Z','RAR','TAR','GZ'} {0xF012;break}
            {$_ -in 'MP4','MOV','MKV','WEBM','AVI'} {0xE714;break}
            {$_ -in 'MP3','WAV','M4A','FLAC','OGG'} {0xE8D6;break}
            {$_ -in 'XLSX','XLS','CSV','ODS'} {0xE80A;break}
            {$_ -in 'TXT','DOCX','DOC','ODT','RTF','MD'} {0xE8A5;break}
            'PDF' {0xEA90;break}
            default {0xE7C3}
        }
        $pick=$ui.Pick
        if($entry.Active){
            $glyph=0xE896
            $mark.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty,'Accent')
            $ui.Meta.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty,'Accent')
            $pick.Visibility='Hidden'
            $btn.ToolTip=$entry.Name
        }else{
            $mark.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty,'IconInk')
            $ui.Meta.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty,'Muted')
            $pick.Visibility='Visible'
            $btn.ToolTip=$entry.Name+[Environment]::NewLine+$dragTip
            [System.Windows.Automation.AutomationProperties]::SetName($pick,((Localize 'Zaznacz plik')+' '+$entry.Name))
        }
        $mark.Text=[char]$glyph
    }
    Update-Selection
    if($panel.IsVisible){$panel.UpdateLayout();Set-Position $panel}
}
function Update-Icon {
    $value=if($state.active){2}elseif($state.fresh.Count){1}else{0}
    if($state.style -ne $value){$tray.Icon=$icons[$value];$state.style=$value}
    $label=if($value -eq 2){"Pobieranie ($($state.active))"}elseif($value -eq 1){"Nowe pliki ($($state.fresh.Count))"}else{'Downloads Tray'}
    if(!$polish){$label=$label.Replace('Pobieranie','Downloading').Replace('Nowe pliki','New files')}
    if($state.items.Count -gt 0){$label+=[Environment]::NewLine+$state.items[0].Name}
    if($label.Length -gt 62){$label=$label.Substring(0,61)+'…'}
    if($tray.Text -ne $label){$tray.Text=$label}
}
$partialSuffix=[regex]::new('\.(crdownload|opdownload|download|part|partial)$','IgnoreCase,CultureInvariant')
function New-DownloadItem([FileInfo]$file){
    $name=$partialSuffix.Replace($file.Name,'')
    $time=if($file.LastWriteTimeUtc -gt $file.CreationTimeUtc){$file.LastWriteTimeUtc}else{$file.CreationTimeUtc}
    [pscustomobject]@{Path=$file.FullName;Name=$name;Active=$name -ne $file.Name;Time=$time;Size=$file.Length}
}
function Update-ProgressRows {
    for($i=0;$i -lt $state.items.Count;$i++){
        $item=$state.items[$i]
        if(!$item.Active){break}
        $file=[FileInfo]::new($item.Path)
        if(!$file.Exists){$state.stamp=$null;return}
        if($item.Size -ne $file.Length){
            $item.Size=$file.Length
            $slots[$i].Tag.Meta.Text=Format-Details $item
        }
    }
}
function Read-Folder([bool]$force=$false){
    $dir=[DirectoryInfo]::new($folder)
    $stamp=$dir.LastWriteTimeUtc.Ticks
    if(!$force -and !$state.error -and $stamp -eq $state.stamp -and [datetime]::UtcNow -lt $state.next){
        if($panel.IsVisible -and $state.active){Update-ProgressRows}
        return
    }
    try{$all=$dir.GetFiles()}catch{
        if(!$state.error){
            $state.error=$state.dirty=$true
            if($panel.IsVisible){Update-List}
        }
        return
    }
    $limit=[math]::Max(3,[math]::Min(8,[int][math]::Floor(([SystemParameters]::WorkArea.Height-160)/54)))
    $found=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $recent=[Collections.Generic.PriorityQueue[FileInfo,long]]::new($limit)
    $active=0;$added=0;$newest=$null;$latest=-1L
    # Keep only the visible entries. A partial file outranks every completed file.
    $offset=[datetime]::MaxValue.Ticks+1L
    foreach($f in $all){
        if(($f.Attributes -band 6) -or $f.Name -match '^(\.|~\$)|\.tmp$|^desktop\.ini$'){continue}
        $path=$f.FullName
        [void]$found.Add($path)
        $busy=$partialSuffix.IsMatch($f.Name)
        $ticks=[math]::Max($f.LastWriteTimeUtc.Ticks,$f.CreationTimeUtc.Ticks)
        if(!$state.first -and !$state.files.Contains($path)){
            $added++
            if($ticks -gt $latest){$newest=$f;$latest=$ticks}
            if(!$busy -and !$panel.IsVisible){$state.fresh[$path]=$true}
        }
        if($busy){$active++;$ticks+=$offset}
        if($recent.Count -lt $limit){$recent.Enqueue($f,$ticks)}
        else{[void]$recent.EnqueueDequeue($f,$ticks)}
    }
    foreach($path in @($state.fresh.Keys)){if(!$found.Contains($path)){$state.fresh.Remove($path)}}
    $items=[object[]]::new($recent.Count)
    while($recent.Count){
        $index=$recent.Count-1
        $items[$index]=New-DownloadItem ($recent.Dequeue())
    }
    $state.error=$false;$state.stamp=$stamp;$state.next=[datetime]::UtcNow.AddSeconds(30)
    $state.items=$items;$state.files=$found;$state.first=$false;$state.active=$active
    $state.dirty=$true
    if($panel.IsVisible){Update-List}
    elseif($added -and $state.preview -and !$force){Show-Hint (New-DownloadItem $newest) $added}
    Update-Icon
}
function Initialize-Panel {
    # Prepare the native window and row templates once, without showing or activating it.
    Update-List
    [void][Interop.WindowInteropHelper]::new($panel).EnsureHandle()
    $content=$panel.Content
    $content.Measure([System.Windows.Size]::new($panel.Width,[double]::PositiveInfinity))
    $content.Arrange([System.Windows.Rect]::new($content.DesiredSize))
}
function Show-Panel {
    $menu.Hide()
    $preview.Hide()
    if(!$panel.IsVisible){
        if($selection.paths.Count){Clear-FileSelection}
        $selection.anchor=$null
        if($state.dirty -or $state.day -ne [datetime]::Today){Update-List}
        if($state.fresh.Count){$state.fresh.Clear();Update-Icon}
        Show-View $panel
        # Check for changes after showing the cached panel, never before first paint.
        Request-Refresh
    }
    [void]$panel.Activate()
}
$panel.Add_Deactivated({$gesture.button=$null;$panel.Hide();$state.closed=[datetime]::UtcNow})
$panel.FindName('ClearSelection').Add_Click({Clear-FileSelection})
$panel.FindName('CopySelection').Add_Click({Copy-SelectedFiles})
$panel.Add_PreviewKeyDown({
    if($_.Key -eq 'Escape'){
        $_.Handled=$true
        if($selection.paths.Count){Clear-FileSelection}else{$panel.Hide()}
    }elseif($_.Key -eq 'C' -and [System.Windows.Input.Keyboard]::Modifiers -eq 'Control'){
        $_.Handled=$true
        Copy-SelectedFiles
    }elseif($_.Key -eq 'A' -and [System.Windows.Input.Keyboard]::Modifiers -eq 'Control'){
        $_.Handled=$true
        Select-VisibleFiles
    }
})
$panel.Add_Closing({if(!$state.exit){$_.Cancel=$true;$panel.Hide()}})
$preview.Add_Closing({if(!$state.exit){$_.Cancel=$true;$preview.Hide()}})
$panel.FindName('Folder').Add_Click({Open-Item $null $true})
$preview.Add_MouseLeftButtonUp({Show-Panel})
function Show-Options {
    $preview.Hide()
    $point=[System.Windows.Forms.Cursor]::Position
    $menu.FindName('HintGlyph').Visibility=if($state.preview){'Visible'}else{'Hidden'}
    $menu.FindName('LoginGlyph').Visibility=if([File]::Exists($link)){'Visible'}else{'Hidden'}
    $panel.Hide()
    $menu.Opacity=0
    $menu.Show();$menu.UpdateLayout()
    $transform=[PresentationSource]::FromVisual($menu).CompositionTarget.TransformFromDevice
    $where=$transform.Transform([System.Windows.Point]::new($point.X,$point.Y))
    $area=[SystemParameters]::WorkArea
    $menu.Left=[math]::Max($area.Left+8,[math]::Min($where.X-20,$area.Right-$menu.ActualWidth-8))
    $menu.Top=[math]::Max($area.Top+8,[math]::Min($where.Y+4,$area.Bottom-$menu.ActualHeight-8))
    $menu.Opacity=1
    [void]$menu.Activate()
}
$menu.Add_Deactivated({$menu.Hide()})
$menu.Add_PreviewKeyDown({if($_.Key -eq 'Escape'){$menu.Hide()}})
$menu.Add_Closing({if(!$state.exit){$_.Cancel=$true;$menu.Hide()}})
$menu.FindName('Recent').Add_Click({$menu.Hide();Show-Panel})
$menu.FindName('OpenFolder').Add_Click({$menu.Hide();Open-Item $null $true})
$menu.FindName('Hint').Add_Click({
    $menu.Hide()
    $state.preview=!$state.preview
    if(!$state.preview){$preview.Hide()}
    if(!$test){if($state.preview){[File]::Delete($hideFile)}else{[File]::WriteAllText($hideFile,'')}}
})
$menu.FindName('Login').Add_Click({
    $menu.Hide()
    if(!$test){if([File]::Exists($link)){[File]::Delete($link)}else{Set-LoginShortcut}}
})
$menu.FindName('ExitApp').Add_Click({$menu.Hide();$state.exit=$true})
$panel.FindName('More').Add_Click({Show-Options})
$clickTray={
    if($_.Button -eq 'Right'){try{Show-Options}catch{Save-Failure $_};return}
    if($_.Button -eq 'Left' -and ([datetime]::UtcNow-$state.closed).TotalMilliseconds -gt 240){
        try{if($panel.IsVisible){$panel.Hide()}else{Show-Panel}}catch{Save-Failure $_}
    }
}
$tray.Add_MouseClick($clickTray)
# Dispatch filesystem notifications to the STA thread. Batch bursts of
# temporary-file renames without blocking clicks or replacing a dragged row.
$monitor=@{watcher=$null;bridge=$null;pending=$false;check=[datetime]::MinValue;retry=[datetime]::MinValue}
$refresh=[DispatcherTimer]::new([DispatcherPriority]::Background)
$refresh.Interval=[timespan]::FromMilliseconds(65)
function Request-Refresh([bool]$changed=$false){
    if($changed){$monitor.pending=$true}
    if(!$refresh.IsEnabled){$refresh.Start()}
}
function Test-Interacting {
    return ($gesture.dragging -or $gesture.button -or ($panel.IsVisible -and [System.Windows.Input.Mouse]::LeftButton -eq 'Pressed'))
}
$refresh.Add_Tick({
    if(Test-Interacting){return}
    $refresh.Stop()
    try{
        if($monitor.pending){$state.stamp=$null;$monitor.pending=$false}
        Read-Folder
    }catch{Save-Failure $_}
})
function Start-FolderMonitor {
    if($monitor.watcher){return}
    $monitor.retry=[datetime]::UtcNow.AddSeconds(15)
    $watch=$null
    try{
        if(!$monitor.bridge){
            $monitor.bridge=[System.Windows.Forms.Control]::new()
            [void]$monitor.bridge.Handle
        }
        $watch=[FileSystemWatcher]::new($folder)
        $watch.SynchronizingObject=$monitor.bridge
        $watch.NotifyFilter=[NotifyFilters]::FileName
        $watch.Add_Created({Request-Refresh $true})
        $watch.Add_Renamed({Request-Refresh $true})
        $watch.Add_Deleted({Request-Refresh $true})
        $watch.Add_Error({
            if($monitor.watcher){$monitor.watcher.Dispose();$monitor.watcher=$null}
            Request-Refresh $true
        })
        $watch.EnableRaisingEvents=$true
        $monitor.watcher=$watch
    }catch{
        if($watch){$watch.Dispose()}
        # A redirected or unavailable folder may only support polling.
    }
}
$timer=[DispatcherTimer]::new()
$timer.Interval=[timespan]::FromMilliseconds(350)
$timer.Add_Tick({
    try{
        if($state.exit -or $stopSignal.WaitOne(0)){
            $state.exit=$true
            $timer.Stop();[Dispatcher]::CurrentDispatcher.InvokeShutdown();return
        }
        if(Test-Interacting){return}
        if($preview.IsVisible -and [datetime]::UtcNow -gt $state.until){$preview.Hide()}
        if($feedback.until -ne [datetime]::MinValue -and [datetime]::UtcNow -ge $feedback.until){
            $feedback.until=[datetime]::MinValue
            Update-Heading
        }
        if([datetime]::UtcNow -ge $themeCache.next){Update-Theme}
        if($signal.WaitOne(0)){Show-Panel}
        $now=[datetime]::UtcNow
        if(!$monitor.watcher -and $now -ge $monitor.retry){Start-FolderMonitor}
        if(!$monitor.watcher -or $now -ge $monitor.check){
            $monitor.check=$now.AddSeconds(3)
            Read-Folder
        }elseif($panel.IsVisible -and $state.active -and !$state.error){
            Update-ProgressRows
        }
    }catch{Save-Failure $_}
})
# Tests provide a temporary folder and run the handlers without starting the tray.
if($test){return}
try{
    Update-Theme
    $tray.Visible=$true
    Start-FolderMonitor
    Read-Folder $true
    $timer.Start()
    [void]$panel.Dispatcher.BeginInvoke([DispatcherPriority]::ContextIdle,[Action]{
        if(!$panel.IsVisible){try{Initialize-Panel}catch{Save-Failure $_}}
    })
    [Dispatcher]::Run()
}finally{
    $refresh.Stop()
    if($monitor.watcher){$monitor.watcher.Dispose()}
    if($monitor.bridge){$monitor.bridge.Dispose()}
    $tray.Visible=$false;$tray.Dispose();$signal.Dispose();$stopSignal.Dispose()
    foreach($i in $icons){$i.Dispose()}
}
