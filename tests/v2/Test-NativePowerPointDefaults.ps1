param([Parameter(Mandatory=$true)][string]$Source,[string]$Assembled)
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot '../../studio/NativeSlideValidation.psm1') -Force
Add-Type -AssemblyName System.IO.Compression.FileSystem
Add-Type -AssemblyName System.IO.Compression
$work=Join-Path $PSScriptRoot ('../../work/native-defaults-test-'+[guid]::NewGuid().ToString('N').Substring(0,8));[void][IO.Directory]::CreateDirectory($work)
function Check($name,$ok){if(!$ok){throw "FAIL $name"};"PASS $name"}
function Variant($name,[scriptblock]$edit){
 $p=Join-Path $work ($name+'.pptx');[IO.File]::Copy($Source,$p)
 $z=[IO.Compression.ZipFile]::Open($p,[IO.Compression.ZipArchiveMode]::Update)
 try{$part='ppt/slides/slide1.xml';$entry=$z.GetEntry($part);$r=[IO.StreamReader]::new($entry.Open());try{[xml]$x=$r.ReadToEnd()}finally{$r.Dispose()};& $edit $x;$entry.Delete();$new=$z.CreateEntry($part);$w=[IO.StreamWriter]::new($new.Open(),[Text.UTF8Encoding]::new($true));try{$x.Save($w)}finally{$w.Dispose()}}finally{$z.Dispose()}
 $p
}
function Map($x,$custom){
 $pns='http://schemas.openxmlformats.org/presentationml/2006/main';$ans='http://schemas.openxmlformats.org/drawingml/2006/main'
 $old=$x.DocumentElement.SelectSingleNode("*[local-name()='clrMapOvr' and namespace-uri()='$pns']");if($old){[void]$x.DocumentElement.RemoveChild($old)}
 $map=$x.CreateElement('p','clrMapOvr',$pns)
 if($custom){$child=$x.CreateElement('a','overrideClrMapping',$ans);foreach($k in @('bg1','tx1','bg2','tx2','accent1','accent2','accent3','accent4','accent5','accent6','hlink','folHlink')){$child.SetAttribute($k,@{bg1='dk1';tx1='lt1';bg2='lt2';tx2='dk2'}[$k] -as [string]);if(!$child.GetAttribute($k)){$child.SetAttribute($k,$k)}}}else{$child=$x.CreateElement('a','masterClrMapping',$ans)}
 [void]$map.AppendChild($child);[void]$x.DocumentElement.AppendChild($map)
}
$base=Get-LFNativeSlideSnapshot $Source 1
$default=Variant 'default' {param($x);$ph=$x.SelectSingleNode("//*[local-name()='ph' and @idx='0']");if(!$ph){throw 'Fixture requires explicit placeholder idx=0'};$ph.RemoveAttribute('idx');Map $x $false}
Check 'Explicit default index and inherited master colors normalize' (Compare-LFNativeSlideSnapshot $base (Get-LFNativeSlideSnapshot $default 1)).unchanged
$nondefault=Variant 'nondefault-index' {param($x);$x.SelectSingleNode("//*[local-name()='ph' and @idx='0']").SetAttribute('idx','1')}
Check 'Different placeholder index is blocked' (-not (Compare-LFNativeSlideSnapshot $base (Get-LFNativeSlideSnapshot $nondefault 1)).unchanged)
$custom=Variant 'custom-colors' {param($x);Map $x $true}
Check 'Explicit non-default color override is blocked' (-not (Compare-LFNativeSlideSnapshot $base (Get-LFNativeSlideSnapshot $custom 1)).unchanged)
$text=Variant 'text-change' {param($x);$n=$x.SelectSingleNode("//*[local-name()='t']");if(!$n){throw 'Fixture requires text'};$n.InnerText+=' CHANGED'}
Check 'Text changes remain blocked' (-not (Compare-LFNativeSlideSnapshot $base (Get-LFNativeSlideSnapshot $text 1)).unchanged)
if($Assembled){1..4|ForEach-Object{Check "Actual assembled slide $_ retains native objects" (Compare-LFNativeSlideSnapshot (Get-LFNativeSlideSnapshot $Source $_) (Get-LFNativeSlideSnapshot $Assembled $_)).unchanged}}