#requires -Version 7.2
param([ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version='1.0.1')
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$compiler=Get-ChildItem -Path (Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe'),(Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe') -ErrorAction SilentlyContinue | Select-Object -First 1
if(!$compiler){$compiler=Get-Item -LiteralPath (Get-Command ISCC.exe -ErrorAction Stop).Source}
$build=Join-Path $root 'build'
$runtime=Join-Path $build 'runtime'
if(Test-Path $runtime){throw 'Use a clean checkout without build/runtime.'}
[void](New-Item $build -ItemType Directory -Force)
$zip=Join-Path $build 'PowerShell-7.7.1-win-x64.zip'
$uri='https://github.com/PowerShell/PowerShell/releases/download/v7.7.1/PowerShell-7.7.1-win-x64.zip'
$sha='8f4c3878c8da9a5a599c23294fd585ab3c4269a4ec140cf18b7904cdca132a48'
if(!(Test-Path $zip)){Invoke-WebRequest -Uri $uri -OutFile $zip -MaximumRetryCount 2}
if((Get-FileHash $zip -Algorithm SHA256).Hash -ne $sha){throw 'Unexpected runtime checksum'}
[IO.Compression.ZipFile]::ExtractToDirectory($zip,$runtime)
$pwsh=Join-Path $runtime 'pwsh.exe'
$sig=Get-AuthenticodeSignature $pwsh
if($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notlike 'CN=Microsoft Corporation,*'){throw 'Invalid PowerShell signature'}
& "$PSScriptRoot\BuildPreview.ps1"
foreach($locale in 'en','pl'){
    & $pwsh -NoLogo -NoProfile -STA -File "$root\tests\Smoke.ps1" -Ui $locale
    if($LASTEXITCODE){throw "Tests failed for $locale"}
}
& $compiler.FullName /Qp "/DAppVersion=$Version" "$PSScriptRoot\DownloadsTray.iss"
if($LASTEXITCODE){throw "Inno Setup compiler failed ($LASTEXITCODE)"}
Get-FileHash "$root\dist\*.exe" -Algorithm SHA256
