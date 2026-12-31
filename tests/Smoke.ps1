using namespace System.IO
using namespace System.Windows
using namespace System.Windows.Forms
using namespace System.Windows.Threading
#requires -Version 7.2
param([switch]$Render,[ValidateSet('pl','en')][string]$Ui='en',[string]$AppPath)
$ErrorActionPreference='Stop'
$repository=Split-Path -Parent $PSScriptRoot
$fixture=Join-Path ([Path]::GetTempPath()) ('PobraneTests-'+[guid]::NewGuid().ToString('N'))
[void][Directory]::CreateDirectory($fixture)
$alternate=Join-Path $fixture 'Próba [2]'
[void][Directory]::CreateDirectory($alternate)
$names=@('Grafika.png','Plan podróży.pdf','Prezentacja.pptx','Notatki.docx','Załącznik [1].pptx','Raport.xlsx.crdownload')
try {
    foreach($name in $names){
        $path=Join-Path $fixture $name
        [File]::WriteAllText($path,'test')
    }
    if(!$AppPath){$AppPath=Join-Path $repository 'app\DownloadsTray.ps1'}
    . $AppPath -TestFolder $fixture -Language $Ui
    if($folder -ne $fixture -or !$test){throw 'Expected isolated test folder'}
    # A generated landscape exercises downsampling without private photos or network access.
    $canvas=[Drawing.Bitmap]::new(960,720)
    $g=[Drawing.Graphics]::FromImage($canvas)
    $sky=[Drawing.Drawing2D.LinearGradientBrush]::new($g.VisibleClipBounds,[Drawing.Color]::Coral,[Drawing.Color]::Moccasin,90.0)
    try{
        $g.FillRectangle($sky,0,0,960,720)
        $g.FillEllipse([Drawing.Brushes]::Cornsilk,530,122,214,214)
        $g.FillEllipse([Drawing.Brushes]::IndianRed,260,344,1050,760)
        $g.FillEllipse([Drawing.Brushes]::DarkSlateBlue,-750,278,1450,900)
        $g.FillEllipse([Drawing.Brushes]::MidnightBlue,-20,480,1560,760)
        $canvas.Save((Join-Path $fixture 'Grafika.png'),[Drawing.Imaging.ImageFormat]::Png)
    }finally{$g.Dispose();$canvas.Dispose();$sky.Dispose()}
    & "$PSScriptRoot\DemoFiles.ps1" -Folder $fixture
    for($i=0;$i -lt $names.Count;$i++){
        [File]::SetLastWriteTimeUtc((Join-Path $fixture $names[$i]),[datetime]::UtcNow.AddSeconds($i+1))
    }
    Update-Theme
    Read-Folder $true
    Initialize-Panel
    if($panel.FindName('More') -or !$panel.FindName('Header')){throw 'Unexpected menu button'}
    $initialRow=$rows.Children[0]
    $done=@($state.items | Where-Object {!$_.Active})
    if($done.Count -ne 5 -or $rows.Children.Count -ne 6){throw 'fixture'}
    function Assert-Picks([int]$count){
        $picked=@($rows.Children | Where-Object {$_.FindName('Pick').IsChecked})
        if($picked.Count -ne $count -or $selection.paths.Count -ne $count){throw "selected $($picked.Count) vs $count"}
        $heading=if($Ui -eq 'pl'){"Zaznaczono $count"}else{"$count selected"}
        if($count -and $panel.FindName('Heading').Text -ne $heading){throw 'heading'}
        foreach($child in $picked){if($child.FindName('Highlight').Visibility -ne 'Visible'){throw 'highlight'}}
    }
    function Get-Control($item,$id){
        foreach($row in $rows.Children){if($row.FindName('FileBtn').Tag.Path -eq $item.Path){return $row.FindName($id)}}
        throw 'not found'
    }
    function Click-Control($b){$b.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent,$b))}
    function Open-Item($entry,[bool]$reveal){$state.testClick=$entry.Path}
    Assert-Picks 0
    Click-Control (Get-Control $done[0] FileBtn)
    if($state.testClick -ne $done[0].Path){throw 'single click'}
    $state.testClick=$null
    Click-Control (Get-Control $done[0] Pick)
    Assert-Picks 1
    Click-Control (Get-Control $done[2] FileBtn)
    Assert-Picks 2
    Invoke-RowAction $done[4] $false 'Control'
    Assert-Picks 3
    if($state.testClick){throw 'opened when selected'}
    $photo=$done | Where-Object Name -eq 'Grafika.png'
    $thumb=Get-Control $photo Thumbnail
    $clock=[Diagnostics.Stopwatch]::StartNew()
    while($photoTimer.IsEnabled -and $clock.ElapsedMilliseconds -lt 16000){
        [Dispatcher]::CurrentDispatcher.Invoke([Action]{},[DispatcherPriority]::ApplicationIdle)
        Start-Sleep -Milliseconds 10
    }
    if($thumb.Visibility -ne 'Visible' -or $thumb.Background.ImageSource.PixelWidth -ne 640){throw "Missing thumbnail $($photos.worker.Streams.Error)"}
    $tip=(Get-Control $photo FileBtn).ToolTip
    $tip.Measure([System.Windows.Size]::new(500,500))
    $tip.Arrange([System.Windows.Rect]::new($tip.DesiredSize))
    if($tip.Content -ne $thumb.Background.ImageSource -or $tip.ActualWidth -lt 320){throw "Hover image $($tip.ActualWidth)"}
    Request-Thumbnail $photo $preview.FindName('Thumbnail') $preview.FindName('StatusIcon') $null
    if($preview.FindName('Thumbnail').Background.ImageSource -ne $tip.Content){throw 'Notification thumbnail'}
    'PASS - thumbnail and hover preview'
    $widths=@(640,960,1080,810,960)
    foreach($i in 1..4){
        $document=$done | Where-Object Name -eq $names[$i]
        $source=(Get-Control $document Thumbnail).Background.ImageSource
        if(!$source -or [math]::Abs($source.PixelWidth-$widths[$i]) -gt 1){throw "Wrong preview for $($document.Name) $($source.PixelWidth)"}
        Set-PreviewContent $document
        if($viewer.FindName('Picture').Source -ne $source){throw 'Cached preview mismatch'}
        Clear-Viewer
    }
    'PASS - PDF, PPTX with and without thumbnail, DOCX'
    # Exercise both modal results without passing any file to the shell.
    foreach($action in 'Cancel','Recycle'){
        $batch=if($action -eq 'Cancel'){@($photo)}else{$done[0,2,4]}
        $dialog=New-RecycleDialog @($batch)
        $dialog.FindName('Location').Text=if($Ui -eq 'pl'){'Pobrane'}else{'Downloads'}
        $dialog.WindowStartupLocation='Manual'
        $dialog.Left=-4400;$dialog.Top=-4400
        $dialog.Opacity=0
        if(!$dialog.FindName('Cancel').IsDefault -or $dialog.FindName('Batch').Items.Count -ne @($batch).Count){throw 'Confirmation dialog'}
        $dialog.Add_ContentRendered({
            $this.Opacity=1
            if($Render -and $action -eq 'Recycle'){
                $bmp=[Media.Imaging.RenderTargetBitmap]::new([int]$this.ActualWidth,[int]$this.ActualHeight,96,96,[Media.PixelFormats]::Pbgra32)
                $bmp.Render($this)
                $encoder=[Media.Imaging.PngBitmapEncoder]::new()
                $encoder.Frames.Add([Media.Imaging.BitmapFrame]::Create($bmp))
                $target=[File]::Create((Join-Path $repository 'docs\confirm.png'))
                try{$encoder.Save($target)}finally{$target.Dispose()}
            }
            Click-Control ($this.FindName($action))
        })
        if($dialog.ShowDialog() -ne ($action -eq 'Recycle')){throw 'Wrong dialog result'}
    }
    'PASS - themed recycle dialog, cancel by default and explicit confirmation'
    if($Render){
        $panel.Left=-4400;$panel.Top=-4400;$panel.ShowActivated=$false;$panel.Show()
        $panel.UpdateLayout()
        $bmp=[Media.Imaging.RenderTargetBitmap]::new([int]$panel.ActualWidth,[int]$panel.ActualHeight,96,96,[Media.PixelFormats]::Pbgra32)
        $bmp.Render($panel)
        $enc=[Media.Imaging.PngBitmapEncoder]::new()
        $enc.Frames.Add([Media.Imaging.BitmapFrame]::Create($bmp))
        $file=[File]::Create((Join-Path $repository 'docs\panel.png'))
        try{$enc.Save($file)}finally{$file.Dispose()}
        $panel.Hide()
    }
    Read-Folder $true
    Update-List
    Assert-Picks 3
    if($rows.Children[0] -ne $initialRow){throw 'Refresh recreated controls'}
    'PASS - click, checkbox, Ctrl, refresh'
    $want=@($done[0].Path,$done[2].Path,$done[4].Path)
    # Capture the payload in memory. Running the tests leaves the user's clipboard intact.
    function Write-FileClipboard($data){$state.clipboard=$data}
    $copy=$panel.FindName('CopySelection')
    if($copy.Visibility -ne 'Visible'){throw 'Copy command missing'}
    Click-Control $copy
    if(($state.clipboard.GetFileDropList() -join '|') -cne ($want -join '|')){throw 'Wrong clipboard payload'}
    if([BitConverter]::ToInt32($state.clipboard.GetData('Preferred DropEffect').ToArray(),0) -ne 1){throw 'Clipboard must copy'}
    $confirmation=if($Ui -eq 'pl'){'Skopiowano 3'}else{'Copied 3'}
    if(!$feedback.ok -or $panel.FindName('Heading').Text -ne $confirmation){throw 'Missing confirmation'}
    'PASS - clipboard payload, copy effect and feedback'
    foreach($move in $false,$true){
        $transfer=New-FileTransfer $done[2] $move
        $data=$transfer.Data
        if(($data.GetFileDropList() -join '|') -cne ($want -join '|')){throw 'drop list order'}
        $fmt=[Runtime.InteropServices.ComTypes.FORMATETC]::new()
        $fmt.cfFormat=15
        $fmt.dwAspect='DVASPECT_CONTENT'
        $fmt.lindex=-1
        $fmt.tymed='TYMED_HGLOBAL'
        $com=[Runtime.InteropServices.ComTypes.IDataObject]
        $hr=$com.GetMethod('QueryGetData').Invoke($data,[object[]]@($fmt))
        if($hr -ne 0){throw "CF_HDROP $hr"}
        if([int]$transfer.Effect -ne 1+[int]$move){throw 'effect'}
        "PASS - CF_HDROP, 3 paths, $($transfer.Effect)"
    }
    function Send-FileDrop($button,$transfer){$state.testCount=$transfer.Data.GetFileDropList().Count;return [System.Windows.DragDropEffects]::None}
    Start-FileDrag (Get-Control $done[4] FileBtn) $false
    if($state.testCount -ne 3 -or $gesture.dragging){throw 'integration'}
    if((New-FileTransfer $done[1] $false).Data.GetFileDropList().Count -ne 1){throw 'unselected drag'}
    Invoke-RowAction $done[1] $false 'Shift'
    Assert-Picks 4
    Invoke-RowAction $done[0] $false ([System.Windows.Input.ModifierKeys]::Control -bor [System.Windows.Input.ModifierKeys]::Shift)
    Assert-Picks 5
    Invoke-RowAction $done[3] $false 'Control'
    Assert-Picks 4
    Click-Control ($panel.FindName('ClearSelection'))
    Assert-Picks 0
    if($copy.Visibility -ne 'Collapsed'){throw 'Copy command should be hidden'}
    Select-VisibleFiles
    Assert-Picks 5
    if((New-FileTransfer $done[2] $false).Data.GetFileDropList().Count -ne 5){throw 'all'}
    $partial=($state.items | Where-Object Active | Select-Object -First 1)
    if((Get-Control $partial Pick).Visibility -ne 'Hidden' -or (New-FileTransfer $partial $false)){throw 'partial'}
    [File]::Delete((Join-Path $fixture 'Prezentacja.pptx'))
    $remaining=$done | Where-Object Name -ne 'Prezentacja.pptx' | Select-Object -First 1
    if(New-FileTransfer $remaining $true){throw 'missing file'}
    $state.clipboard=$null
    Click-Control $copy
    if($state.clipboard -or $feedback.ok){throw 'Should not copy partial selection'}
    Read-Folder $true
    Update-List
    Assert-Picks 4
    'PASS - Shift, Ctrl+Shift, select all, clear, partial and missing files, cancelled group drag mock'
    # Replace the active file with a completed one. The recycled row must now
    # expose the right file to the checkbox, click, and drag handlers.
    Clear-FileSelection
    [File]::AppendAllText($partial.Path,'12345')
    Update-ProgressRows
    if($initialRow.FindName('Meta').Text -notmatch '9 B'){throw 'Progress label not updated'}
    $bar=$initialRow.FindName('Progress')
    if(!$bar.IsIndeterminate -or $bar.Visibility -ne 'Visible' -or $browser.enabled){throw 'Unknown size or opt-in default'}
    # Synthetic Chromium DownloadDBEntry in a single LevelDB WriteBatch.
    function Pack-Number([long]$n){
        while($n -ge 128){[byte](128 -bor ($n -band 127));$n=$n -shr 7}
        [byte]$n
    }
    function Pack-Bytes([byte[]]$bytes){(Pack-Number $bytes.Length);$bytes}
    function New-TestRecord([string]$path,[int]$status){
        $pickle=[byte[]]::new(4)+[BitConverter]::GetBytes($path.Length)+[Text.Encoding]::Unicode.GetBytes($path)
        $started=[long]([File]::GetCreationTimeUtc($partial.Path).ToFileTimeUtc()/10000)
        $info=@(80,20,106)+(Pack-Bytes $pickle)+@(120,9,128,1)+(Pack-Number $started)+@(168,1,$status)
        $entry=@(10)+(Pack-Bytes (@(34)+(Pack-Bytes $info)))
        $key=[Text.Encoding]::ASCII.GetBytes('21_download,'+[guid]::NewGuid().ToString())
        $batch=[byte[]]::new(8)+[BitConverter]::GetBytes(1)+@(1)+(Pack-Bytes $key)+(Pack-Bytes $entry)
        [byte[]]::new(4)+[BitConverter]::GetBytes([uint16]$batch.Length)+@(1)+$batch
    }
    $profileDir=Join-Path $browser.local 'Vivaldi\User Data\Profile 1\shared_proto_db'
    [void][Directory]::CreateDirectory($profileDir)
    $dbFile=Join-Path $profileDir '000003.log'
    [File]::WriteAllBytes($dbFile,((New-TestRecord $partial.Path 0)+(New-TestRecord $partial.Path 1)+@(0,0,0,0,250,0,1)))
    $originalHash=(Get-FileHash -LiteralPath $dbFile).Hash
    Click-Control $menu.FindName('BrowserProgress')
    Update-ProgressRows
    if(!$browser.enabled -or !$browser.job -or !$browser.job.Wait(3000)){throw 'Missing background query'}
    Update-ProgressRows
    $t=$transfers[$partial.Path]
    if($t.Total -ne 20 -or $bar.Value -ne 45 -or $bar.IsIndeterminate){throw "Wrong progress $($bar.Value) / $($t.Total)"}
    if((Get-FileHash -LiteralPath $dbFile).Hash -ne $originalHash){throw 'Browser data changed'}
    Update-Transfer $t 10 ($t.Since+1000)
    Set-ProgressView $partial $bar $initialRow.Tag.Meta
    if($initialRow.Tag.Meta.Text -notmatch '50%.*~10 s.*1 B/s'){throw $initialRow.Tag.Meta.Text}
    Update-Transfer $t 10 ($t.Changed+5100)
    if(!$t.Stalled -or $t.Rate){throw 'Stale ETA'}
    Update-Transfer $t 2 ($t.Changed+5500)
    if($t.Rate -or $t.Bytes -ne 2){throw 'Restart after truncation'}
    Click-Control $menu.FindName('BrowserProgress')
    if($browser.enabled -or $transfers.Count -or [File]::Exists($progressFile)){throw 'Opt-out should clear data'}
    'PASS - local browser opt-in, read-only totals, percentage, ETA, stall and reset'
    $finished=Join-Path $fixture 'Prezentacja.pptx'
    [File]::Move($partial.Path,$finished)
    [File]::SetLastWriteTimeUtc($finished,[datetime]::UtcNow.AddSeconds(15))
    Read-Folder $true
    Update-List
    if($rows.Children[0] -ne $initialRow -or $state.active){throw 'Unexpected partial row state'}
    if($bar.Visibility -ne 'Collapsed' -or $bar.IsIndeterminate){throw 'Stale progress bar'}
    $pick=$initialRow.FindName('Pick')
    if($pick.Visibility -ne 'Visible' -or $pick.Tag.Path -ne $finished){throw 'Stale checkbox'}
    Click-Control $pick
    Assert-Picks 1
    Click-Control $copy
    if($state.clipboard.GetFileDropList()[0] -ne $finished){throw 'Stale file in copied data'}
    Clear-FileSelection
    Click-Control ($initialRow.FindName('FileBtn'))
    if($state.testClick -ne $finished){throw 'Stale click handler'}
    'PASS - cached controls, progress and completed file actions'
    $textFile=Join-Path $alternate 'test.txt'
    $imageFile=Join-Path $alternate 'test.png'
    [File]::WriteAllText($textFile,'Zażółć <b>safe</b>')
    [File]::WriteAllBytes($imageFile,[Convert]::FromBase64String('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='))
    Select-VisibleFiles
    Set-WatchedPath $alternate
    Assert-Picks 0
    if((Get-Control ($state.items | Where-Object Path -eq $textFile) Thumbnail).Visibility -ne 'Collapsed'){throw 'Stale image'}
    if((Get-WatchedPath) -ne $alternate -or $state.items.Count -ne 2 -or $state.fresh.Count){throw 'Folder switch'}
    if($panel.FindName('Heading').Text -ne 'Próba [2]' -or $menu.FindName('ResetFolder').Visibility -ne 'Visible'){throw 'Custom folder labels'}
    $txt=$state.items | Where-Object Path -eq $textFile
    $pic=$state.items | Where-Object Path -eq $imageFile
    Set-PreviewContent $txt
    if($viewer.FindName('Document').Text -cne 'Zażółć <b>safe</b>'){throw 'Plain text preview'}
    Set-PreviewContent $pic
    if(!$viewer.FindName('Picture').Source -or $viewer.FindName('Document').Text){throw 'Image preview'}
    Clear-Viewer
    $state.testMoves=@()
    $state.testAllow=$false
    function Confirm-Recycle($batch){$state.testAsked=$batch.Count;return $state.testAllow}
    function Move-FileToBin($path){$state.testMoves+=$path}
    Select-VisibleFiles
    Click-Control ($panel.FindName('Trash'))
    if($state.testAsked -ne 2 -or $state.testMoves.Count){throw 'Cancellation'}
    $state.testAllow=$true
    Click-Control ($panel.FindName('Trash'))
    if($state.testMoves.Count -ne 2 -or $imageFile -notin $state.testMoves -or $textFile -notin $state.testMoves){throw 'Confirmed selection'}
    Set-WatchedPath $fixture
    Assert-Picks 0
    if((Get-WatchedPath) -ne $fixture -or [File]::Exists($configFile) -or $state.items.Count -ne 5){throw 'Folder reset'}
    'PASS - folder selection and reset, text and image previews, mock recycle confirmation and cancellation'
    $sortFolder=Join-Path $fixture 'sorting'
    [void][Directory]::CreateDirectory($sortFolder)
    $sortNames=@('L.txt','B.zip','C.log','A.xml','E.log','J.zip','I.csv','F.txt','D.zip','K.xml','G.csv','H.xml')
    try{
        for($i=0;$i -lt $sortNames.Count;$i++){
            $path=Join-Path $sortFolder $sortNames[$i]
            [File]::WriteAllText($path,('x'*(($i*5)%12+1)))
            [File]::SetLastWriteTimeUtc($path,[datetime]::UtcNow.AddMinutes(1+$i))
        }
        [File]::WriteAllText((Join-Path $sortFolder 'loading.part'),'x')
        [File]::WriteAllText((Join-Path $sortFolder '.ignored'),'x')
        Set-WatchedPath $sortFolder
        $entries=@([DirectoryInfo]::new($sortFolder).GetFiles() | Where-Object Name -in $sortNames)
        $limit=$state.items.Count-1
        if($limit -lt 2 -or $limit -gt 7){throw 'Panel size'}
        $modes=@{Newest='LastWriteTimeUtc';Oldest='LastWriteTimeUtc';Largest='Length';Smallest='Length';NameAsc='Name';NameDesc='Name';TypeAsc='Extension';TypeDesc='Extension'}
        Click-Control ($menu.FindName('SortBy'))
        if($menu.FindName('SortOptions').Visibility -ne 'Visible'){throw 'Sort options hidden'}
        foreach($key in 'Newest','NameAsc','NameDesc','TypeAsc','TypeDesc','Largest','Smallest','Oldest','Newest'){
            Set-SortMode $key
            $desc=$key -in 'Newest','NameDesc','TypeDesc','Largest'
            $expected=@($entries | Sort-Object -Property $modes[$key],Name -Descending:$desc | Select-Object -First $limit -ExpandProperty Name)
            $got=@($state.items | Where-Object {!$_.Active} | ForEach-Object Name)
            if(!$state.items[0].Active -or ($got -join '|') -cne ($expected -join '|')){throw "Sort $key expected $expected got $got"}
            if((Get-SortMode) -ne $key -or $menu.FindName('SortSummary').Text -ne $sortLabels[$key]){throw 'Saved sort preference'}
            $checks=@($menu.FindName('SortChoices').Children | Where-Object {$_.Content.Children[0].Visibility -eq 'Visible'})
            if($checks.Count -ne 1 -or $checks[0].Tag -ne $key){throw 'Sort check mark'}
            if($state.offset -ne 0 -or $scroll.Visibility -ne 'Visible'){throw 'Sort should start at top'}
            Move-FileWindow $scroll.Maximum
            $tail=@($entries | Sort-Object -Property $modes[$key],Name -Descending:$desc | Select-Object -Last $state.limit -ExpandProperty Name)
            if(($state.items.Name -join '|') -cne ($tail -join '|')){throw "Scrolled order $key"}
            Move-FileWindow 0
        }
        Click-Control ($menu.FindName('SortBack'))
        if($menu.FindName('MainOptions').Visibility -ne 'Visible' -or [File]::Exists($sortFile)){throw 'Sort reset'}
        'PASS - eight sort modes, full folder, active download first, persistence and menu'
        $firstFile=$state.items[1]
        Switch-SelectedFile $firstFile $false $false
        $wheel=[System.Windows.Input.MouseWheelEventArgs]::new([System.Windows.Input.Mouse]::PrimaryDevice,1,-120)
        $wheel.RoutedEvent=[UIElement]::PreviewMouseWheelEvent
        $rows.Children[1].Tag.FileBtn.RaiseEvent($wheel)
        if(!$wheel.Handled -or ([SystemParameters]::WheelScrollLines -ne 0 -and !$state.offset)){throw 'Mouse wheel'}
        Move-FileWindow $scroll.Maximum
        $lastFile=$state.items[-1]
        Switch-SelectedFile $lastFile $false $false
        $pair=@($firstFile.Path,$lastFile.Path)
        $transfer=New-FileTransfer $lastFile $false
        if(($transfer.Data.GetFileDropList() -join '|') -cne ($pair -join '|')){throw 'Cross-page drag'}
        Move-FileWindow 0
        if(!$rows.Children[1].Tag.Pick.IsChecked){throw 'Lost check after scrolling'}
        Copy-SelectedFiles
        if(($state.clipboard.GetFileDropList() -join '|') -cne ($pair -join '|')){throw 'Cross-page copy'}
        $state.testMoves=@()
        Invoke-RecycleSelection
        if(($state.testMoves -join '|') -cne ($pair -join '|')){throw 'Cross-page mock recycling'}
        Move-FileWindow $scroll.Maximum
        Switch-SelectedFile $firstFile $true $false
        if($selection.paths.Count -ne $entries.Count){throw 'Cross-page range'}
        Set-WatchedPath $fixture
        if($state.offset -or $selection.paths.Count -or $scroll.Value -or ($state.limit -ge 5 -and $scroll.Visibility -ne 'Collapsed')){throw 'Folder scroll reset'}
        'PASS - scroll, wheel, range, copy, drag, mock recycling and folder reset'
    }finally{
        foreach($name in ($sortNames+@('loading.part','.ignored'))){[File]::Delete((Join-Path $sortFolder $name))}
        [Directory]::Delete($sortFolder)
        [File]::Delete((Join-Path $fixture '.sort-test'))
    }
} finally {
    if($photoTimer){$photoTimer.Stop()}
    if($photos.worker){$photos.worker.Dispose()}
    if($photos.runspace){$photos.runspace.Dispose()}
    foreach($name in 'test.txt','test.png'){[File]::Delete((Join-Path $alternate $name))}
    [Directory]::Delete($alternate)
    [File]::Delete((Join-Path $fixture '.folder-test'))
    [File]::Delete((Join-Path $fixture '.progress-test'))
    [File]::Delete((Join-Path $fixture '.test-profiles\Vivaldi\User Data\Profile 1\shared_proto_db\000003.log'))
    foreach($sub in '.test-profiles\Vivaldi\User Data\Profile 1\shared_proto_db','.test-profiles\Vivaldi\User Data\Profile 1','.test-profiles\Vivaldi\User Data','.test-profiles\Vivaldi','.test-profiles'){
        $testDir=Join-Path $fixture $sub
        if([Directory]::Exists($testDir)){[Directory]::Delete($testDir)}
    }
    if($tray){$tray.Dispose()}
    if($signal){$signal.Dispose()}
    if($stopSignal){$stopSignal.Dispose()}
    foreach($ico in $icons){$ico.Dispose()}
    foreach($name in $names){[File]::Delete((Join-Path $fixture $name))}
    [Directory]::Delete($fixture)
}
