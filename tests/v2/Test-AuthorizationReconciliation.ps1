param([string]$RuntimeRoot=('C:/LectureForge/work/reconcile-'+[guid]::NewGuid().ToString('N').Substring(0,8)))
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
# Existing fixture builder exercises authorization guards and leaves a pristine template.
& (Join-Path $PSScriptRoot 'Test-AvatarReauthorization.ps1') -RuntimeRoot $RuntimeRoot
Import-Module (Join-Path $repo 'studio/AvatarProduction.psm1') -Force
function Check($Name,$OK){if(-not $OK){throw "FAIL: $Name"};"PASS: $Name"}
function Reject([scriptblock]$Action){try{& $Action|Out-Null;$false}catch{$true}}
function NewCase($Name){
 $root=Join-Path $RuntimeRoot $Name;$id='abcdef123456';$dir=Get-LFProjectPath $root $id
 [void][IO.Directory]::CreateDirectory((Split-Path $dir));Copy-Item -LiteralPath (Join-Path $RuntimeRoot 'guard-template') -Destination $dir -Recurse
 Write-LFJson (Join-Path $root 'avatar-policy.json') @{provider_calls_enabled=$false}
 $c=Get-LFSelectionReview $root $id;$null=Save-LFSelectionReview $root $id $c.current.binding_sha256 confirmation
 $a=Confirm-LFAvatarAuthorization $root $id $c.current.binding_sha256 $c.current.binding_sha256
 Start-LFAvatarBatch $root $id;$q=Read-LFAvatarQueue $dir
 foreach($jid in $q.jobs){$j=Read-LFAvatarJob $dir $jid;$j.stage='Exception';$j.exception_kind='fixture blocked';Save-LFAvatarJob $dir $j}
 $old=Read-LFAvatarJob $dir $q.jobs[0];$old.provider_status='failed';$old.provider_terminal=$true;$old.submission_intent=$true;$old.video_id='fixture-failed';Save-LFAvatarJob $dir $old
 # Reproduce the exact legacy replacement schema used by the three real slides.
 $current=Get-LFSelectionInputs $root $id $dir;$row=$current.snapshot.slides|Where-Object number -eq $old.slide
 $snapshot=[ordered]@{selection_binding=$current.binding_sha256;replacement_of=$old.id;replacement_sequence=1;project_revision=$current.snapshot.project_revision;intent_revision=$current.snapshot.intent_revision;avatar_preset=$current.snapshot.avatar_preset;avatar_preset_sha256=$current.snapshot.avatar_preset_sha256;default_placement=$current.snapshot.default_placement;slides=@($row);expected_new_provider_jobs=1;reusable_avatars=0;paid_replacement=$true}
 $aid=Get-LFTextHash (ConvertTo-LFCanonicalJson $snapshot)
 Write-LFImmutableJson (Get-LFApprovalPath $dir $aid authorization) @{schema='lectureforge-avatar-replacement-authorization-1';id=$aid;project_id=$id;binding_sha256=$aid;snapshot=$snapshot;provider_jobs_submitted=0}
 Write-LFImmutableJson (Get-LFApprovalPath $dir $aid consumed) @{consumer='lectureforge-avatar-worker-1';authorization=$aid;authorization_sha256=(Get-FileHash (Get-LFApprovalPath $dir $aid authorization)).Hash}
 $job=Read-LFAvatarJob $dir $old.id;$job.id=(Get-LFTextHash ($aid+'/'+$row.number)).Substring(0,16).ToLowerInvariant();$job.authorization=$aid;$job.stage='Exception';$job.exception_kind='stale authorization';$job.error='Authorization stale. Return to Review Selections.';$job.history=@('Authorized','Queued');$job.provider_status=$null;$job.provider_terminal=$false;$job.submission_intent=$false;$job.video_id=$null
 [void][IO.Directory]::CreateDirectory((Split-Path (Get-LFAvatarJobPath $dir $job.id)));Save-LFAvatarJob $dir $job
 $q.jobs+=,$job.id;$q.batches+=@{authorization=$aid;replacement_of=$old.id;jobs=@($job.id)};Write-LFJson (Join-Path $dir 'avatar-queue.json') $q
 @{root=$root;id=$id;dir=$dir;job=$job.id;old=$old.id;authorization=$aid;binding=$current.binding_sha256}
}
function Summary($t){Get-LFAvatarResumeSummary $t.root $t.id $t.job}
function Confirm($t){Confirm-LFAvatarResumeAuthorization $t.root $t.id $t.job $true $t.binding}
$t=NewCase 'success';$oldHash=(Get-FileHash (Get-LFAvatarJobPath $t.dir $t.old)).Hash;$authHash=(Get-FileHash (Get-LFApprovalPath $t.dir $t.authorization authorization)).Hash;$queueHash=(Get-FileHash (Join-Path $t.dir 'avatar-queue.json')).Hash
$status=Get-LFAvatarStatus $t.root $t.id
Check 'Only latest stale job offers reconciliation; failed predecessor remains historical' (($status.jobs|Where-Object id -eq $t.job).can_resume_authorization -and $t.old -in $status.historical_jobs.id)
$summary=Summary $t
Check 'Review is read-only; explicit confirmation required' ((Reject {Confirm-LFAvatarResumeAuthorization $t.root $t.id $t.job $false $t.binding}) -and (Read-LFAvatarJob $t.dir $t.job).stage -eq 'Exception')
$result=Confirm $t;$job=Read-LFAvatarJob $t.dir $t.job
Check 'Reconciles to Authorized with same identity and preserved exception audit' ($result.stage -eq 'Authorized' -and $result.authorization -eq $t.authorization -and $result.job -eq $t.job -and $job.authorization_reconciliation.exception_kind -eq 'stale authorization' -and $job.history -contains 'StaleAuthorizationReconciled')
$hash=(Get-FileHash (Get-LFAvatarJobPath $t.dir $t.job)).Hash;$repeat=Confirm $t
Check 'Repeat is idempotent and no jobs or authorizations are created' ($repeat.already_reconciled -and (Get-FileHash (Get-LFAvatarJobPath $t.dir $t.job)).Hash -eq $hash -and (Get-FileHash (Get-LFApprovalPath $t.dir $t.authorization authorization)).Hash -eq $authHash -and (Get-FileHash (Join-Path $t.dir 'avatar-queue.json')).Hash -eq $queueHash)
Check 'Already Authorized has no reconcile action and schedules no provider work' (-not (Get-LFAvatarStatus $t.root $t.id).jobs.Where({$_.id -eq $t.job})[0].can_resume_authorization -and @(Get-LFAvatarTasks $t.root test).Count -eq 0 -and -not $job.submission_intent -and $job.provider_calls -eq 0)
Check 'Older failed job bytes preserved' ((Get-FileHash (Get-LFAvatarJobPath $t.dir $t.old)).Hash -eq $oldHash)
Repair-LFAvatarJob $t.root $t.id $t.job generate;Repair-LFAvatarJob $t.root $t.id $t.job generate
Check 'Separate Generate supports reconciled legacy authorization and queues once' ((Read-LFAvatarJob $t.dir $t.job).stage -eq 'Queued' -and @(Get-LFAvatarTasks $t.root test).Count -eq 1 -and @(Get-LFAvatarTasks $t.root test).Count -eq 0)
$t=NewCase 'changed';$p=Read-LFProject $t.root $t.id;$p.version++;Write-LFJson (Join-Path $t.dir 'project.json') $p
Check 'Truly changed inputs block resume and offer reauthorization' ((Reject {Summary $t}) -and -not (Get-LFAvatarStatus $t.root $t.id).jobs.Where({$_.id -eq $t.job})[0].can_resume_authorization -and (Get-LFAvatarResolutionSummary $t.root $t.id $t.job stale).kind -eq 'stale')
foreach($case in 'completed','active','submitted','receipt','placement','expired','conflict','bypass','superseded'){
 $t=NewCase $case;$j=Read-LFAvatarJob $t.dir $t.job
 switch($case){
  completed {$j.stage='Avatar Ready';Save-LFAvatarJob $t.dir $j}
  active {$j.stage='HeyGen Processing';$j.submission_intent=$true;Save-LFAvatarJob $t.dir $j}
  submitted {$j.provider_calls=1;Save-LFAvatarJob $t.dir $j}
  receipt {$receipt=Get-LFApprovalPath $t.dir $t.authorization consumed;Write-LFJson $receipt @{consumer='invalid'}}
  placement {$j.placement.left=.1;Save-LFAvatarJob $t.dir $j}
  expired {$file=Get-LFApprovalPath $t.dir $t.authorization authorization;$a=Read-LFApproval $t.dir $t.authorization authorization;$a|Add-Member NoteProperty expires_utc '2000-01-01T00:00:00Z';Write-LFJson $file $a;$receipt=Get-Content -Raw (Get-LFApprovalPath $t.dir $t.authorization consumed)|ConvertFrom-Json;$receipt.authorization_sha256=(Get-FileHash $file).Hash;Write-LFJson (Get-LFApprovalPath $t.dir $t.authorization consumed) $receipt}
  conflict {$old=Read-LFAvatarJob $t.dir $t.old;$old.provider_terminal=$false;Save-LFAvatarJob $t.dir $old}
  bypass {$old=Read-LFAvatarJob $t.dir $t.old;$old.provider_status='completed';Save-LFAvatarJob $t.dir $old}
  superseded {$q=Read-LFAvatarQueue $t.dir;$q.jobs+=,$t.old;Write-LFJson (Join-Path $t.dir 'avatar-queue.json') $q}
 }
 Check "$case blocks both review and reconciliation" ((Reject {Summary $t}) -and (Reject {Confirm $t}))
}
Check 'No provider transport attempted' ($global:authorizationTransportAttempts -eq 0)
$t=NewCase 'http';$port=18986;$url="http://127.0.0.1:$port";$boot=$null
$server=Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "'+$repo+'/studio/Server.ps1" -RuntimeRoot "'+$t.root+'" -Port '+$port+' -Instance resume-http -WorkerPid '+$PID) -RedirectStandardOutput "$RuntimeRoot/http.log" -RedirectStandardError "$RuntimeRoot/http.err"
function Post($path,$body){Microsoft.PowerShell.Utility\Invoke-RestMethod -Method Post ($url+$path) -Headers @{'X-LF-Token'=$boot.token} -ContentType application/json -Body ($body|ConvertTo-Json)}
try{
 for($i=0;$i -lt 60;$i++){try{$boot=Microsoft.PowerShell.Utility\Invoke-RestMethod ($url+'/api/bootstrap');break}catch{Start-Sleep -Milliseconds 150}}
 Check 'Actual Milestone E HTTP dispatcher starts' ($boot.milestone -eq 'E')
 $path='/api/avatar-resume-authorization?id='+$t.id
 $summary=Microsoft.PowerShell.Utility\Invoke-RestMethod ($url+$path+'&job='+$t.job)
 Check 'GET uses real route without changing state' ($summary.authorization -eq $t.authorization -and (Read-LFAvatarJob $t.dir $t.job).stage -eq 'Exception')
 Check 'HTTP confirmation required' (Reject {Post $path @{job=$t.job;confirm=$false;expected=$t.binding}})
 $r=Post $path @{job=$t.job;confirm=$true;expected=$t.binding};$repeat=Post $path @{job=$t.job;confirm=$true;expected=$t.binding}
 Check 'HTTP reconciliation preserves authorization, holds Authorized, repeats safely' ($r.stage -eq 'Authorized' -and $r.authorization -eq $t.authorization -and $repeat.already_reconciled -and @(Get-LFAvatarTasks $t.root test).Count -eq 0)
}finally{if($boot){Post '/api/stop' @{}|Out-Null};$null=$server.WaitForExit(10000)}
$t=NewCase 'browser';Write-LFJson (Join-Path $RuntimeRoot 'browser-fixture.json') $t
"Reconciliation fixtures: $RuntimeRoot"
