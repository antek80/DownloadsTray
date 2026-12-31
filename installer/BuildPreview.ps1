# Windows 11 ships the .NET Framework compiler and Windows Runtime metadata.
$ErrorActionPreference='Stop'
$fx=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
$meta=Join-Path $env:WINDIR 'System32\WinMetadata'
$appPath=Join-Path $PSScriptRoot '..\app'
$refs=foreach($name in 'Windows.Foundation','Windows.Storage','Windows.Data','Windows.Graphics','Windows.UI'){
    "/reference:$meta\$name.winmd"
}
& "$fx\csc.exe" /nologo /target:exe /optimize+ /platform:x64 "/out:$appPath\DocumentPreview.exe" @refs "/reference:$fx\System.Runtime.dll" "/reference:$fx\System.Runtime.WindowsRuntime.dll" /reference:System.IO.Compression.dll /reference:System.IO.Compression.FileSystem.dll /reference:System.Drawing.dll /reference:System.Xml.Linq.dll "$appPath\DocumentPreview.cs"
if($LASTEXITCODE){throw 'Document preview build failed'}
& "$fx\csc.exe" /nologo /target:library /optimize+ /platform:x64 "/out:$appPath\BrowserProgress.dll" "$appPath\BrowserProgress.cs"
if($LASTEXITCODE){throw 'Browser progress build failed'}
