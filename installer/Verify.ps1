#requires -Version 7.2
param([ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version='1.0.3',[switch]$Signed)
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -ne 'true'){throw 'This install/uninstall test requires a disposable GitHub runner.'}
$root=Split-Path -Parent $PSScriptRoot
$source=if($Signed){'signed'}else{'dist'}
$exe=Get-Item "$root\$source\DownloadsTray-Setup-$Version-x64.exe"
if($Signed){& "$PSScriptRoot\Check-SignedSetup.ps1" -Path $exe.FullName -Version $Version}
$dest=Join-Path $env:RUNNER_TEMP 'Downloads Tray Test'
if(Test-Path $dest){throw 'Expected empty test path'}
$log=Join-Path $env:RUNNER_TEMP 'setup.log'
$install=Start-Process $exe.FullName -ArgumentList "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /LANG=english /TASKS=startup /DIR=""$dest"" /LOG=""$log""" -PassThru -Wait
if($install.ExitCode){Get-Content $log -Tail 30;throw "Install failed: $($install.ExitCode)"}
$pwsh=Join-Path $dest 'runtime\pwsh.exe'
$main=Join-Path $dest 'app\DownloadsTray.ps1'
$start=Join-Path ([Environment]::GetFolderPath('Programs')) 'Downloads Tray.lnk'
$login=Join-Path ([Environment]::GetFolderPath('Startup')) 'Downloads Tray.lnk'
foreach($file in $pwsh,$main,$start,$login,"$dest\LICENSE","$dest\runtime\LICENSE.txt","$dest\runtime\ThirdPartyNotices.txt"){
    if(!(Test-Path -LiteralPath $file)){throw "Missing $file"}
}
$shell=New-Object -ComObject WScript.Shell
foreach($file in $start,$login){
    $link=$shell.CreateShortcut($file)
    if($link.TargetPath -ne $pwsh -or !$link.Arguments.Contains($main)){throw "Incorrect shortcut: $file"}
}
& $pwsh -NoLogo -NoProfile -STA -File "$root\tests\Smoke.ps1" -AppPath $main
if($LASTEXITCODE){throw 'Tests failed after install'}
$process=Start-Process -FilePath $pwsh -ArgumentList "-NoProfile -STA -File ""$main"" -Login" -WindowStyle Hidden -PassThru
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
    & $pwsh -NoProfile -STA -File $main -ExitApp
    if(!$process.WaitForExit(12000) -or $process.ExitCode){throw 'App did not exit cleanly'}
} finally {
    if(Test-Path "$dest\app\blad.txt"){Get-Content "$dest\app\blad.txt";throw 'Application logged an error'}
}
$uninstall=Start-Process "$dest\unins000.exe" -ArgumentList '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' -PassThru -Wait
if($uninstall.ExitCode){throw "Uninstall failed: $($uninstall.ExitCode)"}
foreach($file in $pwsh,$main,$start,$login){if(Test-Path $file){throw "File left behind: $file"}}
Write-Output 'PASS: installer, optional startup, Start menu, installed runtime, startup, shutdown and uninstall'
