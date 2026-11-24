param([string]$RuntimeRoot=('C:/LectureForge/work/reauth-'+[guid]::NewGuid().ToString('N').Substring(0,8)))
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
Import-Module (Join-Path $repo 'studio/AvatarProduction.psm1') -Force
$root=Get-LFRoot $RuntimeRoot;$id='abcdef123456';$dir=Get-LFProjectPath $root $id
if(Test-Path $dir){throw 'Use a fresh isolated fixture root.'}
[void][IO.Directory]::CreateDirectory($dir)
[IO.File]::WriteAllText((Join-Path $dir 'source.pptx'),'isolated source identity fixture')
$p=@{schema='lectureforge-studio-1';id=$id;name='Authorization fixture';version=1;source=@{sha256=(Get-FileHash (Join-Path $dir 'source.pptx')).Hash;slide_count=5};preset=Get-LFPreset;slides=@(foreach($num in 1..5){@{number=$num;title="Slide $num";script="Narration $num";enabled=($num -gt 1);post_speech_silence_seconds=0;placement_override=$null}})}
Write-LFJson (Join-Path $dir 'project.json') $p;$p=Read-LFProject $root $id
$revisions=@(foreach($slide in $p.slides){
 $rid=[guid]::NewGuid().ToString('N').Substring(0,12)
 $takes=@(foreach($num in 1..3){
  $aid=[guid]::NewGuid().ToString('N').Substring(0,12);$rel="n/$rid/$aid/take.mp3";$path=Join-Path $dir $rel
  [void][IO.Directory]::CreateDirectory((Split-Path $path));[IO.File]::WriteAllText($path,"Fixture narration $($slide.number) take $num")
  @{number=$num;state='ready';attempts=@(@{id=$aid});asset=@{path=$rel;sha256=(Get-FileHash $path).Hash;decode_ok=$true;duration_seconds=2;post_speech_silence_seconds=0;pause_samples=0;pause_sample_rate=44100}}
 })
 @{id=$rid;slide_number=$slide.number;script_sha256=Get-LFTextHash $slide.script;script_revision=1;binding=Get-LFBinding $p $slide;selected_take=2;pause_seconds=0;takes=$takes}
})
Write-LFJson (Join-Path $dir 'narration.json') @{schema='lectureforge-narration-1';intent_revision=0;revisions=$revisions}
Copy-Item -LiteralPath $dir -Destination (Join-Path $root 'guard-template') -Recurse
Write-LFJson (Join-Path $root 'avatar-policy.json') @{provider_calls_enabled=$false}
# No live transport, including reads, is needed for authorization tests.
$global:authorizationTransportAttempts=0
function global:Invoke-RestMethod {$global:authorizationTransportAttempts++;throw 'SAFETY FAILURE: provider transport attempted'}
function global:Invoke-WebRequest {$global:authorizationTransportAttempts++;throw 'SAFETY FAILURE: provider transport attempted'}
$p=Get-Content -Raw (Join-Path $dir 'project.json')|ConvertFrom-Json;$p.id=$id
foreach($s in $p.slides){$s.enabled=$s.number -in 2,3,4};$p.version++;Write-LFJson (Join-Path $dir 'project.json') $p
function Check($Name,[bool]$OK){if(-not $OK){throw "FAIL: $Name"};"PASS: $Name"}
function Reject([scriptblock]$Action){try{& $Action|Out-Null;$false}catch{$true}}
function Review {Get-LFSelectionReview $root $id}
$c=Review;$null=Save-LFSelectionReview $root $id $c.current.binding_sha256 confirmation
$a=Confirm-LFAvatarAuthorization $root $id $c.current.binding_sha256 $c.current.binding_sha256
$same=Confirm-LFAvatarAuthorization $root $id $c.current.binding_sha256 $c.current.binding_sha256
Check 'Valid authorization remains unchanged' ($a.file_sha256 -eq $same.file_sha256)
Start-LFAvatarBatch $root $id;$q=Read-LFAvatarQueue $dir;$original=$q.jobs[0]
$untouched=Get-LFAvatarJobPath $dir $q.jobs[2];$untouchedHash=(Get-FileHash $untouched).Hash
# A changed current placement invalidates authorization without changing selected narration.
$p.version++;$p.slides[1].placement_override=@{left=.7;top=.7;width=.2};Write-LFJson (Join-Path $dir 'project.json') $p
$null=Get-LFAvatarTasks $root 'test'
$j=Read-LFAvatarJob $dir $original
Check 'Stale pre-submission authorization is detected' ($j.exception_kind -eq 'stale authorization' -and -not $j.video_id -and -not $j.submission_intent)
$before=@(Get-ChildItem (Join-Path $dir 'approvals') -Filter '*.authorization.json').Count
$c=Review;$null=Save-LFSelectionReview $root $id $c.current.binding_sha256 review;$null=Review
Check 'Opening and leaving review creates no authorization' (@(Get-ChildItem (Join-Path $dir 'approvals') -Filter '*.authorization.json').Count -eq $before)
$summary=Get-LFAvatarResolutionSummary $root $id $original stale
Check 'Explicit confirmation is required' (Reject {Confirm-LFAvatarResolution $root $id $original $false $summary.selection_binding stale})
$untouchedHash=(Get-FileHash $untouched).Hash
$r=Confirm-LFAvatarResolution $root $id $original $true $summary.selection_binding stale
$fresh=Read-LFAvatarJob $dir $r.job;$auth=Assert-LFAvatarInputs $root $id $dir $r.authorization
Check 'Fresh authorization binds full current snapshot and current placement' ($r.authorization -ne $a.record.id -and $auth.snapshot.current_selection.source_sha256 -eq $p.source.sha256 -and $fresh.placement.left -eq .7)
Check 'Authorization alone is held without scheduling or provider transport' ($fresh.stage -eq 'Authorized' -and @(Get-LFAvatarTasks $root test).Count -eq 0 -and $global:authorizationTransportAttempts -eq 0)
$again=Confirm-LFAvatarResolution $root $id $original $true $summary.selection_binding stale
Check 'Duplicate confirmation returns the same job' ($again.job -eq $r.job -and (Read-LFAvatarQueue $dir).jobs.Count -eq $q.jobs.Count+1)
Repair-LFAvatarJob $root $id $r.job generate;Repair-LFAvatarJob $root $id $r.job generate
$tasks=@(Get-LFAvatarTasks $root test)
Check 'Explicit generation queues once and scheduler accepts resolution binding' ($tasks.Count -eq 1 -and $tasks[0].job -eq $r.job -and @(Get-LFAvatarTasks $root test).Count -eq 0)
$fresh=Read-LFAvatarJob $dir $r.job;$fresh.lease=$null;Save-LFAvatarJob $dir $fresh
$n=Get-LFNarration $root $id;$take=$n.slides[1].selected_take;$other=if($take -eq 1){2}else{1}
Set-LFNarrationSelection $root $id 2 $n.slides[1].revision $other
Check 'Changed narration cannot use old authorization or retry' ((Reject {Assert-LFAvatarInputs $root $id $dir $r.authorization}) -and (Reject {Repair-LFAvatarJob $root $id $r.job generate}))
$null=Get-LFAvatarTasks $root test
Check 'Scheduler marks changed narration stale before submission' ((Read-LFAvatarJob $dir $r.job).exception_kind -eq 'stale authorization')
# Submitted terminal failure has a separate explicit replacement flow.
$failed=Read-LFAvatarJob $dir $q.jobs[1];$failed.stage='Exception';$failed.submission_intent=$true;$failed.video_id='fixture-failed';$failed.provider_status='failed';$failed.provider_terminal=$true;Save-LFAvatarJob $dir $failed
Check 'Failed provider job cannot use stale pre-submission flow' (Reject {Get-LFAvatarResolutionSummary $root $id $failed.id stale})
$summary=Get-LFAvatarReplacementSummary $root $id $failed.id
Check 'Replacement blocked without new explicit authorization' (Reject {Confirm-LFAvatarReplacement $root $id $failed.id $false $summary.selection_binding})
$replacement=Confirm-LFAvatarReplacement $root $id $failed.id $true $summary.selection_binding
Check 'Replacement authorization alone does not schedule' ($replacement.stage -eq 'Authorized' -and @(Get-LFAvatarTasks $root test).Count -eq 0)
$repeat=Confirm-LFAvatarReplacement $root $id $failed.id $true $summary.selection_binding
Check 'Replacement confirmation is idempotent' ($repeat.job -eq $replacement.job)
Repair-LFAvatarJob $root $id $replacement.job generate
$tasks=@(Get-LFAvatarTasks $root test)
Check 'Replacement retry is eligible after explicit authorization' ($tasks.Count -eq 1 -and $tasks[0].job -eq $replacement.job)
Check 'Unrelated job and original authorization bytes preserved' ((Get-FileHash $untouched).Hash -eq $untouchedHash -and (Get-FileHash (Get-LFApprovalPath $dir $a.record.id authorization)).Hash -eq $a.file_sha256)
Check 'No provider transport attempted' ($global:authorizationTransportAttempts -eq 0)
# Check a later whole-lecture authorization in a second isolated copy.
$bulk=Join-Path $root 'bulk';$bulkDir=Get-LFProjectPath $bulk $id
[void][IO.Directory]::CreateDirectory((Split-Path $bulkDir));Copy-Item -LiteralPath $dir -Destination $bulkDir -Recurse
$c=Get-LFSelectionReview $bulk $id;$null=Save-LFSelectionReview $bulk $id $c.current.binding_sha256 confirmation
$null=Confirm-LFAvatarAuthorization $bulk $id $c.current.binding_sha256 $c.current.binding_sha256
Start-LFAvatarBatch $bulk $id
$batch=(Read-LFAvatarQueue $bulkDir).batches[-1]
Check 'Whole-lecture confirmation reuses current per-slide job instead of duplicating it' ($replacement.job -in $batch.jobs -and @($batch.jobs|Where-Object {(Read-LFAvatarJob $bulkDir $_).slide -eq 3}).Count -eq 1)
# Leave isolated exceptions for the real-browser/HTTP continuation. No worker runs.
$j=Read-LFAvatarJob $dir $replacement.job;$j.lease=$null;$j.stage='Exception';$j.provider_status='failed';$j.submission_intent=$true;$j.provider_terminal=$true;$j.video_id='fixture-failed-again';Save-LFAvatarJob $dir $j
Write-Output "Fixture: $root"
