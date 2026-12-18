param([Parameter(Mandatory=$true)][string]$Install,[Parameter(Mandatory=$true)][string]$FixtureProject,[Parameter(Mandatory=$true)][string]$Evidence,[switch]$Warm)
$ErrorActionPreference='Stop'
if(Get-Process POWERPNT -ErrorAction SilentlyContinue){throw 'Please close open PowerPoint documents before this disposable native test. No user documents will be closed.'}
$studio=Join-Path $Install 'studio'
Import-Module (Join-Path $studio 'Assembly.psm1') -Force
Import-Module (Join-Path $studio 'Recording.psm1') -Force
$root=Join-Path 'C:\' ('LF-PPT-Test-'+[guid]::NewGuid().ToString('N').Substring(0,8))
[void][IO.Directory]::CreateDirectory($root);[void][IO.Directory]::CreateDirectory($Evidence)
Write-LFJson (Join-Path $root 'offline-qa.json') @{offline=$true};Write-LFJson (Join-Path $root 'avatar-policy.json') @{provider_calls_enabled=$false}
$id=Split-Path $FixtureProject -Leaf
$dir=Get-LFProjectPath $root $id;[void][IO.Directory]::CreateDirectory((Split-Path $dir));Copy-Item -LiteralPath $FixtureProject -Destination $dir -Recurse
$source=Join-Path $FixtureProject 'source.pptx';$orig=(Get-FileHash $source).Hash
$script:checks=0
function Check($ok,$label){if(!$ok){throw "FAIL: $label"};$script:checks++;Write-Host "PASS: $label"}
$app=$null;$otherDeck=$null;$owner=$null;$pids=@()
try{
 if($Warm){
  # The only open document is a new disposable presentation. Intentionally make
  # an unsaved edit, so an accidental save, close or quit is observable.
  $app=New-Object -ComObject PowerPoint.Application
  $otherDeck=$app.Presentations.Add(-1);$slide=$otherDeck.Slides.Add(1,1)
  $slide.Shapes.Title.TextFrame.TextRange.Text='Disposable faculty test'
  $otherPath=Join-Path $root 'unrelated-qa.pptx';$otherDeck.SaveAs($otherPath,24)
  $otherHash=(Get-FileHash $otherPath).Hash
  $slide.Shapes.Title.TextFrame.TextRange.Text='Unsaved disposable QA edit'
  $pids=@(Get-Process POWERPNT|Select-Object -ExpandProperty Id)
  # Office registers its active object after leaving the foreground.
  Add-Type -AssemblyName System.Windows.Forms;Add-Type -AssemblyName System.Drawing
  $owner=[Windows.Forms.Form]::new();$owner.Text='LectureForge disposable assembly QA';$owner.Size=[Drawing.Size]::new(320,80);$owner.TopMost=$true;$owner.Show();$owner.Activate();[Windows.Forms.Application]::DoEvents();Start-Sleep -Seconds 2
 }
 $ready=Get-LFAssemblyReadiness $root $id
 Check ($ready.ready -and $ready.snapshot.slides.Count -eq 1) 'one real slide with approved existing media ready'
 $media=@($ready.snapshot.slides|ForEach-Object {@{path=$_.path;sha=$_.sha256}})
 $null=Request-LFAssembly $root $id $ready.binding (Join-Path $root 'Output')
 $task=Start-LFAssemblyTask $root
 & powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File (Join-Path $studio 'Invoke-Assembly.ps1') -RuntimeRoot $root -Id $id -Attempt $task.attempt
 $exit=$LASTEXITCODE
 $as=Read-LFAssembly $dir
 $v=Read-LFSharedJson (Join-Path $dir ("r/"+$task.attempt+"/v/validation.json"))
 if($Warm -and $as.current.stage -eq 'Exception'){
  Check ($as.current.error -match 'save.*close.*PowerPoint|PowerPoint.*already open|slide show' -and !$as.current.output) 'unavailable open PowerPoint stops safely with recovery instruction'
  Check ($otherDeck.Slides.Item(1).Shapes.Title.TextFrame.TextRange.Text -eq 'Unsaved disposable QA edit' -and $otherDeck.Saved -eq 0 -and (Get-FileHash $otherPath).Hash -eq $otherHash -and @((Get-Process POWERPNT).Id|Where-Object {$_ -notin $pids}).Count -eq 0) 'unrelated open presentation and unsaved edit preserved'
  throw 'Native warm connection unavailable in this environment; fallback verified; cold assembly must still pass.'
 }
 if($exit -or $as.current.stage -ne 'Complete'){throw "Native assembly failed: $($as.current.error)"}
 Check ($v.passed -and $v.reopened -and $v.avatar_count -eq 1 -and $v.save_calls -eq 1) 'native PowerPoint saves and reopens one embedded avatar'
 Check ($v.slides.Count -eq $v.slide_count -and @($v.slides|Where-Object {-not $_.native_preserved}).Count -eq 0) 'native slide structure and all unrelated slides preserved'
 $row=@($v.slides|Where-Object produced)[0]
 Check ($row.package.embedded_full_decode_ok -and $row.autoplay -and $row.package.embedded_video_sha256 -eq $media[0].sha) 'embedded exact video decodes and autoplays'
 Check ((Get-FileHash $source).Hash -eq $orig -and $v.source_sha256_before -eq $v.source_sha256_after -and @($media|Where-Object {(Get-FileHash $_.path).Hash -ne $_.sha}).Count -eq 0 -and $v.provider_calls -eq 0) 'original source and approved media unchanged; zero provider calls'
 if($Warm){
  Check ($v.powerpoint_connection.mode -eq 'attached' -and !$v.powerpoint_connection.owned) 'worker attaches to existing PowerPoint without claiming ownership'
  Check ($otherDeck.Slides.Item(1).Shapes.Title.TextFrame.TextRange.Text -eq 'Unsaved disposable QA edit' -and $otherDeck.Saved -eq 0 -and (Get-FileHash $otherPath).Hash -eq $otherHash -and $app.Presentations.Count -eq 1 -and @((Get-Process POWERPNT).Id|Where-Object {$_ -notin $pids}).Count -eq 0) 'existing presentation, unsaved edit, file hash and process preserved; only derivative closed'
 }else{Check ($v.powerpoint_connection.mode -eq 'started' -and $v.powerpoint_connection.owned) 'worker starts fresh PowerPoint under own connection'}
 $v|ConvertTo-Json -Depth 35|Set-Content (Join-Path $Evidence 'validation.json') -Encoding UTF8
 @{passed=$script:checks;failed=0;mode=$v.powerpoint_connection.mode;output=$as.current.output;root=$root;provider_calls=0}|ConvertTo-Json|Set-Content (Join-Path $Evidence 'summary.json') -Encoding UTF8
 Write-Host "NATIVE ASSEMBLY PASS: $script:checks assertions ($($v.powerpoint_connection.mode))"
}finally{
 if($owner){$owner.Dispose()}
 # Close only the fresh disposable document created by this QA test. Never
 # terminate PowerPoint and never quit if another presentation is open.
 if($otherDeck){try{$otherDeck.Saved=-1;$otherDeck.Close()}catch{};[void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($otherDeck)}
 if($app){try{if($app.Presentations.Count -eq 0){$app.Quit()}}catch{};[void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($app)}
 [GC]::Collect();[GC]::WaitForPendingFinalizers()
}
