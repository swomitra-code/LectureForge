param([string]$RuntimeRoot=('C:/LectureForge/work/concurrency-'+[guid]::NewGuid().ToString('N').Substring(0,8)),[switch]$SandboxFileWrites,[switch]$SchedulerProbe,[string]$ProbeToken='probe')
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot '../../studio/AvatarProduction.psm1') -Force -DisableNameChecking
$global:concurrencyTransportAttempts=0
function global:Invoke-RestMethod {$global:concurrencyTransportAttempts++;throw 'Provider transport forbidden'}
function global:Invoke-WebRequest {$global:concurrencyTransportAttempts++;throw 'Provider transport forbidden'}
# Only this fixture writer differs on restricted runners that deny File.Replace.
if($SandboxFileWrites){
 foreach($module in Get-Module -All|Where-Object {$_.Name -in @('Production','Authorization','AvatarProduction')}){
  & $module {function script:Write-LFJson([string]$Path,$Value){[IO.File]::WriteAllText($Path,(ConvertTo-Json -InputObject $Value -Depth 30),[Text.UTF8Encoding]::new($false))}}
 }
 function Write-LFJson([string]$Path,$Value){[IO.File]::WriteAllText($Path,(ConvertTo-Json -InputObject $Value -Depth 30),[Text.UTF8Encoding]::new($false))}
}
if($SchedulerProbe){
 $deadline=[DateTime]::UtcNow.AddSeconds(30)
 while(-not (Test-Path (Join-Path $RuntimeRoot 'probe.go')) -and [DateTime]::UtcNow -lt $deadline){Start-Sleep -Milliseconds 50}
 $tasks=@();do{$next=@(Get-LFAvatarTasks $RuntimeRoot $ProbeToken 1);$tasks+=$next}while($next.Count)
 [IO.File]::WriteAllText((Join-Path $RuntimeRoot "$ProbeToken.json"),(ConvertTo-Json -InputObject @{tasks=$tasks;transport_attempts=$global:concurrencyTransportAttempts} -Depth 10))
 # Keep reservation PIDs alive while the other process counts and claims slots.
 while(-not (Test-Path (Join-Path $RuntimeRoot 'probe.stop')) -and [DateTime]::UtcNow -lt $deadline){Start-Sleep -Milliseconds 50}
 [IO.File]::WriteAllText((Join-Path $RuntimeRoot "$ProbeToken.finished"),'success')
 exit 0
}
$script:checks=0
function Check($Name,$OK){if(-not $OK){throw "FAIL: $Name"};$script:checks++;Write-Host "PASS: $Name"}
function Reject([scriptblock]$Action){try{& $Action|Out-Null;$false}catch{$true}}
function Policy($t,$Value){Write-LFJson (Join-Path $t.root 'avatar-policy.json') @{provider_calls_enabled=$false;max_concurrent_videos=$Value}}
function NewCase($Name,[int]$Count=14,[int]$ReuseSlide=0,[string]$ProjectId='abcdef123456'){
 $root=Join-Path $RuntimeRoot $Name;$id=$ProjectId;$dir=Get-LFProjectPath $root $id
 [void][IO.Directory]::CreateDirectory($dir)
 [IO.File]::WriteAllText((Join-Path $dir 'source.pptx'),'Concurrency source identity fixture')
 $p=@{schema='lectureforge-studio-1';id=$id;name='Concurrency fixture';version=1;source=@{sha256=(Get-FileHash (Join-Path $dir 'source.pptx')).Hash;slide_count=$Count};preset=Get-LFPreset;slides=@(foreach($num in 1..$Count){@{number=$num;title="Slide $num";script="Narration $num";enabled=$true;post_speech_silence_seconds=0;placement_override=$null}})}
 Write-LFJson (Join-Path $dir 'project.json') $p;$p=Read-LFProject $root $id
 $revisions=@(foreach($slide in $p.slides){
  $rid=(Get-LFTextHash "revision-$($slide.number)").Substring(0,12).ToLowerInvariant();$aid='123456789abc';$rel="n/$rid/$aid/take.mp3";$path=Join-Path $dir $rel
  [void][IO.Directory]::CreateDirectory((Split-Path $path));[IO.File]::WriteAllText($path,"Fixture narration $($slide.number)")
  @{id=$rid;slide_number=$slide.number;script_sha256=Get-LFTextHash $slide.script;script_revision=1;binding=Get-LFBinding $p $slide;selected_take=1;pause_seconds=0;takes=@(@{number=1;state='ready';attempts=@(@{id=$aid});asset=@{path=$rel;sha256=(Get-FileHash $path).Hash;decode_ok=$true;duration_seconds=2;post_speech_silence_seconds=0;pause_samples=0;pause_sample_rate=44100}})}
 })
 Write-LFJson (Join-Path $dir 'narration.json') @{schema='lectureforge-narration-1';intent_revision=0;revisions=$revisions}
 Write-LFJson (Join-Path $root 'avatar-policy.json') @{provider_calls_enabled=$false}
 if($ReuseSlide){
  $c=Get-LFSelectionInputs $root $id $dir;$row=$c.snapshot.slides[$ReuseSlide-1]
  [void][IO.Directory]::CreateDirectory((Join-Path $dir 'avatars'));$file=Join-Path $dir 'avatars/reuse.mp4';[IO.File]::WriteAllText($file,'fixture approved media identity')
  Write-LFJson (Join-Path $dir 'avatars.json') @{assets=@(@{id='approved';slide_number=$ReuseSlide;engine=$row.engine;status='approved';narration_sha256=$row.narration.sha256;preset_sha256=$c.snapshot.avatar_preset_sha256;path='avatars/reuse.mp4';sha256=(Get-FileHash $file).Hash;validation=@{passed=$true;authoritative_audio_verified=$true}})}
 }
 $c=Get-LFSelectionReview $root $id;$null=Save-LFSelectionReview $root $id $c.current.binding_sha256 confirmation
 $a=Confirm-LFAvatarAuthorization $root $id $c.current.binding_sha256 $c.current.binding_sha256
 Start-LFAvatarBatch $root $id;$q=Read-LFAvatarQueue $dir
 @{root=$root;id=$id;dir=$dir;jobs=$q.jobs;authorization=$a.record.id}
}
function LiveLease { @{owner='fixture';pid=$PID;started=(Get-Process -Id $PID).StartTime.ToUniversalTime().Ticks.ToString()} }
function Processing($t,[int]$Index){
 $j=Read-LFAvatarJob $t.dir $t.jobs[$Index];$j.submission_intent=$true;$j.video_id="fixture-$Index";$j.stage='HeyGen Processing';$j.provider_status='processing';$j.provider_terminal=$false;$j.next_poll_utc='2099-01-01T00:00:00Z';$j.lease=$null;Save-LFAvatarJob $t.dir $j
}
$global:concurrencyStarts=[Collections.Generic.List[object]]::new()
$fakeStart={param($next) $global:concurrencyStarts.Add($next);[pscustomobject]@{Id=$PID;StartTime=(Get-Process -Id $PID).StartTime;HasExited=$false;job=$next.job}}

