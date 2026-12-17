# Isolated local placement persistence and validation. No provider or PowerPoint process.
param([string]$RuntimeRoot='C:\LF-Placement-Tests')
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
Import-Module (Join-Path $repo 'studio/Assembly.psm1') -Force
Add-Type -AssemblyName System.IO.Compression.FileSystem
$root=Join-Path $RuntimeRoot ([guid]::NewGuid().ToString('N').Substring(0,8))
[void][IO.Directory]::CreateDirectory($root)
function Check($Name,$OK){if(-not $OK){throw "FAIL: $Name"};"PASS: $Name"}
function Reject($Name,[scriptblock]$Action){$bad=$false;try{& $Action}catch{$bad=$true};Check $Name $bad}
function Part($Zip,$Name,$Text){$w=[IO.StreamWriter]::new($Zip.CreateEntry($Name).Open());try{$w.Write($Text)}finally{$w.Dispose()}}
$source=Join-Path $root 'source.pptx'
$zip=[IO.Compression.ZipFile]::Open($source,'Create')
try{
 Part $zip 'ppt/presentation.xml' '<p:presentation xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><p:sldIdLst><p:sldId id="256" r:id="rId1"/><p:sldId id="257" r:id="rId2"/></p:sldIdLst><p:sldSz cx="12192000" cy="6858000"/></p:presentation>'
 Part $zip 'ppt/_rels/presentation.xml.rels' '<Relationships><Relationship Id="rId1" Target="slides/slide1.xml"/><Relationship Id="rId2" Target="slides/slide2.xml"/></Relationships>'
 foreach($i in 1..2){Part $zip "ppt/slides/slide$i.xml" "<slide><t>Fixture $i</t></slide>"}
}finally{$zip.Dispose()}
$p=New-LFProject $root 'Placement Fixture' 'source.pptx' ([IO.File]::ReadAllBytes($source))
$id=$p.id;$dir=Get-LFProjectPath $root $id
# Immutable synthetic markers represent existing media. The placement command must not alter them.
foreach($name in 'sample-audio.mp3','sample-avatar.mp4'){[IO.File]::WriteAllText((Join-Path $dir $name),"Synthetic marker $name")}
$hashes=@{};Get-ChildItem $dir -File -Recurse|ForEach-Object {$hashes[$_.FullName]=(Get-FileHash $_.FullName).Hash}
$f=[double]$p.source.width_emu/[double]$p.source.height_emu*560/640
function Box($Left,$Top,$Width){[pscustomobject]@{left=$Left;top=$Top;width=$Width;height=$Width*$f}}
$start=Read-LFPlacement $dir
Set-LFAssemblyPlacement $root $id 1 (Box .6 .6 .12) $start.version
$s=Read-LFPlacement $dir
Check 'Move creates durable per-slide override' ($s.version -eq ($start.version+1) -and $s.overrides[0].slide -eq 1 -and $s.overrides[0].placement.left -eq .6)
Set-LFAssemblyPlacement $root $id 1 (Box .6 .6 .16) $s.version
$s=Read-LFPlacement $dir
Check 'Resize retains physical aspect ratio' ([math]::Abs($s.overrides[0].placement.height/.16-$f) -lt 1e-8)
Reject 'Stale version cannot overwrite placement' {Set-LFAssemblyPlacement $root $id 1 (Box .4 .4 .12) $start.version}
Reject 'Out-of-slide placement rejected' {Set-LFAssemblyPlacement $root $id 1 (Box .95 .8 .12) $s.version}
Reject 'Oversized placement rejected' {Set-LFAssemblyPlacement $root $id 1 (Box .1 .1 .25) $s.version}
Reject 'Wrong physical aspect rejected' {Set-LFAssemblyPlacement $root $id 1 ([pscustomobject]@{left=.1;top=.1;width=.1;height=.1}) $s.version}
Check 'Rejected changes do not advance version' ((Read-LFPlacement $dir).version -eq $s.version)
Set-LFAssemblyPlacement $root $id 2 (Box .4 .4 .1) $s.version
$s=Read-LFPlacement $dir
Set-LFAssemblyPlacement $root $id 1 $null $s.version
$s=Read-LFPlacement $dir
Check 'Reset affects only the selected slide' ($s.overrides.Count -eq 1 -and $s.overrides[0].slide -eq 2)
$unchanged=$true;foreach($path in $hashes.Keys){if(!(Test-Path $path) -or (Get-FileHash $path).Hash -ne $hashes[$path]){$unchanged=$false}}
Check 'Original project files and synthetic media byte-identical' $unchanged
"PASS: isolated placement backend fixture at $root; zero provider calls"
