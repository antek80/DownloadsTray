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
Add-Type -AssemblyName System.Windows.Forms,PresentationFramework,PresentationCore,WindowsBase,System.Drawing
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
$state=@{files=@{};fresh=@{};items=@();first=$true;until=[datetime]::MinValue;closed=[datetime]::MinValue;style=0;exit=$false;signature='';error=$false;next=[datetime]::MinValue;preview=![File]::Exists($hideFile)}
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
    foreach($row in $rows.Children){
        $check=$row.FindName('Pick')
        $chosen=$selection.paths.ContainsKey($check.Tag.Path)
        $check.IsChecked=$chosen
        $check.ToolTip=if($chosen){Localize 'Odznacz plik'}else{Localize 'Zaznacz plik'}
        $row.FindName('Highlight').Visibility=if($chosen){'Visible'}else{'Collapsed'}
    }
    $paths=($selection.paths.Keys | Sort-Object) -join '|'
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
    $button.ToolTip=$button.Tag.Name+[Environment]::NewLine+'Ctrl + klik wybiera pliki. Shift + klik zaznacza zakres.'+[Environment]::NewLine+'Przeciągnij, aby skopiować. Shift + przeciągnięcie przenosi.'
    if(!$polish){$button.ToolTip=$button.Tag.Name+[Environment]::NewLine+'Ctrl+click to select, Shift+click for a range.'+[Environment]::NewLine+'Drag to copy or Shift+drag to move.'}
    $button.Add_PreviewMouseLeftButtonDown({
        if(!$gesture.dragging){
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
function Update-List {
    $rows.Children.Clear()
    $empty.Visibility=if($state.error -or !$state.items.Count){'Visible'}else{'Collapsed'}
    $visible=@{}
    foreach($item in $state.items){if(!$item.Active){$visible[$item.Path]=$true}}
    foreach($path in @($selection.paths.Keys)){if(!$visible.ContainsKey($path)){$selection.paths.Remove($path)}}
    if($selection.anchor -and !$visible.ContainsKey($selection.anchor)){$selection.anchor=$null}
    if($state.error){
        $empty.Text=if($polish){'Folder Pobrane jest niedostępny'}else{'Downloads folder unavailable'}
        Clear-FileSelection;return
    }
    $empty.Text=Localize 'Tu pojawią się pobrane pliki'
    foreach($entry in $state.items){
        $row=[Markup.XamlReader]::Parse($rowMarkup)
        $row.FindName('FileName').Text=$entry.Name
        $row.FindName('Meta').Text=Format-Details $entry
        $ext=[Path]::GetExtension($entry.Name).TrimStart('.').ToUpperInvariant()
        $mark=$row.FindName('Ext')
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
        if($entry.Active){
            $glyph=0xE896
            $mark.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty,'Accent')
            $row.FindName('Meta').SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty,'Accent')
        }
        $mark.Text=[char]$glyph
        $btn=$row.FindName('FileBtn')
        $btn.ToolTip=$entry.Name;$btn.Tag=$entry
        $pick=$row.FindName('Pick')
        $pick.Tag=$entry
        if(!$entry.Active){
            Enable-FileDrag $btn
            [System.Windows.Automation.AutomationProperties]::SetName($pick,((Localize 'Zaznacz plik')+' '+$entry.Name))
            $pick.Add_Click({Invoke-RowAction $this.Tag $true ([System.Windows.Input.Keyboard]::Modifiers)})
        }else{$pick.Visibility='Hidden'}
        $btn.Add_Click({Invoke-RowAction $this.Tag $false ([System.Windows.Input.Keyboard]::Modifiers)})
        $loc=$row.FindName('SelectBtn');$loc.Tag=$entry
        $loc.Add_Click({Open-Item $this.Tag $true})
        [void]$rows.Children.Add($row)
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
function Read-Folder([bool]$force=$false){
    $dir=[DirectoryInfo]::new($folder)
    if(!$dir.Exists){$state.error=$true;return}
    $stamp=$dir.LastWriteTimeUtc.Ticks
    if(!$force -and !$state.error -and $stamp -eq $state.stamp -and !$state.active -and [datetime]::UtcNow -lt $state.next){return}
    try{$all=$dir.GetFiles()}catch{$state.error=$true;return}
    $state.error=$false;$state.stamp=$stamp;$state.next=[datetime]::UtcNow.AddSeconds(15)
    $found=@{};$ready=@{};$added=@();$active=0
    foreach($f in $all){
        if(($f.Attributes -band 6) -or $f.Name -match '^(\.|~\$)|\.tmp$|^desktop\.ini$'){continue}
        $path=$f.FullName
        $name=$f.Name -replace '\.(crdownload|opdownload|download|part|partial)$',''
        $busy=$name -ne $f.Name
        if($busy){$active++}
        $time=if($f.LastWriteTimeUtc -gt $f.CreationTimeUtc){$f.LastWriteTimeUtc}else{$f.CreationTimeUtc}
        $item=[pscustomobject]@{Path=$path;Name=$name;Active=$busy;Time=$time;Size=$f.Length}
        $found[$path]=$item
        if(!$state.first -and !$state.files.ContainsKey($path)){$added+=$item}
        if(!$busy){$ready[$path]=$true}
    }
    foreach($path in @($state.fresh.Keys)){if(!$ready.ContainsKey($path)){$state.fresh.Remove($path)}}
    $limit=[math]::Max(3,[math]::Min(8,[int][math]::Floor(([SystemParameters]::WorkArea.Height-160)/54)))
    $state.items=@($found.Values | Sort-Object Active,Time -Descending -Top $limit)
    $state.files=$found;$state.first=$false;$state.active=$active
    if($panel.IsVisible){Update-List}
    elseif($added.Count){
        foreach($item in $added){if(!$item.Active){$state.fresh[$item.Path]=$true}}
        if($state.preview -and !$force){
            $chosen=$added | Sort-Object Time -Descending -Top 1
            Show-Hint $chosen $added.Count
        }
    }
    Update-Icon
}
function Show-Panel {
    $menu.Hide()
    $preview.Hide()
    if(!$panel.IsVisible){$selection.paths.Clear();$selection.anchor=$null}
    Read-Folder $true
    $state.fresh.Clear()
    Update-Icon
    if(!$panel.IsVisible){Update-List;Show-View $panel}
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
$timer=[DispatcherTimer]::new()
$timer.Interval=[timespan]::FromMilliseconds(480)
$timer.Add_Tick({
    try{
        if($state.exit -or $stopSignal.WaitOne(0)){
            $state.exit=$true
            $timer.Stop();[Dispatcher]::CurrentDispatcher.InvokeShutdown();return
        }
        if($gesture.dragging -or $gesture.button -or ($panel.IsVisible -and [System.Windows.Input.Mouse]::LeftButton -eq 'Pressed')){return}
        if($preview.IsVisible -and [datetime]::UtcNow -gt $state.until){$preview.Hide()}
        if($feedback.until -ne [datetime]::MinValue -and [datetime]::UtcNow -ge $feedback.until){
            $feedback.until=[datetime]::MinValue
            Update-Heading
        }
        if([datetime]::UtcNow -ge $themeCache.next){Update-Theme}
        if($signal.WaitOne(0)){Show-Panel}
        Read-Folder
    }catch{Save-Failure $_}
})
# Tests provide a temporary folder and run the handlers without starting the tray.
if($test){return}
try{
    Update-Theme
    $tray.Visible=$true
    Read-Folder $true
    $timer.Start()
    [Dispatcher]::Run()
}finally{
    $tray.Visible=$false;$tray.Dispose();$signal.Dispose();$stopSignal.Dispose()
    foreach($i in $icons){$i.Dispose()}
}
