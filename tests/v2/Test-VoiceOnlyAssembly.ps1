param([string]$RuntimeRoot='C:\LF-Voice-Tests',[switch]$Desktop)
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
Import-Module (Join-Path $repo 'studio/Assembly.psm1') -Force
Import-Module (Join-Path $repo 'studio/Recording.psm1') -Force
Add-Type -AssemblyName System.IO.Compression.FileSystem
$root=Join-Path $RuntimeRoot ([guid]::NewGuid().ToString('N').Substring(0,8))
[void][IO.Directory]::CreateDirectory($root)
function Check($Name,$OK){if(-not $OK){throw "FAIL: $Name"};"PASS: $Name"}
function Reject($Name,[scriptblock]$Action){$bad=$false;try{& $Action}catch{$bad=$true};Check $Name $bad}
function Part($Zip,$Name,$Text){$w=[IO.StreamWriter]::new($Zip.CreateEntry($Name).Open());try{$w.Write($Text)}finally{$w.Dispose()}}
$source=Join-Path $root 'source.pptx'
if($Desktop){
 if(Get-Process POWERPNT -ErrorAction SilentlyContinue){throw 'Desktop fixture requires PowerPoint closed; no user-owned deck will be touched.'}
 $app=New-Object -ComObject PowerPoint.Application;$deck=$null
 try{
  $deck=$app.Presentations.Add(0)
  for($i=1;$i -le 3;$i++){$s=$deck.Slides.Add($i,1);$s.Shapes.Title.TextFrame.TextRange.Text="Fixture slide $i";$s.Shapes.Item(2).TextFrame.TextRange.Text="Editable slide text $i"}
  $deck.SaveAs($source,24);$deck.Close();$deck=$null
 }finally{if($deck){$deck.Saved=-1;$deck.Close()};if($app.Presentations.Count -eq 0){$app.Quit()}}
}else{
 $zip=[IO.Compression.ZipFile]::Open($source,'Create')
 try{
  Part $zip 'ppt/presentation.xml' '<p:presentation xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><p:sldIdLst><p:sldId id="256" r:id="rId1"/><p:sldId id="257" r:id="rId2"/><p:sldId id="258" r:id="rId3"/></p:sldIdLst><p:sldSz cx="12192000" cy="6858000"/></p:presentation>'
  Part $zip 'ppt/_rels/presentation.xml.rels' '<Relationships><Relationship Id="rId1" Target="slides/slide1.xml"/><Relationship Id="rId2" Target="slides/slide2.xml"/><Relationship Id="rId3" Target="slides/slide3.xml"/></Relationships>'
  foreach($i in 1..3){Part $zip "ppt/slides/slide$i.xml" "<slide><t>Fixture $i</t></slide>"}
 }finally{$zip.Dispose()}
}
$p=New-LFProject $root 'Voice Fixture' 'source.pptx' ([IO.File]::ReadAllBytes($source))
$id=$p.id;$dir=Get-LFProjectPath $root $id
foreach($s in $p.slides){$s.script="Fixture narration $($s.number).";$s.enabled=$s.number -ne 3}
$p.slides[1].post_speech_silence_seconds=1
$p=Update-LFProject $root $id ([pscustomobject]@{version=$p.version;slides=$p.slides})
Check 'No selection blocks voice assembly' (-not (Get-LFAssemblyReadiness $root $id voice).ready)
Add-LFNarrationBatch $root $id $p.version
$state=Read-LFNarrationFile $dir
foreach($r in $state.revisions){
 foreach($t in $r.takes){
  $attempt=$t.attempts[-1];$raw=Resolve-LFNarrationAsset $dir $attempt.raw_path
  [void][IO.Directory]::CreateDirectory((Split-Path $raw))
  $freq=300+100*$r.slide_number+20*$t.number
  & ffmpeg -v error -f lavfi -i "sine=frequency=$($freq):duration=$(if($Desktop){4}else{0.25})" -c:a libmp3lame $raw
  if($LASTEXITCODE){throw 'Fixture generation failed.'}
  $t.asset=Complete-LFNarrationAudio $dir $r $attempt;$t.state='ready';$attempt.state='complete'
 }
}
Write-LFJson (Join-Path $dir 'narration.json') $state
foreach($r in $state.revisions){Set-LFNarrationSelection $root $id $r.slide_number $r.id 2}
$ready=Get-LFAssemblyReadiness $root $id voice
Check 'Selected takes make voice-only ready without avatar authorizations' ($ready.ready -and $ready.snapshot.mode -eq 'voice' -and $ready.snapshot.slides.Count -eq 2 -and -not (Test-Path (Join-Path $dir 'avatars.json')))
Check 'Default avatar mode still requires provider artifacts' (-not (Get-LFAssemblyReadiness $root $id).ready)
Check 'Disabled slide excluded; MP3 and prepared WAV bound to exact approved hashes' ($ready.snapshot.slides[0].slide -eq 1 -and $ready.snapshot.slides[1].slide -eq 2 -and $ready.snapshot.slides[0].path -like '*.mp3' -and $ready.snapshot.slides[1].path -like '*.wav' -and $ready.snapshot.slides[1].preparation.pause_samples -eq 44100)
$old=$ready.binding;$r=$state.revisions[0]
Set-LFNarrationSelection $root $id 1 $r.id 3
$changed=Get-LFAssemblyReadiness $root $id voice
Check 'Changing take changes immutable binding' ($changed.ready -and $changed.binding -ne $old)
Reject 'Old binding cannot queue voice assembly' {Request-LFAssembly $root $id $old (Join-Path $root 'out') voice}
Set-LFNarrationSelection $root $id 1 $r.id 2
$ready=Get-LFAssemblyReadiness $root $id voice
$asset=$ready.snapshot.slides[0];$saved=[IO.File]::ReadAllBytes($asset.path)
[IO.File]::WriteAllBytes($asset.path,[byte[]]@(1,2,3))
Check 'Corrupt selected audio blocks readiness' (-not (Get-LFAssemblyReadiness $root $id voice).ready)
[IO.File]::WriteAllBytes($asset.path,$saved)
$ready=Get-LFAssemblyReadiness $root $id voice
Reject 'Unknown output type rejected' {Get-LFAssemblyReadiness $root $id other}
Reject 'Voice binding cannot queue avatar assembly' {Request-LFAssembly $root $id $ready.binding (Join-Path $root 'out') avatar}
$queued=Request-LFAssembly $root $id $ready.binding (Join-Path $root 'out') voice
Check 'Queued assembly records explicit mode and separate filename' ($queued.current.mode -eq 'voice' -and $queued.current.filename -like '*_VOICE_ONLY.pptx')
$manifest=Read-LFSharedJson (Join-Path $dir "r/$($queued.current.id)/input.json")
Check 'Persisted immutable manifest has correct slide and audio mapping' ($manifest.mode -eq 'voice' -and $manifest.slides[1].sha256 -eq $ready.snapshot.slides[1].sha256 -and (Get-LFTextHash (ConvertTo-LFCanonicalJson $manifest)) -eq $ready.binding)
$again=Request-LFAssembly $root $id $ready.binding (Join-Path $root 'out') voice
Check 'Duplicate assembly request reuses same queued attempt' ($queued.current.id -eq $again.current.id)
# Independent package validator exercise using synthetic internal audio relationships.
function Package($Row,$External,$Name){
 $path=Join-Path $root "$Name.pptx";$zip=[IO.Compression.ZipFile]::Open($path,'Create')
 $ext=[IO.Path]::GetExtension($Row.path)
 try{
  Part $zip 'ppt/presentation.xml' '<p:presentation xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><p:sldIdLst><p:sldId id="256" r:id="rId1"/></p:sldIdLst></p:presentation>'
  Part $zip 'ppt/_rels/presentation.xml.rels' '<Relationships><Relationship Id="rId1" Target="slides/slide1.xml"/></Relationships>'
  Part $zip 'ppt/slides/slide1.xml' '<p:sld xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><p:cSld><p:spTree><p:pic><p:nvPicPr><p:cNvPr id="2" name="LectureForge_Narration_Slide01"/><p:nvPr><a:audioFile r:link="rIdAudio"/></p:nvPr></p:nvPicPr></p:pic></p:spTree></p:cSld></p:sld>'
  $rel=if($External){'<Relationship Id="rIdAudio" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/audio" Target="https://example.invalid/audio.mp3" TargetMode="External"/>'}else{"<Relationship Id=""rIdAudio"" Type=""http://schemas.openxmlformats.org/officeDocument/2006/relationships/audio"" Target=""../media/audio$ext""/>"}
  Part $zip 'ppt/slides/_rels/slide1.xml.rels' "<Relationships>$rel</Relationships>"
  $entry=$zip.CreateEntry("ppt/media/audio$ext");$stream=$entry.Open();try{$b=[IO.File]::ReadAllBytes($Row.path);$stream.Write($b,0,$b.Length)}finally{$stream.Dispose()}
 }finally{$zip.Dispose()};$path
}
foreach($row in $ready.snapshot.slides){$pkg=Package $row $false ("package"+$row.slide);$v=Test-V2RecordingPackage $pkg $row.sha256 (Join-Path $root "package-evidence$($row.slide)") 1 -Mode voice;Check "Package validator confirms embedded exact audio bytes and decoding ($($row.slide))" ($v.embedded_audio_sha256 -eq $row.sha256 -and $v.embedded_full_decode_ok)}
$external=Package $asset $true 'external';Reject 'External audio relationship rejected' {Test-V2RecordingPackage $external $asset.sha256 (Join-Path $root 'external-ev') 1 -Mode voice}
Reject 'Wrong approved hash rejected' {Test-V2RecordingPackage (Join-Path $root 'package1.pptx') ('A'*64) (Join-Path $root 'wrong-hash') 1 -Mode voice}
if($Desktop){
 & (Join-Path $repo 'studio/Invoke-Assembly.ps1') -RuntimeRoot $root -Id $id -Attempt $queued.current.id
 if($LASTEXITCODE){throw 'Native voice assembly failed.'}
 $done=Get-LFAssemblyStatus $root $id;$v=Read-LFSharedJson (Join-Path $dir "r/$($queued.current.id)/v/validation.json")
 Check 'Desktop saved and reopened voice-only PPTX with exactly two embedded audio objects' ($done.current.stage -eq 'Complete' -and $v.passed -and $v.reopened -and $v.audio_count -eq 2 -and $v.avatar_count -eq 0 -and $v.slide_count -eq 3)
 Check 'Native shapes retained and narration automatically starts on its own slide' (@($v.slides|Where-Object {-not $_.native_preserved}).Count -eq 0 -and @($v.slides|Where-Object {$_.produced -and -not $_.autoplay}).Count -eq 0)
}
Check 'Source and provider records unchanged; zero paid calls' ((Get-FileHash $source).Hash -eq $p.source.sha256 -and (Get-FileHash (Join-Path $dir 'source.pptx')).Hash -eq $p.source.sha256 -and (Get-LFNarration $root $id).provider_calls -eq 0 -and -not (Test-Path (Join-Path $dir 'avatars.json')))
"RESULT_ROOT=$root"
