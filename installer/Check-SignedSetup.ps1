#requires -Version 7.2
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Path,
    [Parameter(Mandatory)][ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version
)
$ErrorActionPreference='Stop'
$file=Get-Item -LiteralPath $Path
if($file.Name -cne "DownloadsTray-Setup-$Version-x64.exe"){throw 'Unexpected installer name'}
$signature=Get-AuthenticodeSignature -LiteralPath $file.FullName
if($signature.Status -ne 'Valid' -or $signature.SignatureType -ne 'Authenticode'){
    throw "Windows did not validate the embedded Authenticode signature ($($signature.Status))."
}
if(!$signature.TimeStamperCertificate){throw 'Missing trusted timestamp'}
if($signature.SignerCertificate.GetNameInfo([Security.Cryptography.X509Certificates.X509NameType]::SimpleName,$false) -ne 'SignPath Foundation'){
    throw 'The signer is not SignPath Foundation.'
}
if($file.VersionInfo.ProductName.Trim() -ne 'Downloads Tray' -or $file.VersionInfo.ProductVersion.Trim() -ne $Version){
    throw 'Unexpected installer product or version'
}
$sha=(Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
"$sha  $($file.Name)" | Set-Content -LiteralPath (Join-Path $file.DirectoryName 'SHA256SUMS.txt') -Encoding ascii
Write-Output "Validated $($file.Name) signed by $($signature.SignerCertificate.Subject)"
Write-Output "SHA256 $sha"