$t=NewCase 'default'
Check 'Default is ten with an existing provider-disabled policy' ((Get-LFAvatarConcurrency $t.root) -eq 10)
Check 'No policy file also defaults to ten' ((Get-LFAvatarConcurrency (Join-Path $RuntimeRoot 'absent')) -eq 10)
$authHash=(Get-FileHash (Get-LFApprovalPath $t.dir $t.authorization authorization)).Hash
$receiptHash=(Get-FileHash (Get-LFApprovalPath $t.dir $t.authorization consumed)).Hash
$children=@(Invoke-LFAvatarWorkerFill $t.root worker @() $fakeStart)
Check 'Worker fills ten slots from a single project in one pass' ($children.Count -eq 10 -and @($children.job|Select-Object -Unique).Count -eq 10)
$again=@(Invoke-LFAvatarWorkerFill $t.root worker $children $fakeStart)
Check 'Next worker pass neither duplicates nor starts an eleventh job' ($again.Count -eq 10 -and $global:concurrencyStarts.Count -eq 10 -and @(Get-LFAvatarTasks $t.root other 1).Count -eq 0)
Policy $t 3
$lowered=@(Invoke-LFAvatarWorkerFill $t.root worker $children $fakeStart)
Check 'Lowering the live limit preserves ten in-flight executors without starting more' ($lowered.Count -eq 10 -and $global:concurrencyStarts.Count -eq 10)
Policy $t 10
foreach($i in 0..9){Processing $t $i};foreach($child in $children){$child.HasExited=$true}
$empty=@(Invoke-LFAvatarWorkerFill $t.root restarted $children $fakeStart)
Check 'Ten durable processing jobs reserve slots after executors exit and worker restarts' ($empty.Count -eq 0 -and $global:concurrencyStarts.Count -eq 10)
$done=Read-LFAvatarJob $t.dir $t.jobs[0];$done.provider_terminal=$true;$done.provider_status='completed';$done.stage='Avatar Ready';Save-LFAvatarJob $t.dir $done
$refill=@(Invoke-LFAvatarWorkerFill $t.root restarted @() $fakeStart)
Check 'A completed video automatically refills exactly one available paid slot' ($refill.Count -eq 1 -and $global:concurrencyStarts.Count -eq 11 -and $global:concurrencyStarts[10].new_provider)
$failed=Read-LFAvatarJob $t.dir $t.jobs[1];$failed.provider_terminal=$true;$failed.provider_status='failed';$failed.stage='Exception';$failed.error='Fixture terminal failure';Save-LFAvatarJob $t.dir $failed
$refill=@(Invoke-LFAvatarWorkerFill $t.root restarted $refill $fakeStart)
Check 'Terminal failure frees capacity for a different authorized job, never retries the failed job' ($refill.Count -eq 2 -and $global:concurrencyStarts.Count -eq 12 -and $t.jobs[1] -notin $refill.job)
Check 'Concurrency and refill preserve immutable billing authorization and receipt bytes' ((Get-FileHash (Get-LFApprovalPath $t.dir $t.authorization authorization)).Hash -eq $authHash -and (Get-FileHash (Get-LFApprovalPath $t.dir $t.authorization consumed)).Hash -eq $receiptHash)

