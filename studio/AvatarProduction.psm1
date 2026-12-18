$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'Authorization.psm1')
Import-Module (Join-Path $PSScriptRoot 'HeyGenProvider.psm1')
Import-Module (Join-Path $PSScriptRoot 'AvatarCalibration.psm1')
function Test-LFAvatarSameAsset($A,$B){
 (ConvertTo-LFCanonicalJson $A.engine) -eq (ConvertTo-LFCanonicalJson $B.engine) -and $A.slide -eq $B.slide -and $A.take -eq $B.take -and $A.row.narration.sha256 -eq $B.row.narration.sha256 -and (ConvertTo-LFCanonicalJson $A.preset) -eq (ConvertTo-LFCanonicalJson $B.preset)
}
function Resolve-LFAvatarSubmission($Dir,$Job){
 if($Job.exception_kind -ne 'existing submission'){return $Job}
 $oldId=$Job.existing_submission_id
 if(-not $oldId -and $Job.error -match '^Existing provider submission ([a-f0-9]{16}) must be reconciled before any replacement\.$'){$oldId=$Matches[1]}
 if(-not $oldId){throw 'Existing submission lineage is unavailable.'}
 $old=Read-LFAvatarJob $Dir $oldId
 if(-not $old.submission_intent -or -not (Test-LFAvatarSameAsset $old $Job)){throw 'Existing submission does not match the slide and narration.'}
 $old
}
function Assert-LFAvatarRecoveryInputs($Root,$Id,$Dir,$Job){
 # Finishing an existing paid asset does not authorize any new provider generation.
 if(-not $Job.submission_intent -or $Job.stage -in @('Queued','Submitting to HeyGen')){throw 'Recovery cannot enter a generation stage.'}
 $null=Assert-LFAvatarArtifactAuthorization $Dir $Job
 $current=Get-LFSelectionInputs $Root $Id $Dir
 $row=@($current.snapshot.slides|Where-Object number -eq $Job.slide)[0]
 if(-not $row -or $row.selected_take -ne $Job.take -or $row.narration.sha256 -ne $Job.row.narration.sha256 -or (ConvertTo-LFCanonicalJson $current.snapshot.avatar_preset) -ne (ConvertTo-LFCanonicalJson $Job.preset)){throw 'Recovered asset no longer matches the selected take, narration or avatar preset.'}
 if((Get-FileHash (Resolve-LFNarrationAsset $Dir $Job.row.narration.path)).Hash -ne $Job.row.narration.sha256){throw 'Authoritative narration changed.'}
}
function Recover-LFAvatarVideo($Root,$Id,$Job,[string]$Url){
 $candidate=Get-LFHeyGenUrlCandidate $Url
 Invoke-LFNarrationLock $Root $Id {param($dir)
  $q=Read-LFAvatarQueue $dir
  if($Job -notin $q.jobs){throw 'Submission is not in this project queue.'}
  $j=Resolve-LFAvatarSubmission $dir (Read-LFAvatarJob $dir $Job)
  if($j.video_id -and $j.video_id -ne $candidate){throw 'Submission is already associated with a different HeyGen video.'}
  if($j.recovery -and $j.video_id -eq $candidate){return @{recovered=$true;already_reconciled=$true;job=$j.id;stage=$j.stage}}
  if($j.lease){throw 'Work is active. Wait for completion before recovering.'}
  if(-not $j.submission_intent -or $j.stage -notin @('Exception','Submitting to HeyGen','Queued','HeyGen Processing')){throw 'No unresolved existing provider submission to recover.'}
  # A crashed queued/submitting record may be recovered, but never run as Queued.
  $originalStage=$j.stage;$j.stage='Exception'
  Assert-LFAvatarRecoveryInputs $Root $Id $dir $j
  $j.stage=$originalStage
  $policy=Join-Path $Root 'avatar-policy.json'
  if((Test-Path $policy) -and (Get-Content -Raw $policy|ConvertFrom-Json).provider_calls_enabled -eq $false){throw 'Provider calls disabled for this isolated fixture runtime.'}
  # No durable fields change until the read-only provider lookup and binding checks succeed.
  $video=Get-LFHeyGenRecoveryVideo $Url $Id $j.slide $j.take
  $j.video_id=[string]$video.id;$j.provider_status=$video.status;$j.provider_terminal=$video.status -in @('completed','failed');$j.provider_calls++
  $j|Add-Member -Force NoteProperty recovery ([pscustomobject]@{url=$Url;video_id=$video.id;verified_title=$video.title;timestamp=[DateTime]::UtcNow.ToString('o');submission=$j.id})
  $j.history+=@('ReconciliationStarted','ProviderJobRecovered');$j.error=$null;$j.exception_kind=$null;$j.next_poll_utc=$null
  $j.stage='HeyGen Processing'
  if($video.status -eq 'completed' -and $video.video_url){$j.download_url=$video.video_url;$j.stage='Downloading Avatar'}
  if($video.status -eq 'failed'){$j.stage='Exception';$j.exception_kind='provider recovery';$j.error='Recovered HeyGen video failed. A replacement requires a new explicit authorization.'}
  $j.history+=,$j.stage;Save-LFAvatarJob $dir $j
  @{recovered=$true;already_reconciled=$false;job=$j.id;stage=$j.stage}
 }
}
function Resolve-LFAvatarPath($Dir,$Relative){
 if($Relative -notmatch '^(avatars/[a-zA-Z0-9_-]{1,40}\.mp4|a/[a-f0-9]{16}/(raw[a-z0-9-]*\.webm|w-[a-f0-9]{8}\.mp4))$'){throw 'Invalid avatar media path.'}
 $path=[IO.Path]::GetFullPath((Join-Path $Dir $Relative));if($path.Length -ge 250 -or -not $path.StartsWith(([IO.Path]::GetFullPath($Dir).TrimEnd('\')+'\'),[StringComparison]::OrdinalIgnoreCase)){throw 'Unsafe avatar media path.'};$path
}
function Read-LFAvatarQueue($Dir){
 $file=Join-Path $Dir 'avatar-queue.json'
 if(Test-Path $file){Get-Content -Raw -Encoding UTF8 $file|ConvertFrom-Json}else{[pscustomobject]@{schema='lectureforge-avatar-queue-1';paused=$false;batches=@();jobs=@()}}
}
function Get-LFAvatarJobPath($Dir,$Job){
 if($Job -notmatch '^[a-f0-9]{16}$'){throw 'Invalid avatar job identifier.'};Join-Path $Dir "a/$Job/job.json"
}
function Read-LFAvatarJob($Dir,$Job){Get-Content -Raw -Encoding UTF8 (Get-LFAvatarJobPath $Dir $Job)|ConvertFrom-Json}
function Save-LFAvatarJob($Dir,$Job){$Job.updated_utc=[DateTime]::UtcNow.ToString('o');Write-LFJson (Get-LFAvatarJobPath $Dir $Job.id) $Job}
function Assert-LFAvatarJobBinding($Snapshot,$Job,[switch]$Historical){
 # Historical verification compares the original inputs, never today's paid policy.
 if(-not $Historical){
  Assert-LFEngineShape $Job.slide $Job.engine
  Assert-LFEngineShape $Job.row.number $Job.row.engine
  if((ConvertTo-LFCanonicalJson $Job.engine) -ne (ConvertTo-LFCanonicalJson $Job.row.engine)){throw 'Job engine differs from immutable authorization.'}
 }
 if($Job.slide -ne $Job.row.number){throw 'Job slide metadata mismatch.'}
 $matches=@($Snapshot.slides|Where-Object number -eq $Job.slide)
 if($matches.Count -ne 1){throw 'Ambiguous authorized slide metadata.'}
 $row=$matches[0]
 if((ConvertTo-LFCanonicalJson $Job.cost_estimate) -ne (ConvertTo-LFCanonicalJson $row.cost_estimate)){throw 'Job cost estimate differs from authorization.'}
 if(-not $row -or $Job.take -ne $row.selected_take -or (ConvertTo-LFCanonicalJson $Job.row) -ne (ConvertTo-LFCanonicalJson $row) -or (ConvertTo-LFCanonicalJson $Job.preset) -ne (ConvertTo-LFCanonicalJson $Snapshot.avatar_preset)){throw 'Avatar job inputs do not match the immutable authorization.'}
}
function Assert-LFAvatarInputs($Root,$Id,$Dir,$Authorization){
 $a=Read-LFApproval $Dir $Authorization 'authorization';Assert-LFSupportedAvatarPreset $a.snapshot.avatar_preset (Read-LFProject $Root $Id);$c=Get-LFSelectionInputs $Root $Id $Dir
 $selectionBinding=if($a.snapshot.PSObject.Properties.Name -contains 'selection_binding'){$a.snapshot.selection_binding}else{$a.binding_sha256}
 if(-not $c.snapshot.can_authorize -or $c.binding_sha256 -ne $selectionBinding){throw 'Authorization stale. Return to Review Selections.'};$a
}
function Get-LFAvatarRecordedEngine($Job,$Snapshot){
 # Reconcile in memory only. Authorization snapshots and old fingerprints stay intact.
 $row=@($Snapshot.slides|Where-Object number -eq $Job.slide)|Select-Object -First 1
 $known=@(foreach($e in @($Job.engine,$Job.row.engine,$row.engine,$Job.request.engine)){
  if($e){
   if($e.type -notin @('avatar_iv','avatar_iii','avatar_v','heygen-avatar-6-turbo','heygen-avatar-6') -or (ConvertTo-LFCanonicalJson $e) -ne (ConvertTo-LFCanonicalJson @{type=$e.type})){throw 'Unrecognized recorded avatar engine.'}
   $e.type
  }
 })
 $known=@($known|Select-Object -Unique)
 if($known.Count -gt 1){throw 'Conflicting recorded avatar engines.'}
 if($known.Count){@{type=$known[0]}}else{$null}
}
# Presentation-only calibration of a downloaded, authorized video. Do not
# change the preset, authorization, provider request, price, or narration.
function Get-LFLocalAvatarCrop($Job,$Root,$Dir){
 if($Root -and (Test-LFCalibrationEnabled $Root)){
  $record=Get-LFCalibration $Root $Job.preset.avatar.id $Job.engine.type
  $preferred=if($record.crop){$record.crop}else{$Job.preset.avatar.crop}
  $path=Resolve-LFAvatarPath $Dir $Job.raw_path
  if((Get-FileHash -LiteralPath $path).Hash -ne $Job.raw_sha256){throw 'Raw video changed before calibration.'}
  $analysis=Invoke-LFCalibrationAnalysis $path $preferred
  return @{authorized_crop=$Job.preset.avatar.crop;applied_crop=$analysis.crop;calibration='automatic alpha silhouette v1';analysis=$analysis}
 }
 $requested=$Job.preset.avatar.crop
 $applied=$requested;$calibration='authorized preset'
 if($Job.preset.avatar.id -eq 'bc8b2a066d92486389f54c87560104e8' -and $Job.engine.type -eq 'heygen-avatar-6-turbo' -and $requested.x -eq 870 -and $requested.y -eq 70 -and $requested.width -eq 640 -and $requested.height -eq 560){
  $applied=@{x=640;y=150;width=640;height=560};$calibration='Swomitra-BG look 1 / VI Turbo centered; verified 2026-12-17'
 }
 @{authorized_crop=$requested;applied_crop=$applied;calibration=$calibration}
}
function Assert-LFAvatarArtifactAuthorization($Dir,$Job){
 $a=Read-LFApproval $Dir $Job.authorization 'authorization'
 Assert-LFAvatarJobBinding $a.snapshot $Job -Historical
 $null=Get-LFAvatarRecordedEngine $Job $a.snapshot
 if($Job.render_crop -and ((ConvertTo-LFCanonicalJson $Job.render_crop.authorized_crop) -ne (ConvertTo-LFCanonicalJson $a.snapshot.avatar_preset.avatar.crop) -or (ConvertTo-LFCanonicalJson $Job.render_crop) -ne (ConvertTo-LFCanonicalJson $Job.validation.render_crop))){throw 'Recorded local crop evidence mismatch.'}
 $receiptPath=Get-LFApprovalPath $Dir $Job.authorization 'consumed'
 if(-not (Test-Path $receiptPath)){throw 'Avatar job authorization was not consumed by the production worker.'}
 $receipt=Get-Content -Raw -Encoding UTF8 $receiptPath|ConvertFrom-Json
 $authorizationHash=(Get-FileHash (Get-LFApprovalPath $Dir $Job.authorization 'authorization')).Hash
 if($receipt.consumer -ne 'lectureforge-avatar-worker-1' -or $receipt.authorization -ne $Job.authorization -or $receipt.authorization_sha256 -ne $authorizationHash){throw 'Avatar job authorization receipt is invalid.'}
 $a
}
function Assert-LFAvatarResumeAuthorization($Root,$Id,$Dir,$Job,$Current=$null){
 $j=Read-LFAvatarJob $Dir $Job
 $repeat=$j.stage -eq 'Authorized' -and $j.authorization_reconciliation
 if(-not $repeat -and ($j.stage -ne 'Exception' -or $j.exception_kind -ne 'stale authorization')){throw 'Only a stale authorization exception may be reconciled.'}
 if($j.lease -or $j.submission_intent -or $j.video_id -or $j.audio_asset_id -or $j.provider_calls -or $j.provider_status -or $j.provider_terminal -or $j.raw_path -or $j.output_path -or $j.existing_submission_id -or $j.recovery -or $j.history -contains 'Submitting to HeyGen'){throw 'Existing or uncertain provider work cannot resume authorization.'}
 $q=Read-LFAvatarQueue $Dir
 # Inspect all durable jobs, including a job written before a queue-save crash.
 $jobs=@(Get-ChildItem (Join-Path $Dir 'a') -Filter job.json -Recurse | ForEach-Object {Get-Content -Raw -Encoding UTF8 $_.FullName|ConvertFrom-Json})
 $latest=@(foreach($jid in $q.jobs){$other=$jobs|Where-Object id -eq $jid;if($other.slide -eq $j.slide){$other}})|Select-Object -Last 1
 if($Job -notin $q.jobs -or $latest.id -ne $Job){throw 'This job has been superseded. Refresh the slide status.'}
 $a=Assert-LFAvatarArtifactAuthorization $Dir $j
 if($a.project_id -ne $Id -or $a.schema -notin @('lectureforge-avatar-authorization-1','lectureforge-avatar-replacement-authorization-1','lectureforge-avatar-resolution-authorization-1')){throw 'Unsupported authorization record.'}
 if($a.revoked -or $a.superseded_by -or $a.provider_jobs_submitted -gt 0 -or ($a.expires_utc -and [DateTimeOffset]::Parse($a.expires_utc) -le [DateTimeOffset]::UtcNow)){throw 'Authorization is revoked, expired, submitted or superseded.'}
 Assert-LFSupportedAvatarPreset $a.snapshot.avatar_preset (Read-LFProject $Root $Id)
 if(-not $Current){$Current=Get-LFSelectionInputs $Root $Id $Dir}
 $binding=if($a.snapshot.selection_binding){$a.snapshot.selection_binding}else{$a.binding_sha256}
 if(-not $Current.snapshot.can_authorize -or $binding -ne $Current.binding_sha256){throw 'Authorization stale. Reauthorize Current Selection is required.'}
 $row=@($Current.snapshot.slides|Where-Object number -eq $j.slide)[0]
 if(-not $row -or $row.reusable_avatar){throw 'A current generation selection without a completed asset is required.'}
 Assert-LFAvatarJobBinding $Current.snapshot $j
 $placement=if($row.placement_override){$row.placement_override}else{$Current.snapshot.default_placement}
 if((ConvertTo-LFCanonicalJson $placement) -ne (ConvertTo-LFCanonicalJson $j.placement)){throw 'Job placement differs from current authorized inputs.'}
 # Walk immutable authorization lineage. Only explicitly authorized failed predecessors
 # may coexist with this unused replacement; never reuse a failed provider submission.
 $ancestors=@();$cursor=$a
 while($cursor.snapshot.replacement_of -or $cursor.snapshot.resolution_of){
  $parentId=if($cursor.snapshot.replacement_of){$cursor.snapshot.replacement_of}else{$cursor.snapshot.resolution_of}
  if($parentId -in $ancestors -or $parentId -eq $Job){throw 'Invalid authorization lineage.'}
  $parent=@($jobs|Where-Object id -eq $parentId)[0]
  if(-not $parent -or $parent.slide -ne $j.slide -or $parentId -notin $q.jobs){throw 'Missing authorization predecessor.'}
  $isReplacement=$cursor.snapshot.replacement_of -or $cursor.snapshot.resolution_kind -eq 'replacement'
  if($isReplacement){if(-not $cursor.snapshot.paid_replacement -or $parent.provider_status -ne 'failed' -or -not $parent.provider_terminal){throw 'Replacement authorization does not identify a terminal failed job.'}}
  elseif($parent.submission_intent -or $parent.video_id -or $parent.provider_calls){throw 'Stale resolution cannot bypass replacement authorization.'}
  $ancestors+=,$parentId;$cursor=Assert-LFAvatarArtifactAuthorization $Dir $parent
 }
 foreach($other in $jobs){
  if($other.id -eq $Job){continue}
  if($other.authorization -eq $j.authorization -and ($other.submission_intent -or $other.video_id -or $other.provider_calls)){throw 'Authorization already used by provider work.'}
  if($other.slide -ne $j.slide){continue}
  if($other.authorization -eq $j.authorization -or ($other.id -notin $q.jobs)){throw 'Conflicting or untracked job exists for this slide.'}
  if($other.lease -or ($other.submission_intent -and -not $other.provider_terminal) -or $other.stage -in @('Queued','Authorized','Submitting to HeyGen','HeyGen Processing')){throw 'Another current provider opportunity exists for this slide.'}
  if((Test-LFAvatarSameAsset $other $j) -and ($other.stage -eq 'Avatar Ready' -or $other.provider_status -eq 'completed' -or $other.output_path)){throw 'Existing completed asset must be reused.'}
  if((Test-LFAvatarSameAsset $other $j) -and $other.provider_status -eq 'failed' -and $other.id -notin $ancestors){throw 'Failed provider job requires explicit replacement authorization.'}
 }
 @{job=$j;authorization=$a;current=$Current;row=$row;already_reconciled=[bool]$repeat}
}
function Get-LFAvatarResumeSummary($Root,$Id,$Job){
 Invoke-LFNarrationLock $Root $Id {param($dir)
  $r=Assert-LFAvatarResumeAuthorization $Root $Id $dir $Job
  @{job=$Job;slide=$r.job.slide;title=$r.row.title;selected_take=$r.job.take;authorization=$r.job.authorization;selection_binding=$r.current.binding_sha256;kind='resume-authorization';expected_new_provider_jobs=0}
 }
}
function Confirm-LFAvatarResumeAuthorization($Root,$Id,$Job,[bool]$Confirm,[string]$Expected){
 if(-not $Confirm){throw 'Explicit reconciliation confirmation is required.'}
 Invoke-LFNarrationLock $Root $Id {param($dir)
  $r=Assert-LFAvatarResumeAuthorization $Root $Id $dir $Job
  if($Expected -ne $r.current.binding_sha256){throw 'Reconciliation summary is stale. Review it again.'}
  $j=$r.job
  if(-not $r.already_reconciled){
   $j|Add-Member NoteProperty authorization_reconciliation ([pscustomobject]@{timestamp=[DateTime]::UtcNow.ToString('o');authorization=$j.authorization;selection_binding=$Expected;previous_stage=$j.stage;exception_kind=$j.exception_kind;error=$j.error;previous_updated_utc=$j.updated_utc;provider_jobs_submitted=0}) -Force
   $j.history+=@('StaleAuthorizationReconciled','Authorized');$j.stage='Authorized';$j.error=$null;$j.exception_kind=$null
   Save-LFAvatarJob $dir $j
  }
  @{job=$j.id;authorization=$j.authorization;stage=$j.stage;already_reconciled=$r.already_reconciled}
 }
}
function Get-LFAvatarResolutionInputs($Root,$Id,$Dir,$Job,$Kind){
 $j=Read-LFAvatarJob $Dir $Job
 if($j.lease){throw 'Work is active. Wait for completion.'}
 if($j.stage -ne 'Exception'){throw 'Only an exception may be reauthorized.'}
 if($Kind -eq 'replacement'){
  if($j.provider_status -ne 'failed'){throw 'Only a failed HeyGen generation may be reauthorized.'}
 }elseif($Kind -eq 'stale'){
  if($j.submission_intent -or $j.video_id -or $j.raw_path -or $j.output_path -or $j.existing_submission_id){throw 'Existing provider work must be resumed or recovered, not reauthorized.'}
 }else{throw 'Unknown authorization resolution.'}
 $current=Get-LFSelectionInputs $Root $Id $Dir
 $row=@($current.snapshot.slides|Where-Object number -eq $j.slide)[0]
 if(-not $current.snapshot.can_authorize -or -not $row){throw 'Resolve missing or stale narration selections first.'}
 $old=Read-LFApproval $Dir $j.authorization authorization
 $binding=if($old.snapshot.selection_binding){$old.snapshot.selection_binding}else{$old.binding_sha256}
 if($Kind -eq 'stale' -and $binding -eq $current.binding_sha256){throw 'Current authorization is still valid.'}
 if($row.reusable_avatar){throw 'A validated reusable avatar is available. Review selections to reuse it.'}
 $q=Read-LFAvatarQueue $Dir
 $latest=@(foreach($jid in $q.jobs){$other=Read-LFAvatarJob $Dir $jid;if($other.slide -eq $j.slide){$other}})|Select-Object -Last 1
 if($latest -and $latest.id -ne $j.id){throw 'This exception has been superseded. Refresh the slide status.'}
 @{job=$j;current=$current;row=$row;queue=$q}
}
function Get-LFAvatarResolutionSummary($Root,$Id,$Job,$Kind){
 Invoke-LFNarrationLock $Root $Id {param($dir)
  $r=Get-LFAvatarResolutionInputs $Root $Id $dir $Job $Kind
  [ordered]@{job=$r.job.id;slide=$r.row.number;title=$r.row.title;selected_take=$r.row.selected_take;engine=$r.row.engine;cost_estimate=$r.row.cost_estimate;narration_sha256=$r.row.narration.sha256;avatar_preset=$r.current.snapshot.avatar_preset;expected_new_provider_jobs=1;reusable_avatars=0;paid_replacement=($Kind -eq 'replacement');kind=$Kind;selection_binding=$r.current.binding_sha256;placement=if($r.row.placement_override){$r.row.placement_override}else{$r.current.snapshot.default_placement}}
 }
}
function Confirm-LFAvatarResolution($Root,$Id,$Job,[bool]$Confirm,[string]$Expected,$Kind){
 if(-not $Confirm){throw 'Explicit generation authorization is required.'}
 Invoke-LFNarrationLock $Root $Id {param($dir)
  $q=Read-LFAvatarQueue $dir
  # Repeated confirmation returns the original result, never a second paid opportunity.
  $prior=@($q.batches|Where-Object {$_.resolution_of -eq $Job -and $_.resolution_kind -eq $Kind})|Select-Object -Last 1
  if($prior){
   $existing=Read-LFAvatarJob $dir $prior.jobs[0];$a=Read-LFApproval $dir $existing.authorization authorization
   if($a.snapshot.selection_binding -ne $Expected){throw 'This exception has been superseded. Refresh the slide status.'}
   return @{authorization=$existing.authorization;job=$existing.id;stage=$existing.stage}
  }
  $r=Get-LFAvatarResolutionInputs $Root $Id $dir $Job $Kind
  $j=$r.job;$current=$r.current;$row=$r.row;$q=$r.queue
  if($Expected -ne $current.binding_sha256){throw 'Authorization summary is stale. Review it again.'}
  $snapshot=[ordered]@{selection_binding=$current.binding_sha256;resolution_of=$j.id;resolution_kind=$Kind;current_selection=$current.snapshot;project_revision=$current.snapshot.project_revision;intent_revision=$current.snapshot.intent_revision;avatar_preset=$current.snapshot.avatar_preset;avatar_preset_sha256=$current.snapshot.avatar_preset_sha256;default_placement=$current.snapshot.default_placement;slides=@($row);expected_new_provider_jobs=1;reusable_avatars=0;paid_replacement=($Kind -eq 'replacement')}
  $aid=Get-LFTextHash (ConvertTo-LFCanonicalJson $snapshot);[void][IO.Directory]::CreateDirectory((Join-Path $dir 'approvals'));$authPath=Get-LFApprovalPath $dir $aid authorization
  if(-not (Test-Path $authPath)){Write-LFImmutableJson $authPath @{schema='lectureforge-avatar-resolution-authorization-1';id=$aid;timestamp=[DateTime]::UtcNow.ToString('o');project_id=$Id;binding_sha256=$aid;snapshot=$snapshot;authorization='one paid generation for the current selection';provider_jobs_submitted=0;consumer_milestone='D'}}
  $receipt=Get-LFApprovalPath $dir $aid consumed
  if(-not (Test-Path $receipt)){Write-LFImmutableJson $receipt @{consumer='lectureforge-avatar-worker-1';authorization=$aid;authorization_sha256=(Get-FileHash $authPath).Hash;timestamp=[DateTime]::UtcNow.ToString('o')}}
  $jid=(Get-LFTextHash ($aid+'/'+$row.number)).Substring(0,16).ToLowerInvariant();$path=Get-LFAvatarJobPath $dir $jid;[void][IO.Directory]::CreateDirectory((Split-Path $path))
  if(-not (Test-Path $path)){
   $replacement=[ordered]@{id=$jid;authorization=$aid;slide=$row.number;engine=$row.engine;cost_estimate=$row.cost_estimate;take=$row.selected_take;row=$row;preset=$snapshot.avatar_preset;placement=if($row.placement_override){$row.placement_override}else{$snapshot.default_placement};stage='Authorized';history=@('Authorized');error=$null;exception_kind=$null;lease=$null;submission_intent=$false;video_id=$null;audio_asset_id=$null;provider_status=$null;provider_terminal=$false;provider_calls=0;next_poll_utc=$null;download_url=$null;raw_path=$null;raw_sha256=$null;output_path=$null;output_sha256=$null;validation=$null;attempt=0;updated_utc=[DateTime]::UtcNow.ToString('o')}
   Write-LFJson $path $replacement
  }
  $q.jobs=@($q.jobs+$jid|Select-Object -Unique);$q.batches+=@{authorization=$aid;jobs=@($jid);resolution_of=$j.id;resolution_kind=$Kind};Write-LFJson (Join-Path $dir 'avatar-queue.json') $q
  @{authorization=$aid;job=$jid;stage=(Read-LFAvatarJob $dir $jid).stage}
 }
}
function Get-LFAvatarReplacementSummary($Root,$Id,$Job){Get-LFAvatarResolutionSummary $Root $Id $Job 'replacement'}
function Confirm-LFAvatarReplacement($Root,$Id,$Job,[bool]$Confirm,[string]$Expected){Confirm-LFAvatarResolution $Root $Id $Job $Confirm $Expected 'replacement'}
function Start-LFAvatarBatch($Root,$Id){
 Invoke-LFNarrationLock $Root $Id {param($dir)
  $reviewFile=Join-Path $dir 'selection-review.json';if(-not (Test-Path $reviewFile)){return}
  $saved=Get-Content -Raw $reviewFile|ConvertFrom-Json
  if($saved.phase -ne 'authorized' -or -not $saved.review_id){return}
  $queue=Read-LFAvatarQueue $dir
  if($queue.paused){return}
  if($saved.review_id -in @($queue.batches.authorization)){return}
  $receipt=Get-LFApprovalPath $dir $saved.review_id 'consumed'
  try{$auth=Assert-LFAvatarInputs $Root $Id $dir $saved.review_id}catch{return}
  if(Test-Path $receipt){$claim=Get-Content -Raw $receipt|ConvertFrom-Json;if($claim.consumer -ne 'lectureforge-avatar-worker-1' -or $claim.authorization -ne $auth.id -or $claim.authorization_sha256 -ne (Get-FileHash (Get-LFApprovalPath $dir $auth.id 'authorization')).Hash){throw 'Incompatible consumed authorization. No work started.'}}
  else{Write-LFImmutableJson $receipt @{consumer='lectureforge-avatar-worker-1';authorization=$auth.id;authorization_sha256=(Get-FileHash (Get-LFApprovalPath $dir $auth.id 'authorization')).Hash;timestamp=[DateTime]::UtcNow.ToString('o')}}
  # Deterministic IDs recover a crash between receipt, job creation, and queue save.
  $ids=@(foreach($row in $auth.snapshot.slides){
   # Whole-lecture confirmation must not duplicate a current per-slide authorization.
   $held=@(foreach($oldId in $queue.jobs){
    $old=Read-LFAvatarJob $dir $oldId
    if($old.slide -eq $row.number -and $old.stage -in @('Authorized','Queued')){
     $oldAuth=Read-LFApproval $dir $old.authorization authorization
     if($oldAuth.snapshot.selection_binding -eq $auth.id -and (ConvertTo-LFCanonicalJson $old.row) -eq (ConvertTo-LFCanonicalJson $row)){$old}
    }
   })|Select-Object -Last 1
   if($held){$held.id;continue}
   $jid=(Get-LFTextHash ($auth.id+'/'+$row.number)).Substring(0,16).ToLowerInvariant();$path=Get-LFAvatarJobPath $dir $jid
   if(-not (Test-Path $path)){
    [void][IO.Directory]::CreateDirectory((Split-Path $path))
    $job=[ordered]@{id=$jid;authorization=$auth.id;slide=$row.number;engine=$row.engine;cost_estimate=$row.cost_estimate;take=$row.selected_take;row=$row;preset=$auth.snapshot.avatar_preset;placement=if($row.placement_override){$row.placement_override}else{$auth.snapshot.default_placement};stage='Queued';history=@('Authorized','Queued');error=$null;exception_kind=$null;lease=$null;submission_intent=$false;video_id=if($row.reusable_avatar){$row.reusable_avatar.video_id}else{$null};audio_asset_id=$null;provider_status=$null;provider_terminal=$false;provider_calls=0;next_poll_utc=$null;download_url=$null;raw_path=$null;raw_sha256=$null;output_path=$null;output_sha256=$null;validation=$null;attempt=0;updated_utc=[DateTime]::UtcNow.ToString('o')}
    # Reauthorizing an identical take cannot silently create a duplicate live job.
    foreach($oldId in $queue.jobs){
     $old=Read-LFAvatarJob $dir $oldId
     if(-not $old.engine -and $old.slide -eq $row.number -and $old.row.narration.sha256 -eq $row.narration.sha256 -and (ConvertTo-LFCanonicalJson $old.preset) -eq (ConvertTo-LFCanonicalJson $job.preset)){throw 'Existing matching job has unknown engine. Reconcile metadata before generation.'}
     if((ConvertTo-LFCanonicalJson $old.engine) -eq (ConvertTo-LFCanonicalJson $row.engine) -and $old.row.narration.sha256 -eq $row.narration.sha256 -and (Get-LFTextHash (ConvertTo-LFCanonicalJson $old.preset)) -eq $auth.snapshot.avatar_preset_sha256 -and $old.slide -eq $row.number){
      if($old.stage -eq 'Avatar Ready' -and $old.validation.passed -and (Test-Path (Resolve-LFAvatarPath $dir $old.output_path)) -and (Get-FileHash (Resolve-LFAvatarPath $dir $old.output_path)).Hash -eq $old.output_sha256){$job.output_path=$old.output_path;$job.output_sha256=$old.output_sha256;if($old.render_crop){$job['render_crop']=$old.render_crop};$job.stage='Validating';break}
      if($old.provider_status -eq 'completed' -and $old.video_id){
       $job.video_id=$old.video_id;$job.submission_intent=$true;$job.provider_status='completed';$job.provider_terminal=$true;$job.audio_asset_id=$old.audio_asset_id;$job.stage='HeyGen Processing'
       if($old.raw_path -and (Test-Path (Resolve-LFAvatarPath $dir $old.raw_path)) -and (Get-FileHash (Resolve-LFAvatarPath $dir $old.raw_path)).Hash -eq $old.raw_sha256){$job.raw_path=$old.raw_path;$job.raw_sha256=$old.raw_sha256;$job.stage='Avatar Downloaded'}
       break
      }
      if($old.submission_intent -and -not $old.provider_terminal){$job.existing_submission_id=$old.id;$job.stage='Exception';$job.exception_kind='existing submission';$job.error='Existing provider submission '+$old.id+' must be reconciled before any replacement.';break}
     }
    }
    Write-LFJson $path $job
   };$jid
  })
  $queue.jobs=@($queue.jobs+$ids|Select-Object -Unique);$queue.batches+=@{authorization=$auth.id;jobs=$ids};Write-LFJson (Join-Path $dir 'avatar-queue.json') $queue
 }
}
function Get-LFAvatarStatus($Root,$Id){
 # Read-only, no provider requests, no media hashing on frequent dashboard reads.
 Invoke-LFNarrationLock $Root $Id {param($dir)
  $q=Read-LFAvatarQueue $dir;$jobs=@(foreach($jid in $q.jobs){Read-LFAvatarJob $dir $jid})
  $latest=$q.batches|Select-Object -Last 1;$active=@($jobs|Group-Object slide|ForEach-Object {$_.Group|Select-Object -Last 1}|Sort-Object slide)
  # Eligibility is read-only; confirmation repeats every check under this same lock.
  foreach($j in $active){$j|Add-Member NoteProperty can_retry_submission (Test-LFAvatarSubmissionRetry $j) -Force}
  $resumeCurrent=$null
  foreach($j in $active){
   if($j.stage -eq 'Exception' -and $j.exception_kind -eq 'stale authorization'){
    $eligible=$false
    try{if(-not $resumeCurrent){$resumeCurrent=Get-LFSelectionInputs $Root $Id $dir};$null=Assert-LFAvatarResumeAuthorization $Root $Id $dir $j.id $resumeCurrent;$eligible=$true}catch{}
    $j|Add-Member NoteProperty can_resume_authorization $eligible -Force
   }
  }
  # Blocked rows follow their recovered original; only that original is processed.
  $active=@(foreach($j in $active){if($j.exception_kind -eq 'existing submission'){$source=Resolve-LFAvatarSubmission $dir $j;if($source.recovery){$source}else{$j}}else{$j}})
  foreach($j in @($active)+@($jobs)){
   try{$a=Read-LFApproval $dir $j.authorization authorization;$e=Get-LFAvatarRecordedEngine $j $a.snapshot;$j|Add-Member NoteProperty recorded_engine $e -Force}catch{$j|Add-Member NoteProperty recorded_engine $null -Force}
  }
  if(Test-LFCalibrationEnabled $Root){foreach($j in $active){if($j.engine.type -and $j.preset.avatar.id){$j|Add-Member NoteProperty calibration (Get-LFCalibration $Root $j.preset.avatar.id $j.engine.type) -Force}}}
  $stale=$false;if($latest){$a=Read-LFApproval $dir $latest.authorization 'authorization';$p=Get-Content -Raw (Join-Path $dir 'project.json')|ConvertFrom-Json;$n=Read-LFNarrationFile $dir;$intent=if($n.PSObject.Properties.Name -contains 'intent_revision'){$n.intent_revision}else{0};$stale=($p.version -ne $a.snapshot.project_revision -or $intent -ne $a.snapshot.intent_revision)}
  @{stale=$stale;paused=$q.paused;authorization=if($latest){$latest.authorization}else{$null};jobs=$active;historical_jobs=@($jobs|Where-Object {$_.id -notin $active.id});authorized=$active.Count;ready=@($active|Where-Object stage -eq 'Avatar Ready').Count;exceptions=@($active|Where-Object stage -eq 'Exception').Count;queued=@($active|Where-Object stage -eq 'Queued').Count;provider_processing=@($active|Where-Object {$_.submission_intent -and -not $_.provider_terminal}).Count;provider_calls=($jobs|Measure-Object provider_calls -Sum).Sum}
 }
}
function Test-LFAvatarSubmissionRetry($Job){
 $Job.stage -eq 'Exception' -and $Job.submission_intent -is [bool] -and -not $Job.submission_intent -and
 -not ($Job.video_id -or $Job.provider_status -or $Job.provider_terminal -or $Job.lease -or $Job.recovery -or
       $Job.existing_submission_id -or $Job.raw_path -or $Job.output_path -or $Job.validation -or $Job.row.reusable_avatar) -and
 $Job.history.Count -ge 2 -and $Job.history[-1] -eq 'Queued' -and 'Submitting to HeyGen' -notin $Job.history -and
 $Job.exception_kind -eq 'local validation' -and $Job.error -match '^HeyGen request failed \(HTTP \d+\)\. No automatic submission retry\.$'
}
function Retry-LFAvatarSubmissions($Root,$Id,$Authorization,$Jobs,$Confirm){
 if($Confirm -isnot [bool] -or -not $Confirm){throw 'Explicit paid submission confirmation is required.'}
 $ids=@($Jobs)
 if(-not $ids.Count -or ($ids | Select-Object -Unique).Count -ne $ids.Count){throw 'Select distinct jobs to retry.'}
 Invoke-LFNarrationLock $Root $Id {param($dir)
  $queue=Read-LFAvatarQueue $dir
  $latest=$queue.batches|Select-Object -Last 1
  if(-not $latest -or $latest.authorization -ne $Authorization){throw 'Authorization changed. Refresh the dashboard.'}
  $approved=Assert-LFAvatarInputs $Root $Id $dir $Authorization
  $all=@(foreach($key in $queue.jobs){Read-LFAvatarJob $dir $key})
  $selected=@(foreach($key in $ids){
   $job=@($all|Where-Object id -eq $key)[0]
   if(-not $job -or $job.authorization -ne $Authorization -or -not (Test-LFAvatarSubmissionRetry $job)){throw 'A selected job is no longer eligible. Refresh the dashboard.'}
   Assert-LFAvatarJobBinding $approved.snapshot $job
   $null=Assert-LFAvatarArtifactAuthorization $dir $job
   foreach($other in $all){
    if($other.id -ne $job.id -and ($other.submission_intent -or $other.video_id -or $other.stage -eq 'Queued' -or $other.id -in $ids) -and (Test-LFAvatarSameAsset $other $job)){
     throw 'Another matching job may have reached HeyGen. Reconcile it before retrying.'
    }
   }
   $job
  })
  foreach($job in $selected){
   $job|Add-Member NoteProperty submission_retries (@($job.submission_retries | Where-Object {$_})+@([pscustomobject]@{utc=[DateTime]::UtcNow.ToString('o');error=$job.error;exception_kind=$job.exception_kind})) -Force
   $job.stage='Queued';$job.history+=@('SubmissionRetryConfirmed','Queued')
   $job.error=$null;$job.exception_kind=$null;$job.next_poll_utc=$null
   Save-LFAvatarJob $dir $job
  }
  @{queued=$selected.Count}
 }
}
function Set-LFAvatarPause($Root,$Id,[bool]$Paused){Invoke-LFNarrationLock $Root $Id {param($dir) $q=Read-LFAvatarQueue $dir;$q.paused=$Paused;Write-LFJson (Join-Path $dir 'avatar-queue.json') $q}}
function Repair-LFAvatarJob($Root,$Id,$Job,$Action,$VideoId=$null){
 if($Action -eq 'reconcile'){throw 'Use Recover Existing HeyGen Video with the provider video URL.'}
 Invoke-LFNarrationLock $Root $Id {param($dir)
  $j=Read-LFAvatarJob $dir $Job
  if($Action -eq 'generate'){
   $a=Assert-LFAvatarInputs $Root $Id $dir $j.authorization;Assert-LFAvatarJobBinding $a.snapshot $j
   if(-not $a.snapshot.resolution_of -and -not $j.authorization_reconciliation){throw 'Use the normal production authorization flow.'}
   if($j.authorization_reconciliation -and $j.stage -eq 'Authorized'){$null=Assert-LFAvatarResumeAuthorization $Root $Id $dir $Job}
   if($j.stage -eq 'Queued' -or $j.submission_intent){return}
   if($j.stage -ne 'Authorized' -or $j.lease){throw 'Refresh the slide status before retrying.'}
   $j.stage='Queued';$j.history+=,'Queued';Save-LFAvatarJob $dir $j;return
  }
  if($j.lease){throw 'Work is active. Wait for completion.'};if($j.stage -ne 'Exception'){throw 'Only an exception may be retried.'}
  if($j.recovery){Assert-LFAvatarRecoveryInputs $Root $Id $dir $j}else{$authorization=Assert-LFAvatarInputs $Root $Id $dir $j.authorization;Assert-LFAvatarJobBinding $authorization.snapshot $j}
  switch($Action){
   'resume'{if(-not $j.video_id -or $j.provider_status -eq 'failed'){throw 'No resumable provider job.'};$j.stage='HeyGen Processing'}
   'download'{if(-not $j.video_id -or $j.provider_status -ne 'completed'){throw 'No completed job to download.'};$j.stage='HeyGen Processing'}
   'convert'{if(-not $j.raw_path){throw 'No downloaded avatar.'};$j.stage='Avatar Downloaded'}
   'validate'{
    if(-not $j.output_path -and $j.row.reusable_avatar){
     $reuse=$j.row.reusable_avatar;$path=Resolve-LFReusableAsset $dir $reuse.path
     if((Get-FileHash $path).Hash -ne $reuse.sha256){throw 'Reusable avatar hash mismatch.'}
     $j.output_path=$reuse.path;$j.output_sha256=$reuse.sha256
    }
    if(-not $j.output_path){throw 'No white avatar to validate.'};$j.stage='Validating'
   }
   default{throw 'No paid retry action is supported. Review and explicitly authorize replacements.'}
  };$j.error=$null;$j.exception_kind=$null;$j.next_poll_utc=$null;Save-LFAvatarJob $dir $j
 }
}
function Set-LFAvatarException($Root,$Id,$Job,$Message,$Kind){Invoke-LFNarrationLock $Root $Id {param($dir) $j=Read-LFAvatarJob $dir $Job;$j.stage='Exception';$j.error=$Message;$j.exception_kind=$Kind;$j.lease=$null;Save-LFAvatarJob $dir $j}}
function Get-LFAvatarConcurrency($Root){
 $file=Join-Path (Get-LFRoot $Root) 'avatar-policy.json'
 if(-not (Test-Path -LiteralPath $file)){return 10}
 $policy=Read-LFSharedJson $file
 if($policy.PSObject.Properties.Name -notcontains 'max_concurrent_videos'){return 10}
 $value=$policy.max_concurrent_videos
 if($value -isnot [int] -and $value -isnot [long]){throw 'max_concurrent_videos must be an integer from 1 to 10.'}
 if($value -lt 1 -or $value -gt 10){throw 'max_concurrent_videos must be an integer from 1 to 10.'}
 [int]$value
}
function Get-LFAvatarTasks($Root,$Owner,[ValidateRange(1,10)][int]$Capacity=10){
 # Serialize the count-and-reserve operation across projects and scheduler instances.
 $name='Local\LFA-Scheduler-'+(Get-LFTextHash ((Get-LFRoot $Root).ToLowerInvariant())).Substring(0,24)
 $mutex=[Threading.Mutex]::new($false,$name);$held=$false
 try{
  try{$held=$mutex.WaitOne(60000)}catch [Threading.AbandonedMutexException]{$held=$true}
  if(-not $held){throw 'Avatar scheduler busy. No work reserved.'}
  Get-LFAvatarTasksCore $Root $Owner $Capacity (Get-LFAvatarConcurrency $Root)
 }finally{if($held){$mutex.ReleaseMutex()};$mutex.Dispose()}
}
function Get-LFAvatarTasksCore($Root,$Owner,[int]$Capacity,[int]$Limit){
 $tasks=@();$occupied=0;$liveLeases=0
 # A known nonterminal job or an uncertain submission holds a provider slot, even across restart.
 foreach($p in Get-LFProjects $Root){
  $d=Get-LFProjectPath $Root $p.id;$q=Read-LFAvatarQueue $d
  foreach($jid in $q.jobs){
   $j=Read-LFAvatarJob $d $jid;$live=$false
   if($j.lease -and $j.lease.pid){
    $proc=Get-Process -Id $j.lease.pid -ErrorAction SilentlyContinue
    $live=$proc -and $proc.StartTime.ToUniversalTime().Ticks.ToString() -eq $j.lease.started
    if($live){$liveLeases++}
   }
   # Count a job once, including the Queued -> submission-intent transition.
   if(($j.submission_intent -and -not $j.provider_terminal) -or ($live -and $j.stage -eq 'Queued' -and -not $j.row.reusable_avatar)){$occupied++}
  }
 }
 if($liveLeases -ge $Limit){return}
 $Capacity=[math]::Min($Capacity,$Limit-$liveLeases)
 foreach($p in Get-LFProjects $Root){
  if($tasks.Count -ge $Capacity){break}
  $selected=Invoke-LFNarrationLock $Root $p.id {param($dir)
   $q=Read-LFAvatarQueue $dir;if($q.paused){return};$c=$null
   foreach($jid in $q.jobs){
    $j=Read-LFAvatarJob $dir $jid
    if($j.stage -in @('Avatar Ready','Exception','In Trash')){continue}
    if($j.lease){
     $alive=$false;if($j.lease.pid){$proc=Get-Process -Id $j.lease.pid -ErrorAction SilentlyContinue;$alive=$proc -and $proc.StartTime.ToUniversalTime().Ticks.ToString() -eq $j.lease.started}
     if($alive){continue}
     if($j.stage -eq 'Submitting to HeyGen' -and -not $j.video_id){$j.stage='Exception';$j.exception_kind='submission uncertain';$j.error='Submission interrupted without a job ID. Reconcile the existing job; never resubmit.';$j.lease=$null;Save-LFAvatarJob $dir $j;continue}
     if($j.stage -in @('White Avatar Building','Validating')){$j.stage='Exception';$j.exception_kind='local interrupted';$j.error='Local work interrupted. Existing outputs preserved; use targeted retry.';$j.lease=$null;Save-LFAvatarJob $dir $j;continue}
     $j.lease=$null
    }
    if($j.next_poll_utc -and [DateTimeOffset]::Parse($j.next_poll_utc).UtcDateTime -gt [DateTime]::UtcNow){continue}
    try{if($j.recovery){Assert-LFAvatarRecoveryInputs $Root $p.id $dir $j}else{$a=Assert-LFAvatarInputs $Root $p.id $dir $j.authorization;Assert-LFAvatarJobBinding $a.snapshot $j}}catch{$j.stage='Exception';$j.exception_kind='stale authorization';$j.error=$_.Exception.Message;Save-LFAvatarJob $dir $j;continue}
    if($j.stage -eq 'Authorized'){continue}
    if($j.stage -eq 'Queued' -and -not $j.row.reusable_avatar -and $occupied -ge $Limit){continue}
    $j.lease=@{owner=$Owner;pid=$PID;started=(Get-Process -Id $PID).StartTime.ToUniversalTime().Ticks.ToString()};Save-LFAvatarJob $dir $j
    return @{id=$p.id;job=$jid;new_provider=($j.stage -eq 'Queued' -and -not $j.row.reusable_avatar)}
   }
  }
  if($selected){$tasks+=,$selected;if($selected.new_provider){$occupied++}}
 }
 # One per project per scheduling pass; the main worker immediately repeats up to its capacity.
 $tasks
}
function Invoke-LFAvatarWorkerFill($Root,$Owner,[object[]]$Children,[scriptblock]$StartExecutor){
 # A fresh pass drops exited local executors and fills every available slot.
 # Provider jobs continue to reserve capacity between polling executors.
 $active=@($Children|Where-Object {-not $_.HasExited})
 $limit=Get-LFAvatarConcurrency $Root
 while($active.Count -lt $limit){
  $next=@(Get-LFAvatarTasks $Root $Owner 1)|Select-Object -First 1
  if(-not $next){break}
  try{
   $av=& $StartExecutor $next
   if(-not $av){throw 'Avatar executor did not start.'}
   $active+=,$av
   Invoke-LFNarrationLock $Root $next.id {param($dir)
    $j=Read-LFAvatarJob $dir $next.job
    if($j.lease){$j.lease.pid=$av.Id;$j.lease.started=$av.StartTime.ToUniversalTime().Ticks.ToString();Save-LFAvatarJob $dir $j}
   }
  }catch{
   # No automatic retry: a process may have started before a handoff failure.
   # Keep started children tracked and the durable claim reserved for recovery.
   [Console]::Error.WriteLine('Avatar executor start/handoff failed: '+$_.Exception.Message)
   break
  }
 }
 $active
}
Export-ModuleMember -Function *-LF*
