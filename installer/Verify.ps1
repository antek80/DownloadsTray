#requires -Version 7.2
param([ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version='1.0.4',[switch]$Signed)
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -ne 'true'){throw 'This install/uninstall test requires a disposable GitHub runner.'}
$root=Split-Path -Parent $PSScriptRoot
$source=if($Signed){'signed'}else{'dist'}
$exe=Get-Item "$root\$source\DownloadsTray-Setup-$Version-x64.exe"
if($Signed){& "$PSScriptRoot\Check-SignedSetup.ps1" -Path $exe.FullName -Version $Version}
$dest=Join-Path $env:RUNNER_TEMP 'Downloads Tray Test'
if(Test-Path $dest){throw 'Expected empty test path'}
$log=Join-Path $env:RUNNER_TEMP 'setup.log'
$install=Start-Process $exe.FullName -WindowStyle Hidden -ArgumentList "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /LANG=english /TASKS=startup /DIR=""$dest"" /LOG=""$log""" -PassThru -Wait
if($install.ExitCode){Get-Content $log -Tail 30;throw "Install failed: $($install.ExitCode)"}
$main=Join-Path $dest 'app\DownloadsTray.exe'
$helper=Join-Path $dest 'app\DocumentPreview.exe'
if(Test-Path "$dest\runtime"){throw 'Unexpected bundled runtime'}
$start=Join-Path ([Environment]::GetFolderPath('Programs')) 'Downloads Tray.lnk'
$login=Join-Path ([Environment]::GetFolderPath('Startup')) 'Downloads Tray.lnk'
foreach($file in $main,$helper,$start,$login,"$dest\LICENSE"){
    if(!(Test-Path -LiteralPath $file)){throw "Missing $file"}
}
$shell=New-Object -ComObject WScript.Shell
foreach($file in $start,$login){
    $link=$shell.CreateShortcut($file)
    if($link.TargetPath -ne $main -or ($file -eq $login -and $link.Arguments -ne '-Login')){throw "Incorrect shortcut: $file"}
}
foreach($file in $main,$helper){
    if((Get-FileHash $file).Hash -ne (Get-FileHash "$root\app\$([IO.Path]::GetFileName($file))").Hash){throw 'Installed EXE differs from tested build'}
}
& "$root\tests\Smoke.ps1" -AppPath $main
$process=Start-Process -FilePath $main -ArgumentList '-Login' -WindowStyle Hidden -PassThru
try {
    $ready=$false
    for($i=0;$i -lt 35;$i++){
        Start-Sleep -Seconds 1
        if($process.HasExited){break}
        $evt=$null
        if([Threading.EventWaitHandle]::TryOpenExisting('Local\DownloadsTray.PS.1',[ref]$evt)){
            $evt.Dispose();$ready=$true;break
        }
    }
    if(!$ready){throw 'Application did not start'}
    Start-Sleep -Seconds 2
    $stop=Start-Process $main -ArgumentList '-ExitApp' -WindowStyle Hidden -Wait -PassThru
    if($stop.ExitCode){throw 'Exit request failed'}
    if(!$process.WaitForExit(12000) -or $process.ExitCode){throw 'App did not exit cleanly'}
} finally {
    if(Test-Path "$dest\app\blad.txt"){Get-Content "$dest\app\blad.txt";throw 'Application logged an error'}
}
$uninstall=Start-Process "$dest\unins000.exe" -WindowStyle Hidden -ArgumentList '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' -PassThru -Wait
if($uninstall.ExitCode){throw "Uninstall failed: $($uninstall.ExitCode)"}
foreach($file in $main,$helper,$start,$login){if(Test-Path $file){throw "File left behind: $file"}}
Write-Output 'PASS installer, shortcuts, standalone app, shutdown and uninstall'