$t=NewCase 'configured' 6;Policy $t 2
$before=$global:concurrencyStarts.Count;$children=@(Invoke-LFAvatarWorkerFill $t.root worker @() $fakeStart)
Check 'Configured limit two is honored by both worker and scheduler' ($children.Count -eq 2 -and @(Get-LFAvatarTasks $t.root other 1).Count -eq 0)
Policy $t 4;$children=@(Invoke-LFAvatarWorkerFill $t.root worker $children $fakeStart)
Check 'Increasing the live setting automatically fills newly available slots' ($children.Count -eq 4 -and $global:concurrencyStarts.Count-$before -eq 4)
foreach($bad in @($null,0,-1,11,1.5,'3',$true)){
 Policy $t $bad
 Check "Invalid concurrency fails closed: $bad" (Reject {Get-LFAvatarTasks $t.root worker 1})
}
Policy $t 1
Check 'Provider-disabled safety setting survives concurrency updates' ((Read-LFSharedJson (Join-Path $t.root 'avatar-policy.json')).provider_calls_enabled -eq $false)

$t=NewCase 'uncertain' 4;Policy $t 3
foreach($i in 0..2){Processing $t $i}
$j=Read-LFAvatarJob $t.dir $t.jobs[0];$j.stage='Exception';$j.video_id=$null;$j.exception_kind='submission uncertain';Save-LFAvatarJob $t.dir $j
Check 'Unknown submission outcome holds a slot and blocks a fourth start' (@(Get-LFAvatarTasks $t.root restarted 1).Count -eq 0)
$j=Read-LFAvatarJob $t.dir $t.jobs[1];$j.next_poll_utc=$null;Save-LFAvatarJob $t.dir $j
$poll=@(Get-LFAvatarTasks $t.root restarted 1)
Check 'Existing provider jobs can still be polled when all paid slots are occupied' ($poll.Count -eq 1 -and -not $poll[0].new_provider -and $poll[0].job -eq $t.jobs[1])

$t=NewCase 'transition' 4;Policy $t 3
$j=Read-LFAvatarJob $t.dir $t.jobs[0];$j.submission_intent=$true;$j.lease=LiveLease;Save-LFAvatarJob $t.dir $j
$before=$global:concurrencyStarts.Count;$children=@(Invoke-LFAvatarWorkerFill $t.root worker @() $fakeStart)
Check 'Lease plus submission intent counts once during the submission transition' ($children.Count -eq 2 -and $global:concurrencyStarts.Count-$before -eq 2)

$t=NewCase 'reuse' 4 4;Policy $t 3
foreach($i in 0..2){Processing $t $i}
$reuseHash=(Get-FileHash (Join-Path $t.dir 'avatars/reuse.mp4')).Hash
$local=@(Get-LFAvatarTasks $t.root worker 1)
Check 'Approved local reuse can run while all provider slots are full' ($local.Count -eq 1 -and -not $local[0].new_provider -and $local[0].job -eq $t.jobs[3])
Check 'Scheduler leaves reusable approved media intact' ((Get-FileHash (Join-Path $t.dir 'avatars/reuse.mp4')).Hash -eq $reuseHash)

