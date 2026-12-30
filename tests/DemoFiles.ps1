param([string]$Folder)
# Minimal one-page PDF and OOXML parts for the preview reader, not user files.
$ErrorActionPreference='Stop'
$bytes=[Text.Encoding]::ASCII
$content="0.05 0.3 0.7 rg 0 0 320 400 re f 1 1 1 rg BT /F1 28 Tf 40 315 Td (Downloads Tray) Tj ET 38 290 240 3 re f BT /F1 16 Tf 40 245 Td (PDF - strona 1) Tj ET"
$objects=@('<< /Type /Catalog /Pages 2 0 R >>','<< /Type /Pages /Kids [3 0 R] /Count 1 >>','<< /Type /Page /Parent 2 0 R /MediaBox [0 0 320 400] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>','<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',("<< /Length "+$content.Length+" >>"+[char]10+"stream"+[char]10+$content+[char]10+"endstream"))
$lf=[char]10
$doc="%PDF-1.4$lf"
$xref="xref$lf"+"0 6$lf"+"0000000000 65535 f $lf"
$i=1
foreach($obj in $objects){
    $xref+=$doc.Length.ToString('0000000000')+" 00000 n $lf"
    $doc+="$i 0 obj$lf$obj$lf"+"endobj$lf"
    $i++
}
$doc+=$xref+"trailer$lf<< /Size 6 /Root 1 0 R >>"+$lf+"startxref$lf"+$doc.Length+$lf+"%%EOF$lf"
[IO.File]::WriteAllBytes("$Folder\Plan podróży.pdf",$bytes.GetBytes($doc))
function Write-Package([string]$Name,[hashtable]$Parts){
    $file=[IO.File]::Create((Join-Path $Folder $Name))
    try{
        $zip=[IO.Compression.ZipArchive]::new($file,'Create')
        try{
            foreach($key in $Parts.Keys){
                $stream=$zip.CreateEntry($key).Open()
                try{
                    $data=$Parts[$key]
                    if($data -is [string]){$data=[Text.Encoding]::UTF8.GetBytes($data)}
                    $stream.Write($data,0,$data.Length)
                }finally{$stream.Dispose()}
            }
        }finally{$zip.Dispose()}
    }finally{$file.Dispose()}
}
Write-Package 'Prezentacja.pptx' @{
    'ppt/presentation.xml'='<p:presentation xmlns:p="urn:p" xmlns:r="urn:r"><p:sldIdLst><p:sldId id="256" r:id="rId3"/></p:sldIdLst></p:presentation>'
    'ppt/_rels/presentation.xml.rels'='<Relationships><Relationship Id="rId3" Target="slides/slide3.xml"/></Relationships>'
    'ppt/slides/slide3.xml'='<p:sld xmlns:p="urn:p" xmlns:a="urn:a"><a:t>Downloads Tray</a:t><a:t>Plan prezentacji</a:t></p:sld>'
}
Write-Package 'Notatki.docx' @{'word/document.xml'='<w:document xmlns:w="urn:w"><w:t>Notatki ze spotkania</w:t></w:document>'}
Write-Package 'Załącznik [1].pptx' @{'docProps/thumbnail.png'=[IO.File]::ReadAllBytes((Join-Path $Folder 'Grafika.png'))}
