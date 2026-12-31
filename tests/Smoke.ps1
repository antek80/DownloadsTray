#requires -Version 7.2
param([ValidateSet('pl','en')][string]$Ui='en',[string]$AppPath)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
if(!$AppPath){$AppPath=Join-Path $root 'app\DownloadsTray.exe'}
$helper=Join-Path (Split-Path $AppPath -Parent) 'DocumentPreview.exe'
if(!(Test-Path -LiteralPath $AppPath) -or !(Test-Path -LiteralPath $helper)){throw 'Build first with installer/Compile.ps1 -Tests'}
$runner=Join-Path $root 'build\Tests.exe'
Copy-Item -LiteralPath $helper -Destination "$root\build\DocumentPreview.exe" -Force
$fixture=Join-Path ([IO.Path]::GetTempPath()) ('TrayTests-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($fixture)
try {
    Add-Type -AssemblyName System.Drawing
    $bmp=[Drawing.Bitmap]::new(960,720)
    try{$bmp.Save("$fixture\Grafika.png",[Drawing.Imaging.ImageFormat]::Png)}finally{$bmp.Dispose()}
    & "$PSScriptRoot\DemoFiles.ps1" -Folder $fixture
    [IO.File]::WriteAllText("$fixture\text.txt",('a'*33000))
    [IO.File]::SetLastWriteTimeUtc("$fixture\text.txt",[datetime]::UtcNow.AddDays(-1))
    [IO.File]::SetCreationTimeUtc("$fixture\text.txt",[datetime]::UtcNow.AddDays(-1))
    $partial="$fixture\Report.zip.crdownload"
    [IO.File]::WriteAllText($partial,'123456789')
    $settings=Join-Path $fixture '.settings'
    $other=Join-Path $fixture 'Folder'
    [void][IO.Directory]::CreateDirectory($other)
    foreach($n in 1..30){[IO.File]::WriteAllText("$other\$n.txt",('a'*$n))}
    [IO.File]::WriteAllText("$other\test.part",'1')
    # Synthetic Chromium DownloadDBEntry in a single LevelDB WriteBatch.
    function Pack-Number([long]$n){
        while($n -ge 128){[byte](128 -bor ($n -band 127));$n=$n -shr 7}
        [byte]$n
    }
    function Pack-Bytes([byte[]]$bytes){(Pack-Number $bytes.Length);$bytes}
    function New-TestRecord([string]$path,[int]$status){
        $pickle=[byte[]]::new(4)+[BitConverter]::GetBytes($path.Length)+[Text.Encoding]::Unicode.GetBytes($path)
        $started=[long]([IO.File]::GetCreationTimeUtc($partial).ToFileTimeUtc()/10000)
        $info=@(80,20,106)+(Pack-Bytes $pickle)+@(120,9,128,1)+(Pack-Number $started)+@(168,1,$status)
        $entry=@(10)+(Pack-Bytes (@(34)+(Pack-Bytes $info)))
        $key=[Text.Encoding]::ASCII.GetBytes('21_download,'+[guid]::NewGuid().ToString())
        $batch=[byte[]]::new(8)+[BitConverter]::GetBytes(1)+@(1)+(Pack-Bytes $key)+(Pack-Bytes $entry)
        [byte[]]::new(4)+[BitConverter]::GetBytes([uint16]$batch.Length)+@(1)+$batch
    }
    $profileDir=Join-Path $settings 'Vivaldi\User Data\Profile 1\shared_proto_db'
    [void][IO.Directory]::CreateDirectory($profileDir)
    $dbFile=Join-Path $profileDir '000003.log'
    [IO.File]::WriteAllBytes($dbFile,((New-TestRecord $partial 0)+(New-TestRecord $partial 1)+@(0,0,0,0,250,0,1)))
    & $runner $fixture $Ui
    if($LASTEXITCODE){throw "Tests failed for $Ui"}
}finally{
    $resolved=(Resolve-Path -LiteralPath $fixture).Path
    if([IO.Path]::GetDirectoryName($resolved) -eq [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetTempPath()) -and [IO.Path]::GetFileName($resolved) -match '^TrayTests-[a-f0-9]{32}$'){
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
