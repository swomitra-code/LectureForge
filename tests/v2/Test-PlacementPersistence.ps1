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
 Part $zip 'ppt/presentation.xml' '<p:presentation xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><p:sldIdLst><p:sldId id="256" r:id="rId1"/><p:sldId id="257" r:id="rId2"/><p:sldId id="258" r:id="rId3"/><p:sldId id="259" r:id="rId4"/></p:sldIdLst><p:sldSz cx="12192000" cy="6858000"/></p:presentation>'
 Part $zip 'ppt/_rels/presentation.xml.rels' '<Relationships><Relationship Id="rId1" Target="slides/slide1.xml"/><Relationship Id="rId2" Target="slides/slide2.xml"/><Relationship Id="rId3" Target="slides/slide3.xml"/><Relationship Id="rId4" Target="slides/slide4.xml"/></Relationships>'
 foreach($i in 1..4){Part $zip "ppt/slides/slide$i.xml" "<slide><t>Fixture $i</t></slide>"}
}finally{$zip.Dispose()}
$p=New-LFProject $root 'Placement Fixture' 'source.pptx' ([IO.File]::ReadAllBytes($source))
$id=$p.id;$dir=Get-LFProjectPath $root $id
$p.slides[3].enabled=$false;Write-LFJson (Join-Path $dir 'project.json') $p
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
Set-LFAssemblyPlacement $root $id 4 (Box .2 .2 .1) $s.version
$s=Read-LFPlacement $dir;$previous=$s.version
$batch=Set-LFAssemblyPlacementAll $root $id 1 (Box .5 .5 .12) $s.version
$s=Read-LFPlacement $dir
Check 'Batch updates two eligible slides and preserves custom slide 2' ($batch.applied -eq 2 -and $batch.preserved -eq 1 -and $s.version -eq ($previous+1) -and ($s.overrides|Where-Object slide -eq 2).placement.left -eq .4)
Check 'Excluded slide 4 remains byte-equivalent and untouched' (($s.overrides|Where-Object slide -eq 4).placement.left -eq .2)
Reject 'Stale batch version rejects all writes' {Set-LFAssemblyPlacementAll $root $id 1 (Box .4 .4 .12) $previous}
Reject 'Invalid batch geometry rejects all writes' {Set-LFAssemblyPlacementAll $root $id 1 (Box .95 .8 .12) $s.version}
Reject 'Excluded source slide cannot be used for batch' {Set-LFAssemblyPlacementAll $root $id 4 (Box .4 .4 .12) $s.version}
Check 'Failed batch operations leave version unchanged' ((Read-LFPlacement $dir).version -eq $s.version)
$batch=Set-LFAssemblyPlacementAll $root $id 1 (Box .55 .5 .12) $s.version $false
$s=Read-LFPlacement $dir
Check 'Explicit replace changes all three included slides only' ($batch.applied -eq 3 -and $batch.preserved -eq 0 -and @($s.overrides|Where-Object {$_.slide -le 3 -and $_.placement.left -eq .55}).Count -eq 3 -and ($s.overrides|Where-Object slide -eq 4).placement.left -eq .2)
$unchanged=$true;foreach($path in $hashes.Keys){if(!(Test-Path $path) -or (Get-FileHash $path).Hash -ne $hashes[$path]){$unchanged=$false}}
Check 'Original project files and synthetic media byte-identical' $unchanged
# Pressure-test the actual HTTP route on a dedicated offline fixture server.
Write-LFJson (Join-Path $root 'offline-qa.json') @{offline=$true}
Write-LFJson (Join-Path $root 'avatar-policy.json') @{provider_calls_enabled=$false}
$probe=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0);$probe.Start();$port=$probe.LocalEndpoint.Port;$probe.Stop()
$server=Start-Process (Join-Path $PSHOME 'powershell.exe') -WindowStyle Hidden -PassThru -RedirectStandardOutput "$root/server.log" -RedirectStandardError "$root/server.err" -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "'+$repo+'/studio/Server.ps1" -RuntimeRoot "'+$root+'" -Port '+$port+' -Instance placement-http -WorkerPid '+$PID)
[Net.WebRequest]::DefaultWebProxy=$null;$url="http://127.0.0.1:$port/";$headers=@{}
function Post($Route,$Value){Invoke-RestMethod -Method Post ($url+$Route) -Headers $headers -ContentType application/json -Body (ConvertTo-Json -InputObject $Value -Depth 20) -TimeoutSec 10}
try{
 $boot=$null;for($n=0;$n -lt 40;$n++){try{$boot=Invoke-RestMethod ($url+'api/bootstrap') -TimeoutSec 1;break}catch{Start-Sleep -Milliseconds 250}}
 Check 'Dedicated server reports offline QA and modified date for lecture list' ($boot.offline_qa -and $boot.projects[0].modified_utc);$headers=@{'X-LF-Token'=$boot.token}
 $before=Read-LFPlacement $dir
 $result=Post "api/assembly-placement?id=$id" @{slide=1;placement=(Box .6 .5 .12);version=$before.version;apply_all=$true}
 $after=Read-LFPlacement $dir
 Check 'HTTP batch defaults to preserving other overrides' ($result.applied -eq 1 -and $result.preserved -eq 2 -and $after.version -eq ($before.version+1) -and ($after.overrides|Where-Object slide -eq 2).placement.left -eq .55)
 Reject 'Actual HTTP route rejects stale versions' {Post "api/assembly-placement?id=$id" @{slide=1;placement=(Box .5 .5 .12);version=$before.version;apply_all=$true}}
 Check 'Rejected HTTP operation leaves placement unchanged' ((Read-LFPlacement $dir).version -eq $after.version)
 $result=Post "api/assembly-placement?id=$id" @{slide=1;placement=(Box .6 .5 .12);version=$after.version;apply_all=$true;preserve_custom=$false}
 $after=Read-LFPlacement $dir
 Check 'HTTP explicit replace applies to enabled slides and leaves excluded override intact' ($result.applied -eq 3 -and @($after.overrides|Where-Object {$_.slide -le 3 -and $_.placement.left -eq .6}).Count -eq 3 -and ($after.overrides|Where-Object slide -eq 4).placement.left -eq .2)
 Reject 'Offline QA refuses a paid generation submission' {Post "api/narration-generate?id=$id" @{confirm=$true}}
 $unchanged=$true;foreach($file in $hashes.Keys){if(!(Test-Path $file) -or (Get-FileHash $file).Hash -ne $hashes[$file]){$unchanged=$false}}
 Check 'HTTP placement leaves all original project and media files byte-identical' $unchanged
}finally{
 if($headers.Count){try{$null=Post 'api/stop' @{}}catch{}}
 if(-not $server.WaitForExit(5000)){Stop-Process -Id $server.Id}
}
"PASS: isolated placement backend and HTTP fixture at $root; zero provider calls"