$t=NewCase 'engine' 3
$j=Read-LFAvatarJob $t.dir $t.jobs[1];$j.engine.type='avatar_iv';Save-LFAvatarJob $t.dir $j
$children=@(Invoke-LFAvatarWorkerFill $t.root worker @() $fakeStart)
Check 'Ten-slot scheduling still enforces IV on Slide 1 and III on new later generations' ($children.Count -eq 2 -and $t.jobs[1] -notin $children.job -and (Read-LFAvatarJob $t.dir $t.jobs[1]).stage -eq 'Exception')

$t=NewCase 'paused' 3
Set-LFAvatarPause $t.root $t.id $true
Check 'Paused projects do not refill or create new paid work' (@(Invoke-LFAvatarWorkerFill $t.root worker @() $fakeStart).Count -eq 0)
Set-LFAvatarPause $t.root $t.id $false
$j=Read-LFAvatarJob $t.dir $t.jobs[0];$j.stage='Submitting to HeyGen';$j.submission_intent=$true;$j.lease=@{pid=2147483647;started='0'};Save-LFAvatarJob $t.dir $j
$null=Get-LFAvatarTasks $t.root worker 1;$j=Read-LFAvatarJob $t.dir $t.jobs[0]
Check 'Dead executor with uncertain submission becomes an exception, never an automatic retry' ($j.stage -eq 'Exception' -and $j.exception_kind -eq 'submission uncertain' -and $j.submission_intent)

$t=NewCase 'multi-project' 8
$second=NewCase 'multi-project' 8 0 'fedcba654321'
$before=$global:concurrencyStarts.Count;$children=@(Invoke-LFAvatarWorkerFill $t.root worker @() $fakeStart)
$newStarts=@($global:concurrencyStarts|Select-Object -Skip $before)
Check 'Ten-slot budget is shared across projects, with no eleventh reservation' ($children.Count -eq 10 -and @($newStarts.id|Select-Object -Unique).Count -eq 2 -and @(Get-LFAvatarTasks $t.root other 1).Count -eq 0)

$t=NewCase 'race' 6;Policy $t 4
$probes=@()
try{
 foreach($token in 'a','b'){
  $arguments='-NoProfile -ExecutionPolicy Bypass -File "'+$PSCommandPath+'" -RuntimeRoot "'+$t.root+'" -SchedulerProbe -ProbeToken '+$token
  if($SandboxFileWrites){$arguments+=' -SandboxFileWrites'}
  $probes+=Start-Process (Join-Path $PSHOME 'powershell.exe') -WindowStyle Hidden -PassThru -ArgumentList $arguments -RedirectStandardOutput (Join-Path $t.root "$token.log") -RedirectStandardError (Join-Path $t.root "$token.err")
 }
 [IO.File]::WriteAllText((Join-Path $t.root 'probe.go'),'go')
 $deadline=[DateTime]::UtcNow.AddSeconds(20)
 while((-not (Test-Path (Join-Path $t.root 'a.json')) -or -not (Test-Path (Join-Path $t.root 'b.json'))) -and [DateTime]::UtcNow -lt $deadline){Start-Sleep -Milliseconds 100}
 $a=Read-LFSharedJson (Join-Path $t.root 'a.json');$b=Read-LFSharedJson (Join-Path $t.root 'b.json');$claims=@($a.tasks)+@($b.tasks)
 Check 'Two scheduler processes atomically share four slots with no duplicate job claims' ($claims.Count -eq 4 -and @($claims.job|Select-Object -Unique).Count -eq 4)
 Check 'Concurrent scheduler probes make no provider calls' ($a.transport_attempts -eq 0 -and $b.transport_attempts -eq 0)
}finally{
 [IO.File]::WriteAllText((Join-Path $t.root 'probe.stop'),'stop')
 foreach($probe in $probes){$probe.WaitForExit(10000)|Out-Null}
}
Check 'Both scheduler probes finish successfully' (@($probes|Where-Object {-not $_.HasExited}).Count -eq 0 -and (Test-Path (Join-Path $t.root 'a.finished')) -and (Test-Path (Join-Path $t.root 'b.finished')))

Check 'No provider or download transport attempted' ($global:concurrencyTransportAttempts -eq 0)
Write-Host "$script:checks checks passed. Fixture retained: $RuntimeRoot"
