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
    'Postęp z przeglądarki'='Browser download progress'
    'Odczytuj lokalnie rozmiar i postęp aktywnych pobrań z baz Vivaldi, Chrome, Edge i Brave.'='Read active download sizes and progress locally from Vivaldi, Chrome, Edge and Brave databases.'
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
    'Sortowanie'='Sort by'
    'Wybierz folder…'='Choose folder…'
    'Przywróć Pobrane'='Restore Downloads'
    'Przenieś do Kosza'='Move to Recycle Bin'
    'Podgląd pliku'='File preview'
    'Spacja'='Space'
    'Otwórz folder'='Open folder'
    'Ostatnie pliki'='Recent files'
    'Zamknij'='Close'
    'Anuluj'='Cancel'
    'Otwórz plik'='Open file'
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
$downloads=if($test){[Path]::GetFullPath($TestFolder)}else{
    $key=[Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders')
    try{$key.GetValue('{374DE290-123F-4565-9164-39C4925E467B}',(Join-Path $env:USERPROFILE 'Downloads'))}finally{$key.Close()}
}
$configFile=if($test){Join-Path $downloads '.folder-test'}else{Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'DownloadsTray\folder.txt'}
function Get-WatchedPath {
    try{
        if([File]::Exists($configFile)){
            $saved=[File]::ReadAllText($configFile)
            if([Path]::IsPathFullyQualified($saved)){return [Path]::GetFullPath($saved)}
        }
    }catch{Save-Failure $_}
    return $downloads
}
$folder=Get-WatchedPath
$progressFile=if($test){Join-Path $downloads '.progress-test'}else{Join-Path ([Path]::GetDirectoryName($configFile)) 'browser-progress'}
$transfers=@{}
$browser=@{enabled=[File]::Exists($progressFile);job=$null;next=0L;pending=@{}}
$browser.local=if($test){Join-Path $downloads '.test-profiles'}else{[Environment]::GetFolderPath('LocalApplicationData')}
$sortFile=if($test){Join-Path $downloads '.sort-test'}else{Join-Path ([Path]::GetDirectoryName($configFile)) 'sort.txt'}
$sortLabels=if($polish){
    [ordered]@{Newest='Najnowsze';Oldest='Najstarsze';NameAsc='Nazwa A–Z';NameDesc='Nazwa Z–A';Largest='Największe';Smallest='Najmniejsze';TypeAsc='Typ A–Z';TypeDesc='Typ Z–A'}
}else{
    [ordered]@{Newest='Newest first';Oldest='Oldest first';NameAsc='Name A–Z';NameDesc='Name Z–A';Largest='Largest first';Smallest='Smallest first';TypeAsc='Type A–Z';TypeDesc='Type Z–A'}
}
function Get-SortMode {
    try{
        if([File]::Exists($sortFile)){
            $saved=[File]::ReadAllText($sortFile).Trim()
            if($sortLabels.Contains($saved)){return $saved}
        }
    }catch{Save-Failure $_}
    return 'Newest'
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
        foreach($window in $panel,$preview,$menu,$viewer){$window.Resources[$name]=$brush}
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
$viewer=[Markup.XamlReader]::Parse((Read-View 'Viewer.xaml'))
$viewer.Resources[[System.Windows.Controls.Button]]=$panel.Resources[[System.Windows.Controls.Button]]
$rows=$panel.FindName('Rows')
$scroll=$panel.FindName('FileScroll')
$empty=$panel.FindName('Empty')
$state=@{files=$null;fresh=@{};items=@();first=$true;until=[datetime]::MinValue;closed=[datetime]::MinValue;style=0;exit=$false;error=$false;next=[datetime]::MinValue;preview=![File]::Exists($hideFile);dirty=$true}
$state.sort=Get-SortMode
$state.order=@()
$state.offset=0
$state.wheel=0
$state.limit=8
function Update-FolderLabels {
    $custom=$folder -ne $downloads
    $state.title=if($custom){[DirectoryInfo]::new($folder).Name}else{Localize 'Pobrane'}
    $openText=if($custom){Localize 'Otwórz folder'}else{Localize 'Otwórz folder Pobrane'}
    $panel.FindName('FolderText').Text=$openText
    $panel.FindName('Heading').ToolTip=$folder
    $panel.FindName('Folder').ToolTip=$folder
    $menu.FindName('OpenFolderText').Text=$openText
    $menu.FindName('OpenFolder').ToolTip=$folder
    $menu.FindName('RecentText').Text=if($state.sort -ne 'Newest'){
        if($polish){'Pokaż listę plików'}else{'Show file list'}
    }elseif($custom){Localize 'Ostatnie pliki'}else{Localize 'Ostatnio pobrane'}
    $menu.FindName('ResetFolder').Visibility=if($custom){'Visible'}else{'Collapsed'}
}
Update-FolderLabels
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
    if(!$item.Active -and $folder -ne $downloads){$label=if($polish){'Nowy plik'}else{'New file'}}
    if($number -gt 1){$label+=" ($number)"}

    $preview.FindName('StatusIcon').Text=if($item.Active){[char]0xE896}else{[char]0xE930}
    $preview.FindName('State').Text=$label
    $preview.Tag=$item
    $bar=$preview.FindName('Progress')
    if($item.Active){Set-ProgressView $item $bar $preview.FindName('State')}
    else{$bar.IsIndeterminate=$false;$bar.Visibility='Collapsed'}
    $preview.FindName('Item').Text=$item.Name
    Request-Thumbnail $item $preview.FindName('Thumbnail') $preview.FindName('StatusIcon') $null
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
function Format-Bytes([double]$size){
    $i=0
    while($size -ge 1024 -and $i -lt 4){$size/=1024;$i++}
    return $size.ToString('0.#')+' '+@('B','KB','MB','GB','TB')[$i]
}
function Format-Details($entry){
    $text=Format-Bytes $entry.Size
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
    $panel.FindName('Heading').Text=if($active){$feedback.message}elseif($count -and !$polish){"$count selected"}elseif($count){"Zaznaczono $count"}else{$state.title}
    $panel.FindName('CopyGlyph').Text=if($active -and $feedback.ok){[char]0xE73E}else{[char]0xE8C8}
    $visibility=if($count){'Visible'}else{'Collapsed'}
    $panel.FindName('CopySelection').Visibility=$visibility
    $panel.FindName('Trash').Visibility=$visibility
    $panel.FindName('Inspect').Visibility=if($count -eq 1){'Visible'}else{'Collapsed'}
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
            $selection.paths[$item.Path]=$item
            if(!$selection.anchor){$selection.anchor=$item.Path}
        }
    }
    Update-Selection
}
function Switch-SelectedFile($entry,[bool]$range,[bool]$add){
    if(!$entry -or $entry.Active){return}
    $path=$entry.Path
    if($range){
        $paths=@(foreach($file in $state.order){$file.FullName})
        $from=[array]::IndexOf($paths,$selection.anchor)
        $to=[array]::IndexOf($paths,$path)
        if($to -lt 0){return}
        if($from -lt 0){$from=$to;$selection.anchor=$path}
        if(!$add){$selection.paths.Clear()}
        foreach($i in $from..$to){
            $item=New-DownloadItem $state.order[$i]
            if(!$item.Active){$selection.paths[$item.Path]=$item}
        }
    }else{
        if($selection.paths.ContainsKey($path)){$selection.paths.Remove($path)}
        else{$selection.paths[$path]=$entry}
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
function Get-SelectedItems {
    foreach($file in $state.order){
        if($selection.paths.ContainsKey($file.FullName)){$selection.paths[$file.FullName]}
    }
}
function New-FileTransfer($entry,[bool]$move) {
    if(!$entry -or $entry.Active -or ![File]::Exists($entry.Path)){return}
    $files=[System.Collections.Specialized.StringCollection]::new()
    if($selection.paths.ContainsKey($entry.Path)){
        foreach($item in (Get-SelectedItems)){
            if(!(Test-CurrentFile $item)){return}
            [void]$files.Add($item.Path)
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
        $firstSelected=@($selection.paths.Values)[0]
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
# Shared by the viewer and the background thumbnail worker.
$photoReader={
    param([string]$path,[int]$limit,[string]$helper)
    $ErrorActionPreference='Stop'
    if($path -match '\.(pdf|pptx|docx)$'){
        $process=[System.Diagnostics.Process]::new()
        $process.StartInfo.FileName=$helper
        $process.StartInfo.UseShellExecute=$false
        $process.StartInfo.CreateNoWindow=$true
        $process.StartInfo.RedirectStandardOutput=$true
        $process.StartInfo.ArgumentList.Add($path)
        $stream=[System.IO.MemoryStream]::new()
        try{
            [void]$process.Start()
            $copy=$process.StandardOutput.BaseStream.CopyToAsync($stream)
            if(!$process.WaitForExit(6000)){$process.Kill();throw 'Document timeout'}
            $copy.GetAwaiter().GetResult() | Out-Null
            if($process.ExitCode -or !$stream.Length){throw 'No document preview'}
            $stream.Position=0
            $limit=1200
        }catch{$stream.Dispose();throw}
        finally{$process.Dispose()}
    }else{
        $stream=[System.IO.File]::Open($path,'Open','Read','ReadWrite,Delete')
    }
    try{
        if($stream.Length -gt 64MB){throw 'Image too large'}
        $decoder=[System.Windows.Media.Imaging.BitmapDecoder]::Create($stream,'DelayCreation','None')
        $frame=$decoder.Frames[0]
        $w=$frame.PixelWidth
        $h=$frame.PixelHeight
        if($w -le 0 -or $h -le 0 -or [long]$w*$h -gt 80000000){throw 'Unsupported dimensions'}
        $rotation=0
        try{
            $orientation=$frame.Metadata.GetQuery('/app1/ifd/{ushort=274}')
            $rotation=switch($orientation){3{180} 6{90} 8{270} default{0}}
        }catch{}
        $stream.Position=0
        $image=[System.Windows.Media.Imaging.BitmapImage]::new()
        $image.BeginInit()
        $image.Rotation="Rotate$rotation"
        $image.CacheOption='OnLoad'
        $image.StreamSource=$stream
        if($w -ge $h -and $w -gt $limit){$image.DecodePixelWidth=$limit}
        elseif($h -gt $limit){$image.DecodePixelHeight=$limit}
        $image.EndInit()
        $image.Freeze()
    }finally{$stream.Dispose()}
    return $image
}
$photoPattern='\.(jpe?g|png|gif|bmp|webp|tiff?|heic|avif)$'
$documentPattern='\.(pdf|pptx|docx)$'
$documentHelper=Join-Path $root 'DocumentPreview.exe'
$photos=@{queue=@{};cache=[ordered]@{};worker=$null;job=$null;current=$null}
$photoTimer=[DispatcherTimer]::new([DispatcherPriority]::Background)
$photoTimer.Interval=[timespan]::FromMilliseconds(25)
function Set-Thumbnail($target,$image){
    if($target.box.Tag -cne $target.key){return}
    if($target.box -eq $viewer){
        if(!$image){
            $viewer.FindName('InfoText').Text=if($polish){'Podgląd niedostępny.'}else{'Preview unavailable.'}
            return
        }
        $viewer.FindName('Picture').Source=$image
        $viewer.FindName('Picture').Visibility='Visible'
        $viewer.FindName('Info').Visibility='Collapsed'
        return
    }
    if(!$image){return}
    $brush=[Media.ImageBrush]::new($image)
    $brush.Stretch=if($target.path -match $documentPattern){'Uniform'}else{'UniformToFill'}
    $target.box.Background=$brush
    $target.box.Visibility='Visible'
    $target.icon.Visibility='Collapsed'
    if($target.row){
        $tip=$target.row.Resources['PhotoTip']
        $tip.PlacementTarget=$target.row.Tag.FileBtn
        $tip.Content=$image
        $target.row.Tag.FileBtn.ToolTip=$tip
    }
}
function Request-Thumbnail($entry,$box,$icon,$row){
    $photos.queue.Remove($box)
    if($box -ne $viewer){
        $box.Tag=$null
        $box.Visibility='Collapsed'
        $box.Background=$null
        $icon.Visibility='Visible'
        if($row){$row.Resources['PhotoTip'].Content=$null}
        # Avoid automatically hydrating cloud files, following links or accessing UNC shares.
        if($entry.Active -or ($entry.Name -notmatch $photoPattern -and $entry.Name -notmatch $documentPattern) -or
           $entry.Size -gt 64MB -or $entry.Path.StartsWith('\\') -or ($entry.Attributes -band 0x441400)){return}
    }
    $key="$($entry.Path)|$($entry.Created.Ticks)|$($entry.Modified.Ticks)|$($entry.Size)"
    $box.Tag=$key
    $target=@{box=$box;icon=$icon;row=$row;key=$key;path=$entry.Path}
    if($photos.cache.Contains($key)){Set-Thumbnail $target $photos.cache[$key];return}
    $photos.queue[$box]=$target
    $photoTimer.Start()
}
function Update-Thumbnails {
    if($photos.job){
        if(!$photos.job.IsCompleted){return}
        $target=$photos.current
        $image=$null
        try{$image=($photos.worker.EndInvoke($photos.job))[0]}catch{}
        finally{$photos.worker.Dispose();$photos.worker=$null}
        $photos.job=$photos.current=$null
        if($target.box.Tag -ceq $target.key){
            if($image){
                if($photos.cache.Count -ge 10){$photos.cache.RemoveAt(0)}
                $photos.cache[$target.key]=$image
            }
            Set-Thumbnail $target $image
        }
    }
    if(!$photos.queue.Count){$photoTimer.Stop();return}
    $target=if($photos.queue.ContainsKey($viewer)){$photos.queue[$viewer]}else{@($photos.queue.Values)[0]}
    $photos.queue.Remove($target.box)
    if($photos.cache.Contains($target.key)){Set-Thumbnail $target $photos.cache[$target.key];return}
    if(!$photos.runspace){
        $photos.runspace=[runspacefactory]::CreateRunspace()
        $photos.runspace.Open()
    }
    $photos.worker=[powershell]::Create()
    $photos.worker.Runspace=$photos.runspace
    [void]$photos.worker.AddScript($photoReader.ToString(),$true).AddArgument($target.path).AddArgument(640).AddArgument($documentHelper)
    $photos.current=$target
    $photos.job=$photos.worker.BeginInvoke()
}
$photoTimer.Add_Tick({try{Update-Thumbnails}catch{$photoTimer.Stop();Save-Failure $_}})
# The panel shows at most eight rows. Bind events once per slot and keep
# the current file on the control, never in a closure from an earlier scan.
$slots=[Collections.Generic.List[object]]::new(8)
function New-FileRow {
    $row=[Markup.XamlReader]::Parse($rowMarkup)
    $ui=@{Selected=$null;Day=$null}
    foreach($part in 'FileName','Ext','Thumbnail','Meta','Progress','FileBtn','Pick','LookBtn','SelectBtn','Highlight'){
        $ui[$part]=$row.FindName($part)
    }
    $row.Tag=$ui
    Enable-FileDrag $ui.FileBtn
    $ui.Pick.Add_Click({Invoke-RowAction $this.Tag $true ([System.Windows.Input.Keyboard]::Modifiers)})
    $ui.FileBtn.Add_Click({Invoke-RowAction $this.Tag $false ([System.Windows.Input.Keyboard]::Modifiers)})
    $ui.SelectBtn.Add_Click({Open-Item $this.Tag $true})
    $ui.LookBtn.Add_Click({Show-FilePreview $this.Tag})
    return $row
}
function Update-List([bool]$scrolling=$false) {
    $state.dirty=$false
    $state.day=[datetime]::Today
    $empty.Visibility=if($state.error -or !$state.items.Count){'Visible'}else{'Collapsed'}
    if(!$scrolling){
        $state.syncScroll=$true
        try{
            $scroll.Maximum=[math]::Max(0,$state.order.Count-$state.limit)
            $scroll.LargeChange=$scroll.ViewportSize=$state.limit
            $scroll.Value=$state.offset
            $scroll.Visibility=if(!$state.error -and $scroll.Maximum -gt 0){'Visible'}else{'Collapsed'}
        }finally{$state.syncScroll=$false}
    }
    if($state.error){
        $rows.Children.Clear()
        $empty.Text=if($polish){'Folder jest niedostępny'}else{'Folder unavailable'}
        Clear-FileSelection;return
    }
    $empty.Text=if($folder -eq $downloads){Localize 'Tu pojawią się pobrane pliki'}elseif($polish){'Brak plików w tym folderze'}else{'No files in this folder'}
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
        $same=$previous -and $previous.Path -ceq $entry.Path -and $previous.Created -eq $entry.Created -and
            ($entry.Active -or ($entry.Modified -eq $previous.Modified -and $entry.Size -eq $previous.Size -and $entry.Attributes -eq $previous.Attributes))
        if(!$same -or $entry.Size -ne $previous.Size -or $entry.Time -ne $previous.Time -or $ui.Day -ne $state.day){
            $ui.Meta.Text=Format-Details $entry
            $ui.Day=$state.day
        }
        $btn.Tag=$ui.Pick.Tag=$ui.SelectBtn.Tag=$ui.LookBtn.Tag=$entry
        if($entry.Active){Set-ProgressView $entry $ui.Progress $ui.Meta $btn}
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
            $ui.LookBtn.Visibility='Hidden'
            [System.Windows.Controls.Grid]::SetColumnSpan($btn,2)
        }else{
            [System.Windows.Controls.Grid]::SetColumnSpan($btn,1)
            $ui.Progress.IsIndeterminate=$false
            $ui.Progress.Visibility='Collapsed'
            $mark.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty,'IconInk')
            $ui.Meta.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty,'Muted')
            $pick.Visibility='Visible'
            $ui.LookBtn.Visibility='Visible'
            $btn.ToolTip=$entry.Name+[Environment]::NewLine+$dragTip
            [System.Windows.Automation.AutomationProperties]::SetName($pick,((Localize 'Zaznacz plik')+' '+$entry.Name))
        }
        $mark.Text=[char]$glyph
        Request-Thumbnail $entry $ui.Thumbnail $mark $row
    }
    Update-Selection
    if(!$scrolling -and $panel.IsVisible){$panel.UpdateLayout();Set-Position $panel}
}
function Update-Icon {
    $value=if($state.active){2}elseif($state.fresh.Count){1}else{0}
    if($state.style -ne $value){$tray.Icon=$icons[$value];$state.style=$value}
    $label=if($value -eq 2){"Pobieranie ($($state.active))"}elseif($value -eq 1){"Nowe pliki ($($state.fresh.Count))"}else{'Downloads Tray'}
    if(!$polish){$label=$label.Replace('Pobieranie','Downloading').Replace('Nowe pliki','New files')}
    if($state.order.Count -gt 0){$label+=[Environment]::NewLine+$partialSuffix.Replace($state.order[0].Name,'')}
    if($label.Length -gt 62){$label=$label.Substring(0,61)+'…'}
    if($tray.Text -ne $label){$tray.Text=$label}
}
$partialSuffix=[regex]::new('\.(crdownload|opdownload|download|part|partial)$','IgnoreCase,CultureInvariant')
function New-DownloadItem([FileInfo]$file){
    $name=$partialSuffix.Replace($file.Name,'')
    $time=if($file.LastWriteTimeUtc -gt $file.CreationTimeUtc){$file.LastWriteTimeUtc}else{$file.CreationTimeUtc}
    [pscustomobject]@{Path=$file.FullName;Name=$name;Active=$name -ne $file.Name;Time=$time;Size=$file.Length;Created=$file.CreationTimeUtc;Modified=$file.LastWriteTimeUtc;Attributes=$file.Attributes}
}
function Reset-Transfers {
    $transfers.Clear()
    $browser.job=$null;$browser.pending.Clear();$browser.next=0L
}
function Get-Transfer($item,[long]$now){
    $t=$transfers[$item.Path]
    if(!$t -or $t.Created -ne $item.Created){
        $t=@{Created=$item.Created;Total=0L;Received=0L;Bytes=$item.Size;Rate=0.0;Changed=$now;
             Base=$item.Size;Since=$now;Stalled=$false;Sparse=$false;Sampled=$false}
        $transfers[$item.Path]=$t
        $browser.next=0L
    }
    return $t
}
function Update-Transfer($t,[long]$length,[long]$now){
    if($length -gt $t.Total){$t.Total=0L}
    # A parallel download can reserve all its space before the last byte arrives.
    $size=if($t.Total -and $t.Sparse){$t.Received}
          elseif($t.Total -and $length -eq $t.Total -and $t.Received -lt $length){
              if($t.Sampled -and $t.Bytes -lt $length){[math]::Max([long]$t.Bytes,[long]$t.Received)}else{$t.Received}
          }else{$length}
    # Directory listings can report stale sizes for open files. Start timing
    # from the first direct file query, not from the initial directory scan.
    if(!$t.Sampled -or $size -lt $t.Bytes -or $now-$t.Since -gt 10000){
        $t.Base=$t.Bytes=$size;$t.Since=$t.Changed=$now;$t.Rate=0.0
        $t.Sampled=$true
    }
    if($size -ne $t.Bytes){$t.Changed=$now;$t.Bytes=$size}
    $t.Stalled=$now-$t.Changed -ge 5000
    if($t.Stalled){
        $t.Rate=0.0;$t.Base=$size;$t.Since=$now
    }elseif($now-$t.Since -ge 700 -and $size -gt $t.Base){
        $speed=1000.0*($size-$t.Base)/($now-$t.Since)
        $t.Rate=if($t.Rate){0.65*$t.Rate+0.35*$speed}else{$speed}
        $t.Base=$size;$t.Since=$now
    }
}
function Format-TimeLeft([double]$seconds){
    $s=[math]::Max(1.0,[math]::Ceiling($seconds))
    if($s -lt 60){return "~$s s"}
    $m=[math]::Floor($s/60)
    if($m -lt 60){return ('~{0} min {1:00} s' -f $m,($s%60))}
    return ('~{0} h {1:00} min' -f [math]::Floor($m/60),($m%60))
}
function Set-ProgressView($item,$bar,$label,$button=$null){
    $t=Get-Transfer $item ([Environment]::TickCount64)
    $bar.Visibility='Visible'
    $bar.IsIndeterminate=!$t.Total
    $size=Format-Bytes $t.Bytes
    $detail=$size
    if($t.Total){
        $bar.Value=[math]::Min(100.0,100.0*$t.Bytes/$t.Total)
        $text="$([math]::Floor($bar.Value))%"
        $detail+=' / '+(Format-Bytes $t.Total)
        if($t.Bytes -ge $t.Total){
            $text+=if($polish){'  ·  Kończenie…'}else{'  ·  Finishing…'}
        }elseif($t.Rate){
            $text+='  ·  '+(Format-TimeLeft (($t.Total-$t.Bytes)/$t.Rate))
        }else{$text+='  ·  '+$detail}
    }else{
        $bar.Value=0
        $text=$size
        if(!$t.Rate -and !$t.Stalled){$text=if($polish){"Pobieranie  ·  $size"}else{"Downloading  ·  $size"}}
    }
    if(!$t.Total -or $t.Bytes -lt $t.Total){
        if($t.Stalled){$text+=if($polish){'  ·  Oczekiwanie'}else{'  ·  Waiting'}}
        elseif($t.Rate){$text+='  ·  '+(Format-Bytes $t.Rate)+'/s'}
    }
    $label.Text=$text
    if($button){$button.ToolTip=$item.Name+[Environment]::NewLine+$detail}
}
function Update-BrowserSizes([long]$now,$items){
    if(!$browser.enabled){return}
    if($browser.job){
        if(!$browser.job.IsCompleted){return}
        try{
            $results=$browser.job.GetAwaiter().GetResult()
            foreach($path in $results.Keys){
                $t=$transfers[$path]
                if($t -and $t -eq $browser.pending[$path]){
                    $match=$results[$path]
                    # Ignore older downloads that used the same temporary name.
                    if([math]::Abs($t.Created.ToFileTimeUtc()/10000-$match[2]) -lt 600000){
                        $t.Total=$match[0];$t.Received=$match[1]
                    }
                }
            }
        }catch{$browser.next=$now+30000}
        $browser.job=$null;$browser.pending.Clear()
    }
    if($now -lt $browser.next){return}
    $browser.next=$now+2500
    foreach($item in $items){
        if(!$item.Path.EndsWith('.crdownload',[StringComparison]::OrdinalIgnoreCase)){continue}
        $t=Get-Transfer $item $now
        if((!$t.Total -and !$t.Stalled) -or (($t.Sparse -or $item.Size -eq $t.Total) -and $t.Received -lt $t.Total -and $now-$t.Changed -lt 30000)){
            $browser.pending[$item.Path]=$t
        }
    }
    if(!$browser.pending.Count){return}
    try{
        if(!('DownloadsTray.BrowserProgress' -as [type])){Add-Type -LiteralPath "$root\BrowserProgress.dll"}
        $browser.job=[DownloadsTray.BrowserProgress]::ReadAsync($browser.local,[string[]]$browser.pending.Keys)
    }catch{$browser.pending.Clear();$browser.next=$now+30000}
}
function Update-ProgressRows {
    $now=[Environment]::TickCount64
    $state.sampleAt=$now+1000
    $active=@{}
    foreach($item in $state.items){
        if(!$item.Active){break}
        $active[$item.Path]=$item
    }
    $hint=$preview.IsVisible -and $preview.Tag.Active
    if($hint -and !$active.ContainsKey($preview.Tag.Path)){$active[$preview.Tag.Path]=$preview.Tag}
    Update-BrowserSizes $now $active.Values
    foreach($item in $active.Values){
        $file=[FileInfo]::new($item.Path)
        if(!$file.Exists -or $file.CreationTimeUtc -ne $item.Created){$state.stamp=$null;continue}
        $t=Get-Transfer $item $now
        $item.Size=$file.Length
        $t.Sparse=[bool]($file.Attributes -band [FileAttributes]::SparseFile)
        Update-Transfer $t $item.Size $now
        if($hint -and $preview.Tag.Path -eq $item.Path){
            Set-ProgressView $item $preview.FindName('Progress') $preview.FindName('State')
        }
    }
    if(!$panel.IsVisible -and !$test){$state.dirty=$true;return}
    foreach($row in $rows.Children){
        $ui=$row.Tag
        $item=$active[$ui.FileBtn.Tag.Path]
        if($item){Set-ProgressView $item $ui.Progress $ui.Meta $ui.FileBtn}
    }
}
function Set-FileWindow([int]$index){
    $state.offset=[math]::Clamp($index,0,[math]::Max(0,$state.order.Count-$state.limit))
    $count=[math]::Min($state.limit,$state.order.Count)
    $items=[object[]]::new($count)
    for($i=0;$i -lt $count;$i++){
        $items[$i]=New-DownloadItem $state.order[$state.offset+$i]
    }
    $state.items=$items
    $state.dirty=$true
}
function Move-FileWindow([int]$index){
    if($state.modal -or $gesture.dragging -or $gesture.button -or $state.error){return}
    $scroll.Value=[math]::Clamp($index,0,[int]$scroll.Maximum)
}
$scroll.Add_ValueChanged({
    if($state.syncScroll -or $state.error){return}
    $next=[int][math]::Round($this.Value)
    if($next -eq $state.offset){return}
    Set-FileWindow $next
    Update-List $true
})
$panel.Add_PreviewMouseWheel({
    if($scroll.Maximum -le 0){return}
    $_.Handled=$true
    if($state.wheel*$_.Delta -lt 0){$state.wheel=0}
    $lines=[SystemParameters]::WheelScrollLines
    if($lines -lt 0){$lines=$state.limit}
    $state.wheel+=$_.Delta*[math]::Min($lines,$state.limit)
    $step=[int][math]::Truncate($state.wheel/120.0)
    $state.wheel-=$step*120
    if($step){Move-FileWindow ($state.offset-$step)}
})
function Read-Folder([bool]$force=$false){
    $dir=[DirectoryInfo]::new($folder)
    $stamp=$dir.LastWriteTimeUtc.Ticks
    if(!$force -and !$state.error -and $stamp -eq $state.stamp -and [datetime]::UtcNow -lt $state.next){
        if($state.active){Update-ProgressRows}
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
    # Sort file metadata once per scan. Scrolling only rebinds the visible slots.
    $order=[FileInfo[]]::new($all.Length)
    $count=0
    $mode=$state.sort
    if($mode -eq 'Newest'){
        $keys=[long[]]::new($all.Length)
    }else{
        $keys=[ValueTuple[int,long,string,string][]]::new($all.Length)
        $descending=$mode -in 'NameDesc','TypeDesc','Largest'
        $busyRank=if($descending){1}else{-1}
    }
    $active=0;$added=0;$newest=$null;$latest=-1L
    # A partial file outranks every completed file.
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
        if($busy){$active++}
        $order[$count]=$f
        if($mode -eq 'Newest'){
            if($busy){$ticks+=$offset}
            $keys[$count]=-$ticks
        }else{
            $group=0;$number=0L;$type=''
            if($busy){$group=$busyRank;$number=$busyRank*$ticks}
            elseif($mode -eq 'Oldest'){$number=$ticks}
            elseif($mode -in 'Largest','Smallest'){$number=$f.Length}
            elseif($mode -in 'TypeAsc','TypeDesc'){$type=$f.Extension.ToUpperInvariant()}
            $keys[$count]=[ValueTuple[int,long,string,string]]::new($group,$number,$type,$f.Name.ToUpperInvariant())
        }
        $count++
    }
    foreach($path in @($state.fresh.Keys)){if(!$found.Contains($path)){$state.fresh.Remove($path)}}
    foreach($path in @($transfers.Keys)){if(!$found.Contains($path)){$transfers.Remove($path)}}
    if(!$active){$browser.job=$null;$browser.pending.Clear();$browser.next=0L}
    if($preview.IsVisible -and $preview.Tag.Active -and !$found.Contains($preview.Tag.Path)){$preview.Hide()}
    [array]::Resize([ref]$order,$count)
    [array]::Sort($keys,$order,0,$count)
    if($mode -ne 'Newest' -and $descending){[array]::Reverse($order)}
    $start=$state.offset
    if($start -and $state.items.Count){
        $top=$state.items[0].Path
        for($i=0;$i -lt $count;$i++){
            if($order[$i].FullName -eq $top){$start=$i;break}
        }
    }
    foreach($path in @($selection.paths.Keys)){
        if(!$found.Contains($path)){$selection.paths.Remove($path)}
    }
    if($selection.anchor -and !$found.Contains($selection.anchor)){$selection.anchor=$null}
    $state.error=$false;$state.stamp=$stamp;$state.next=[datetime]::UtcNow.AddSeconds(30)
    $state.order=$order;$state.limit=$limit;$state.files=$found;$state.first=$false;$state.active=$active
    Set-FileWindow $start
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
function Test-CurrentFile($entry){
    if(!$entry -or $entry.Active){return $false}
    $file=[FileInfo]::new($entry.Path)
    return ($file.Exists -and $file.DirectoryName -eq $folder -and $file.CreationTimeUtc -eq $entry.Created)
}
function New-RecycleDialog($batch){
    $dialog=[Markup.XamlReader]::Parse((Read-View 'Confirm.xaml'))
    $dialog.Owner=$panel
    foreach($key in $panel.Resources.Keys){
        if($key -is [string]){$dialog.Resources[$key]=$panel.Resources[$key]}
    }
    $n=$batch.Count
    $question=if($polish){
        $what=if($n -eq 1){'plik'}elseif($n -le 4){"$n pliki"}else{"$n plików"}
        "Przenieść $what do Kosza?"
    }elseif($n -eq 1){'Move this file to the Recycle Bin?'}else{"Move $n files to the Recycle Bin?"}
    $dialog.FindName('Question').Text=$question
    $dialog.FindName('Location').Text=$folder
    $dialog.FindName('Location').ToolTip=$folder
    foreach($entry in $batch){
        $glyph=[string][char]0xE7C3
        $picture=$null
        foreach($row in $rows.Children){
            $ui=$row.Tag
            if($ui.FileBtn.Tag.Path -cne $entry.Path){continue}
            $picture=$ui.Thumbnail.Background
            $glyph=if($picture){''}else{$ui.Ext.Text}
            break
        }
        [void]$dialog.FindName('Batch').Items.Add([pscustomobject]@{
            Name=$entry.Name;Details=(Format-Details $entry);Picture=$picture;Glyph=$glyph
        })
    }
    $dialog.Add_ContentRendered({[void]$this.FindName('Cancel').Focus()})
    $dialog.FindName('Cancel').Add_Click({[System.Windows.Window]::GetWindow($this).DialogResult=$false})
    $dialog.FindName('Recycle').Add_Click({[System.Windows.Window]::GetWindow($this).DialogResult=$true})
    return $dialog
}
function Confirm-Recycle($batch){
    $dialog=New-RecycleDialog $batch
    return $dialog.ShowDialog() -eq $true
}
function Move-FileToBin([string]$path){
    [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($path,
        [Microsoft.VisualBasic.FileIO.UIOption]::AllDialogs,
        [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin,
        [Microsoft.VisualBasic.FileIO.UICancelOption]::ThrowException)
}
function Invoke-RecycleSelection {
    if($gesture.dragging -or $state.modal -or !$selection.paths.Count){return}
    $batch=@(Get-SelectedItems)
    if(!$batch.Count -or $batch.Count -ne $selection.paths.Count){return}
    $state.modal=$true
    try {
        $drive=[Path]::GetPathRoot($folder)
        if($drive.StartsWith('\\') -or [DriveInfo]::new($drive).DriveType -ne 'Fixed'){
            $msg=if($polish){'Kosz jest dostępny tylko dla lokalnych dysków stałych.'}else{'Recycling is available only on local fixed drives.'}
            [void][System.Windows.MessageBox]::Show($panel,$msg,'Downloads Tray')
            return
        }
        if(!(Confirm-Recycle $batch)){return}
        foreach($file in $batch){
            if(!(Test-CurrentFile $file)){throw 'File changed'}
            if(([File]::GetAttributes($file.Path) -band [FileAttributes]::ReparsePoint) -ne 0){throw 'Link or cloud placeholder'}
        }
        foreach($file in $batch){
            if(!(Test-CurrentFile $file)){throw 'File changed'}
            Move-FileToBin $file.Path
        }
    }catch [OperationCanceledException]{
        return
    }catch{
        $msg=if($polish){'Nie udało się przenieść wszystkich plików do Kosza. Sprawdź listę i folder.'}else{'Some files could not be recycled. Check the list and the folder.'}
        [void][System.Windows.MessageBox]::Show($panel,$msg,'Downloads Tray')
    }finally{
        $state.modal=$false
        Read-Folder $true
        if($state.dirty){Update-List}
    }
}
function Clear-Viewer {
    $photos.queue.Remove($viewer)
    $viewer.Tag=$null
    $viewer.FindName('OpenFile').Tag=$null
    $viewer.FindName('Picture').Source=$null
    $viewer.FindName('Picture').Visibility='Collapsed'
    $viewer.FindName('Document').Text=''
    $viewer.FindName('Document').Visibility='Collapsed'
    $viewer.FindName('Info').Visibility='Visible'
}
function Set-PreviewContent($entry){
    Clear-Viewer
    $viewer.FindName('OpenFile').Tag=$entry
    $viewer.FindName('TitleText').Text=$entry.Name
    $viewer.FindName('TitleText').ToolTip=$entry.Path
    $viewer.FindName('Details').Text=Format-Details $entry
    $viewer.FindName('InfoText').Text=if($polish){"Brak podglądu tego formatu."}else{"No preview available for this format."}
    $ext=[Path]::GetExtension($entry.Path).ToLowerInvariant()
    $viewer.FindName('OpenLabel').Text=if($ext -in '.txt','.pdf','.docx','.xlsx','.pptx','.odt','.ods','.odp','.csv','.jpg','.jpeg','.webp','.png','.gif','.bmp','.heic','.avif','.mp3','.wav','.mp4','.mov','.m4a','.mkv','.webm','.zip'){Localize 'Otwórz plik'}else{Localize 'Pokaż w folderze'}
    try{
        if($ext -match $documentPattern){
            $viewer.FindName('InfoText').Text=if($polish){'Wczytywanie…'}else{'Loading…'}
            Request-Thumbnail $entry $viewer $null $null
            return
        }elseif($ext -match $photoPattern){
            $viewer.FindName('Picture').Source=& $photoReader $entry.Path 1600
            $viewer.FindName('Picture').Visibility='Visible'
        }elseif($ext -in '.txt','.md','.log','.csv','.tsv','.ini','.yaml','.yml','.json','.xml','.html','.htm','.css','.js','.ts','.ps1','.py','.cs','.sql','.svg','.toml','.srt'){
            # Render as plain text only. Never execute scripts or resolve links.
            $reader=[StreamReader]::new($entry.Path,[Text.Encoding]::UTF8,$true)
            try{
                $buf=[char[]]::new(32769)
                $n=$reader.ReadBlock($buf,0,$buf.Length)
                $value=[string]::new($buf,0,[math]::Min(32768,$n))
                if($n -gt 32768){$value+=[Environment]::NewLine+'…'}
            }finally{$reader.Dispose()}
            $doc=$viewer.FindName('Document')
            $doc.Text=$value
            $doc.Visibility='Visible'
            $doc.ScrollToHome()
        }else{return}
        $viewer.FindName('Info').Visibility='Collapsed'
    }catch{
        $viewer.FindName('InfoText').Text=if($polish){'Nie można wyświetlić podglądu.'}else{'Unable to display preview.'}
    }
}
function Show-FilePreview($entry){
    if($state.modal -or $gesture.dragging -or !(Test-CurrentFile $entry)){return}
    $state.modal=$true
    try{
        Set-PreviewContent $entry
        $viewer.Width=[math]::Min(720,[SystemParameters]::WorkArea.Width-24)
        $viewer.Height=[math]::Min(520,[SystemParameters]::WorkArea.Height-24)
        $viewer.Owner=$panel
        [void]$viewer.ShowDialog()
    }finally{
        $state.modal=$false
        Clear-Viewer
        if($panel.IsVisible){[void]$panel.Activate()}
    }
}
function Show-SelectedPreview {
    if($selection.paths.Count -eq 1){Show-FilePreview (@($selection.paths.Values)[0]);return}
    foreach($row in $rows.Children){
        $entry=$row.Tag.FileBtn.Tag
        if(!$selection.paths.Count -and ($row.IsMouseOver -or $row.IsKeyboardFocusWithin)){Show-FilePreview $entry;return}
    }
}
$viewer.FindName('TitleBar').Add_MouseLeftButtonDown({if(!$viewer.FindName('CloseViewer').IsMouseOver){$viewer.DragMove()}})
$viewer.FindName('CloseViewer').Add_Click({$viewer.Hide()})
$viewer.FindName('OpenFile').Add_Click({
    $entry=$this.Tag
    $viewer.Hide()
    if(Test-CurrentFile $entry){Open-Item $entry $false}
})
$viewer.Add_Closing({if(!$state.exit){$_.Cancel=$true;$viewer.Hide()}})
$viewer.Add_PreviewKeyDown({
    if($_.Key -in 'Space','Escape'){$_.Handled=$true;if(!$_.IsRepeat){$viewer.Hide()}}
})
function Show-Panel([bool]$keepSelection=$false) {
    $menu.Hide()
    $preview.Hide()
    if(!$panel.IsVisible){
        $state.wheel=0
        if($state.offset){Set-FileWindow 0}
        if(!$keepSelection -and $selection.paths.Count){Clear-FileSelection}
        $selection.anchor=$null
        if($state.dirty -or $state.day -ne [datetime]::Today){Update-List}
        if($state.fresh.Count){$state.fresh.Clear();Update-Icon}
        Show-View $panel
        # Check for changes after showing the cached panel, never before first paint.
        Request-Refresh
    }
    [void]$panel.Activate()
}
$panel.Add_Deactivated({$gesture.button=$null;if(!$state.modal){$panel.Hide();$state.closed=[datetime]::UtcNow}})
$panel.FindName('Trash').Add_Click({Invoke-RecycleSelection})
$panel.FindName('Inspect').Add_Click({Show-SelectedPreview})
$panel.FindName('ClearSelection').Add_Click({Clear-FileSelection})
$panel.FindName('CopySelection').Add_Click({Copy-SelectedFiles})
$panel.Add_PreviewKeyDown({
    $key=if($_.Key -eq 'System'){$_.SystemKey}else{$_.Key}
    if($key -eq 'Apps' -or ($key -eq 'F10' -and [System.Windows.Input.Keyboard]::Modifiers -eq 'Shift')){
        $_.Handled=$true
        if(!$_.IsRepeat){Show-Options $true}
    }elseif($key -in 'PageUp','PageDown','Prior','Next','Home','End','Up','Down'){
        $_.Handled=$true
        $next=switch([string]$key){
            'Home'{0}
            'End'{$scroll.Maximum}
            'Up'{$state.offset-1}
            'Down'{$state.offset+1}
            {$_ -in 'PageUp','Prior'}{$state.offset-$state.limit}
            default{$state.offset+$state.limit}
        }
        Move-FileWindow $next
    }elseif($_.Key -eq 'Delete'){
        $_.Handled=$true
        if(!$_.IsRepeat){Invoke-RecycleSelection}
    }elseif($_.Key -eq 'Space' -and !$_.IsRepeat){
        $_.Handled=$true
        Show-SelectedPreview
    }elseif($_.Key -eq 'Escape'){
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
function Update-SortLabels {
    $menu.FindName('SortSummary').Text=$sortLabels[$state.sort]
    foreach($choice in $menu.FindName('SortChoices').Children){
        $choice.Content.Children[0].Visibility=if($choice.Tag -eq $state.sort){'Visible'}else{'Hidden'}
    }
}
function Set-SortMode([string]$mode){
    if(!$sortLabels.Contains($mode)){throw 'Invalid sort mode'}
    if($mode -eq $state.sort){return}
    if($mode -eq 'Newest'){[File]::Delete($sortFile)}
    else{
        [void][Directory]::CreateDirectory([Path]::GetDirectoryName($sortFile))
        [File]::WriteAllText($sortFile,$mode)
    }
    $state.sort=$mode
    $state.offset=$state.wheel=0
    Update-SortLabels
    Update-FolderLabels
    Read-Folder $true
    if($state.dirty){Update-List}
}
function Show-SortOptions([bool]$show){
    $menu.FindName('MainOptions').Visibility=if($show){'Collapsed'}else{'Visible'}
    $menu.FindName('SortOptions').Visibility=if($show){'Visible'}else{'Collapsed'}
    if(!$menu.IsVisible){return}
    $menu.UpdateLayout()
    $area=[SystemParameters]::WorkArea
    $menu.Top=[math]::Max($area.Top+8,[math]::Min($state.menuTop,$area.Bottom-$menu.ActualHeight-8))
    if($show){
        foreach($choice in $menu.FindName('SortChoices').Children){
            if($choice.Tag -eq $state.sort){[void]$choice.Focus();break}
        }
    }else{[void]$menu.FindName('SortBy').Focus()}
}
foreach($mode in $sortLabels.Keys){
    $choice=[Markup.XamlReader]::Parse(@'
<Button xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" Height="34">
 <StackPanel Orientation="Horizontal">
  <TextBlock FontFamily="Segoe Fluent Icons" FontSize="16" Margin="10,0,12,0" VerticalAlignment="Center" Text="&#xE73E;" Foreground="{DynamicResource Accent}"/>
  <TextBlock VerticalAlignment="Center"/>
 </StackPanel>
</Button>
'@)
    $choice.Tag=$mode
    $choice.Content.Children[1].Text=$sortLabels[$mode]
    $choice.Add_Click({
        $menu.Hide()
        try{Set-SortMode $this.Tag}
        catch{
            Save-Failure $_
            $msg=if($polish){'Nie udało się zmienić sortowania.'}else{'Unable to change the sort order.'}
            [void][System.Windows.MessageBox]::Show($msg,'Downloads Tray')
        }
        Show-Panel $state.fromPanel
    })
    [void]$menu.FindName('SortChoices').Children.Add($choice)
}
Update-SortLabels
$menu.FindName('SortBy').Add_Click({Show-SortOptions $true})
$menu.FindName('SortBack').Add_Click({Show-SortOptions $false})
function Show-Options([bool]$keyboard=$false) {
    $preview.Hide()
    $state.fromPanel=$panel.IsVisible
    Show-SortOptions $false
    $point=if($keyboard){$panel.PointToScreen([System.Windows.Point]::new(32,40))}else{[System.Windows.Forms.Cursor]::Position}
    $menu.FindName('HintGlyph').Visibility=if($state.preview){'Visible'}else{'Hidden'}
    $menu.FindName('BrowserGlyph').Visibility=if($browser.enabled){'Visible'}else{'Hidden'}
    $menu.FindName('LoginGlyph').Visibility=if([File]::Exists($link)){'Visible'}else{'Hidden'}
    $panel.Hide()
    $menu.Opacity=0
    $menu.Show();$menu.UpdateLayout()
    $transform=[PresentationSource]::FromVisual($menu).CompositionTarget.TransformFromDevice
    $where=$transform.Transform([System.Windows.Point]::new($point.X,$point.Y))
    $area=[SystemParameters]::WorkArea
    $menu.Left=[math]::Max($area.Left+8,[math]::Min($where.X-20,$area.Right-$menu.ActualWidth-8))
    $state.menuTop=$where.Y+4
    $menu.Top=[math]::Max($area.Top+8,[math]::Min($state.menuTop,$area.Bottom-$menu.ActualHeight-8))
    $menu.Opacity=1
    [void]$menu.Activate()
    if($keyboard){[void]$menu.FindName('ChooseFolder').Focus()}
}
function Set-WatchedPath([string]$path){
    $path=[Path]::TrimEndingDirectorySeparator([Path]::GetFullPath($path))
    if($path -eq $folder){return}
    if($path -eq $downloads){[File]::Delete($configFile)}
    else{
        $probe=[Directory]::EnumerateFiles($path).GetEnumerator()
        try{[void]$probe.MoveNext()}finally{$probe.Dispose()}
        [void][Directory]::CreateDirectory([Path]::GetDirectoryName($configFile))
        [File]::WriteAllText($configFile,$path)
    }
    $refresh.Stop()
    if($monitor.watcher){$monitor.watcher.Dispose();$monitor.watcher=$null}
    $monitor.pending=$false
    $script:folder=$path
    Reset-Transfers
    $state.offset=$state.wheel=0
    $state.order=@()
    $preview.Hide()
    $selection.paths.Clear();$selection.anchor=$null;$feedback.until=[datetime]::MinValue
    $state.items=@();$state.active=0;$state.fresh.Clear();$state.files=$null
    $state.stamp=$null;$state.first=$true;$state.error=$false;$state.dirty=$true
    Update-FolderLabels
    if(!$test){Start-FolderMonitor}
    Read-Folder $true
    if($state.dirty){Update-List}
    Update-Icon
}
function Choose-WatchedPath([bool]$reset){
    $menu.Hide()
    $state.modal=$true
    try{
        if($reset){Set-WatchedPath $downloads}
        else{
            $dialog=[FolderBrowserDialog]::new()
            try{
                $dialog.Description=Localize 'Wybierz folder…'
                $dialog.UseDescriptionForTitle=$true
                if([Directory]::Exists($folder)){$dialog.SelectedPath=$folder}
                if($dialog.ShowDialog() -eq [DialogResult]::OK){Set-WatchedPath $dialog.SelectedPath}
            }finally{$dialog.Dispose()}
        }
    }catch{
        $message=if($polish){'Nie można otworzyć lub zapamiętać folderu.'}else{'Cannot open or save this folder.'}
        [void][System.Windows.MessageBox]::Show($message,'Downloads Tray')
    }finally{$state.modal=$false}
    Show-Panel
}
$menu.FindName('ChooseFolder').Add_Click({Choose-WatchedPath $false})
$menu.FindName('ResetFolder').Add_Click({Choose-WatchedPath $true})
$menu.Add_Deactivated({$menu.Hide()})
$menu.Add_PreviewKeyDown({
    if($_.Key -in 'Escape','Left' -and $menu.FindName('SortOptions').Visibility -eq 'Visible'){
        $_.Handled=$true;Show-SortOptions $false
    }elseif($_.Key -eq 'Right' -and $menu.FindName('SortBy').IsKeyboardFocused){
        $_.Handled=$true;Show-SortOptions $true
    }elseif($_.Key -eq 'Escape'){$menu.Hide()}
})
$menu.Add_Closing({if(!$state.exit){$_.Cancel=$true;$menu.Hide()}})
$menu.FindName('Recent').Add_Click({$menu.Hide();Show-Panel})
$menu.FindName('OpenFolder').Add_Click({$menu.Hide();Open-Item $null $true})
$menu.FindName('Hint').Add_Click({
    $menu.Hide()
    $state.preview=!$state.preview
    if(!$state.preview){$preview.Hide()}
    if(!$test){if($state.preview){[File]::Delete($hideFile)}else{[File]::WriteAllText($hideFile,'')}}
})
$menu.FindName('BrowserProgress').Add_Click({
    $menu.Hide()
    try{
        if($browser.enabled){[File]::Delete($progressFile)}
        else{
            [void][Directory]::CreateDirectory([Path]::GetDirectoryName($progressFile))
            [File]::WriteAllText($progressFile,'')
        }
        $browser.enabled=!$browser.enabled
        Reset-Transfers
        $state.dirty=$true
    }catch{Save-Failure $_}
})
$menu.FindName('Login').Add_Click({
    $menu.Hide()
    if(!$test){if([File]::Exists($link)){[File]::Delete($link)}else{Set-LoginShortcut}}
})
$menu.FindName('ExitApp').Add_Click({$menu.Hide();$state.exit=$true})
$panel.FindName('Header').Add_PreviewMouseRightButtonUp({$_.Handled=$true;Show-Options})
$clickTray={
    if($state.modal){return}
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
    return ($state.modal -or $gesture.dragging -or $gesture.button -or ($panel.IsVisible -and [System.Windows.Input.Mouse]::LeftButton -eq 'Pressed'))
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
            if($this -ne $monitor.watcher){return}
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
        }elseif($state.active -and !$state.error -and ($panel.IsVisible -or $preview.IsVisible -or [Environment]::TickCount64 -ge $state.sampleAt)){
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
    $photoTimer.Stop()
    if($photos.worker){$photos.worker.Dispose()}
    if($photos.runspace){$photos.runspace.Dispose()}
    $refresh.Stop()
    if($monitor.watcher){$monitor.watcher.Dispose()}
    if($monitor.bridge){$monitor.bridge.Dispose()}
    $tray.Visible=$false;$tray.Dispose();$signal.Dispose();$stopSignal.Dispose()
    foreach($i in $icons){$i.Dispose()}
}
