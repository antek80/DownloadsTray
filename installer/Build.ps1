#requires -Version 7.2
param([ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version='1.0.4')
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$compiler=Get-ChildItem -Path (Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe'),(Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe') -ErrorAction SilentlyContinue | Select-Object -First 1
if(!$compiler){$compiler=Get-Item -LiteralPath (Get-Command ISCC.exe -ErrorAction Stop).Source}
& "$PSScriptRoot\Compile.ps1" -Version $Version -Tests
foreach($locale in 'en','pl'){
    & "$root\tests\Smoke.ps1" -Ui $locale
}
& $compiler.FullName /Q "/DAppVersion=$Version" "$PSScriptRoot\DownloadsTray.iss"
if($LASTEXITCODE){throw "Inno Setup compiler failed ($LASTEXITCODE)"}
$file=Get-Item "$root\dist\DownloadsTray-Setup-$Version-x64.exe"
if($file.Length -gt 3MB){throw 'Unexpected setup size'}
Get-FileHash $file.FullName -Algorithm SHA256
