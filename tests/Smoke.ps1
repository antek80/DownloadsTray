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
$names=@('Grafika.png','Plan podróży.pdf','Notatki ze spotkania.txt','Przykład.zip','Załącznik [1].txt','Raport.xlsx.crdownload')
try {
    foreach($name in $names){
        $path=Join-Path $fixture $name
        [File]::WriteAllText($path,'test')
    }
    if(!$AppPath){$AppPath=Join-Path $repository 'app\DownloadsTray.ps1'}
    . $AppPath -TestFolder $fixture -Language $Ui
    if($folder -ne $fixture -or !$test){throw 'Expected isolated test folder'}
    Update-Theme
    Read-Folder $true
    Initialize-Panel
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
    [File]::Delete((Join-Path $fixture 'Przykład.zip'))
    $remaining=$done | Where-Object Name -ne 'Przykład.zip' | Select-Object -First 1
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
    $finished=Join-Path $fixture 'Przykład.zip'
    [File]::Move($partial.Path,$finished)
    [File]::SetLastWriteTimeUtc($finished,[datetime]::UtcNow.AddSeconds(5))
    Read-Folder $true
    Update-List
    if($rows.Children[0] -ne $initialRow -or $state.active){throw 'Unexpected partial row state'}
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
} finally {
    if($tray){$tray.Dispose()}
    if($signal){$signal.Dispose()}
    if($stopSignal){$stopSignal.Dispose()}
    foreach($ico in $icons){$ico.Dispose()}
    foreach($name in $names){[File]::Delete((Join-Path $fixture $name))}
    [Directory]::Delete($fixture)
}
