param([ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version='1.0.4',[switch]$Tests)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$fx="$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319"
$src=Join-Path $root 'app'
$build=Join-Path $root 'build'
[void][IO.Directory]::CreateDirectory($build)
& "$PSScriptRoot\BuildPreview.ps1"
$versionFile=Join-Path $build 'Version.cs'
@"
using System.Reflection;
[assembly:AssemblyTitle("Downloads Tray")]
[assembly:AssemblyProduct("Downloads Tray")]
[assembly:AssemblyCompany("antek80")]
[assembly:AssemblyVersion("$Version.0")]
[assembly:AssemblyFileVersion("$Version.0")]
"@ | Set-Content -LiteralPath $versionFile -Encoding ASCII
$options=@('/nologo','/optimize+','/platform:x64','/codepage:65001','/reference:System.Drawing.dll','/reference:System.Windows.Forms.dll','/reference:System.Xaml.dll','/reference:Microsoft.CSharp.dll',"/reference:$fx\Microsoft.VisualBasic.dll")
foreach($ref in 'WindowsBase','PresentationCore','PresentationFramework'){$options+="/reference:$fx\WPF\$ref.dll"}
foreach($name in 'Panel','Options','Confirm','Viewer','Preview','File'){$options+="/resource:$src\$name.xaml,$name.xaml"}
$files=@($versionFile)
foreach($name in 'Tray','Files','Actions','Options','Previews','Transfers','BrowserProgress'){$files+="$src\$name.cs"}
& "$fx\csc.exe" @options /target:winexe "/win32icon:$src\DownloadsTray.ico" "/out:$src\DownloadsTray.exe" @files
if($LASTEXITCODE){throw 'Downloads Tray compilation failed'}
if($Tests){
    & "$fx\csc.exe" @options /target:exe /main:DownloadsTray.Smoke "/out:$build\Tests.exe" @files "$root\tests\Smoke.cs"
    if($LASTEXITCODE){throw 'Test compilation failed'}
}
