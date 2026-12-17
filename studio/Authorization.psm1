$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'Narration.psm1')

Import-Module (Join-Path $PSScriptRoot 'AvatarCalibration.psm1')
function ConvertTo-LFCanonicalJson($Value){
 if($null -eq $Value){return 'null'}
 if($Value -is [Collections.IDictionary]){
  $parts=@(foreach($key in @($Value.Keys|Sort-Object)){(ConvertTo-Json ([string]$key) -Compress)+':'+(ConvertTo-LFCanonicalJson $Value[$key])});return '{'+($parts -join ',')+'}'
 }
 if($Value.GetType().FullName -eq 'System.Management.Automation.PSCustomObject'){
  $parts=@(foreach($key in @($Value.PSObject.Properties.Name|Sort-Object)){(ConvertTo-Json ([string]$key) -Compress)+':'+(ConvertTo-LFCanonicalJson $Value.$key)});return '{'+($parts -join ',')+'}'
 }
 if($Value -is [Collections.IEnumerable] -and $Value -isnot [string]){return '['+(@(foreach($item in $Value){ConvertTo-LFCanonicalJson $item}) -join ',')+']'}
 ConvertTo-Json -InputObject $Value -Compress
}
# Engine policy is derived only from authoritative slide metadata, never media paths.
function Get-LFEngineOptions($Project){
 $known=@('avatar_iv','avatar_iii','avatar_v','heygen-avatar-6-turbo','heygen-avatar-6')
 # Modern choices record only engines actually reported by the private HeyGen catalog.
 # Crop is an independent visual calibration concern, not provider engine compatibility.
 $choice=$Project.avatar_choice
 if($choice -and $choice.engines_verified -eq $true -and $choice.id -eq $Project.preset.avatar.id -and $choice.status -eq 'completed' -and $choice.orientation -eq 'landscape'){
  return @($known|Where-Object {$_ -in $choice.engines})
 }
 # Keep historical approved settings readable without changing their receipts.
 if($Project.preset.avatar.id -eq '3425dc336b42484f86f2cd3ff404a14c' -and $Project.preset.avatar.crop.x -eq 640 -and $Project.preset.avatar.crop.y -eq 150){return $known}
 @('avatar_iv','avatar_iii')
}
function Get-LFAvatarEngineLabel($Engine){@{avatar_iv='Avatar IV';avatar_iii='Avatar III';avatar_v='Avatar V';'heygen-avatar-6-turbo'='Avatar VI Turbo';'heygen-avatar-6'='Avatar VI Pro'}[[string]$Engine.type]}
function Assert-LFEngineShape($Number,$Engine){
 $null=Get-LFAvatarEngine $Number
 if(-not $Engine -or $Engine.type -notin @('avatar_iv','avatar_iii','avatar_v','heygen-avatar-6-turbo','heygen-avatar-6') -or (ConvertTo-LFCanonicalJson $Engine) -ne (ConvertTo-LFCanonicalJson @{type=$Engine.type})){throw 'Invalid avatar engine.'}
}
function Get-LFAvatarEngine($Number,$Project=$null){
 if($null -eq $Number -or $Number -is [bool] -or [string]$Number -notmatch '^[1-9][0-9]*$' -or [double]$Number -gt [int]::MaxValue){throw 'Authoritative positive integer slide number required.'}
 $type=if([int]$Number -eq 1){'avatar_iv'}else{'avatar_iii'}
 if($Project -and $Project.engine_selection){
  $cfg=$Project.engine_selection
  $type=if([int]$Number -eq 1){$cfg.intro}else{$cfg.body}
  $override=@($cfg.overrides|Where-Object number -eq $Number)
  if($override.Count -gt 1){throw 'Duplicate engine override.'}
  if($override.Count -eq 1){$type=$override[0].engine}
  if($type -notin @(Get-LFEngineOptions $Project)){throw 'Engine not available for the selected avatar.'}
 }
 @{type=$type}
}
function Assert-LFAvatarEngine($Number,$Engine){
 $expected=Get-LFAvatarEngine $Number
 if(-not $Engine -or (ConvertTo-LFCanonicalJson $Engine) -ne (ConvertTo-LFCanonicalJson $expected)){throw 'Missing, uncertain or mismatched avatar engine.'}
}
function Get-LFAvatarCost($Number,$Engine,$Seconds,[bool]$Reuse=$false,$Expected=$null){
 if($Expected){Assert-LFEngineShape $Number $Engine;if((ConvertTo-LFCanonicalJson $Engine) -ne (ConvertTo-LFCanonicalJson $Expected)){throw 'Unexpected engine.'}}else{Assert-LFAvatarEngine $Number $Engine}
 $duration=[double]$Seconds
 if($duration -le 0 -or [double]::IsNaN($duration) -or [double]::IsInfinity($duration)){throw 'Valid narration duration required for cost estimate.'}
 $rates=switch($Engine.type){'avatar_iv'{2.31;4.83};'avatar_iii'{.60;.99};'avatar_v'{7.20;7.20};'heygen-avatar-6-turbo'{3;3};'heygen-avatar-6'{6;6}}
 @{currency='USD';minimum_usd=if($Reuse){0}else{[math]::Round($duration/60*$rates[0],4)};maximum_usd=if($Reuse){0}else{[math]::Round($duration/60*$rates[1],4)};duration_seconds=$duration;engine=$Engine;basis='Published self-serve range; avatar billing category unverified';pricing_date=if($Engine.type -in @('avatar_iv','avatar_iii')){'2026-10-28'}else{'2026-12-16'};source='https://help.heygen.com/en/articles/10060327-heygen-api-pricing-credits-explained'}
}
function Get-LFAvatarPreset($Project){
 [ordered]@{id=$Project.preset.id;version=$Project.preset.version;avatar=$Project.preset.avatar;encoding=$Project.preset.encoding;authoritative_audio=$Project.preset.recording.authoritative_selected_narration}
}
function Assert-LFSupportedAvatarPreset($Preset,$Project){
 $base=Get-LFAvatarPreset ([pscustomobject]@{preset=Get-LFPreset})
 if((ConvertTo-LFCanonicalJson $base) -eq (ConvertTo-LFCanonicalJson $Preset)){return}
 $choice=$Project.avatar_choice
 if(-not $choice -or [string]$choice.id -notmatch '^[a-fA-F0-9]{32}$' -or $choice.id -ne $Preset.avatar.id -or $choice.name -cne $Preset.avatar.name -or $choice.status -ne 'completed' -or $choice.orientation -ne 'landscape' -or 'avatar_iii' -notin $choice.engines -or 'avatar_iv' -notin $choice.engines){throw 'Unsupported avatar preset. Select a verified HeyGen look.'}
 # Only identity is variable. All proven crop, encoding and narration settings are pinned.
 $base.avatar.id=$choice.id;$base.avatar.name=$choice.name
 if($choice.id -eq '3425dc336b42484f86f2cd3ff404a14c' -and $Preset.avatar.crop.x -eq 640 -and $Preset.avatar.crop.y -eq 150){$base.avatar.crop.x=640;$base.avatar.crop.y=150}
 if((ConvertTo-LFCanonicalJson $base) -ne (ConvertTo-LFCanonicalJson $Preset)){throw 'Unsupported avatar production settings.'}
}
function Resolve-LFReusableAsset([string]$Dir,[string]$Relative){
 if($Relative -notmatch '^avatars/[a-zA-Z0-9_-]{1,40}\.mp4$'){throw 'Invalid reusable avatar path.'}
 $path=[IO.Path]::GetFullPath((Join-Path $Dir $Relative))
 if($path.Length -ge 250 -or -not $path.StartsWith(([IO.Path]::GetFullPath($Dir).TrimEnd('\')+'\'),[StringComparison]::OrdinalIgnoreCase)){throw 'Unsafe reusable avatar path.'}
 $path
}
function Get-LFSelectionInputs([string]$Root,[string]$Id,[string]$Dir,[switch]$ForAssembly){
 $p=Read-LFProject $Root $Id;$n=Read-LFNarrationFile $Dir
 $preset=Get-LFAvatarPreset $p;$presetHash=Get-LFTextHash (ConvertTo-LFCanonicalJson $preset)
 $registryFile=Join-Path $Dir 'avatars.json';$registry=@();$registryHash=$null
 if(Test-Path $registryFile){$registryHash=(Get-FileHash $registryFile).Hash;$registry=@((Get-Content -Raw -Encoding UTF8 $registryFile|ConvertFrom-Json).assets)}
 $rows=@(foreach($s in $p.slides|Where-Object enabled){
  $engine=Get-LFAvatarEngine $s.number $p
  $r=Get-LFCurrentRevision $n $p $s
  $old=@($n.revisions|Where-Object {$_.slide_number -eq $s.number -and $_.selected_take})|Select-Object -Last 1
  $status='missing narration selection';$take=$null;$asset=$null;$reuse=$null;$preparation=$null
  if(-not $r -and $old){$status=if($old.script_sha256 -ne (Get-LFTextHash $s.script)){'script changed after selection'}else{'stale narration selection'}}
  if($r -and $r.selected_take){
   $take=$r.selected_take;$t=@($r.takes|Where-Object number -eq $take)[0];$status='selected asset missing/invalid'
   try{
    if(-not $t -or -not (Test-LFTake $Dir $t) -or -not $t.asset.decode_ok -or [double]$t.asset.duration_seconds -le 0 -or [double]::IsNaN([double]$t.asset.duration_seconds) -or [double]::IsInfinity([double]$t.asset.duration_seconds)){throw 'Invalid take.'}
    if($r.script_sha256 -ne (Get-LFTextHash $s.script)){throw 'Script hash mismatch.'}
    if([double]$t.asset.post_speech_silence_seconds -ne [double]$r.pause_seconds){throw 'Prepared pause mismatch.'}
    if($r.pause_seconds -gt 0 -and ([long]$t.asset.pause_samples -ne [long][math]::Round($r.pause_seconds*$t.asset.pause_sample_rate))){throw 'Pause samples mismatch.'}
    $asset=[ordered]@{id=$r.id+'/'+$take+'/'+$t.attempts[-1].id;path=$t.asset.path;sha256=$t.asset.sha256;duration_seconds=$t.asset.duration_seconds;decode_ok=$true}
    $preparation=[ordered]@{post_speech_silence_seconds=$r.pause_seconds;pause_samples=$t.asset.pause_samples;sample_rate=$t.asset.pause_sample_rate}
    $status='narration selected'
    # Assembly verifies completed jobs and their original receipts independently.
    # Keep uncertain registry engines fail-closed in NEW paid authorization reviews.
    $reuseCandidates=if($ForAssembly){@()}else{$registry}
    foreach($candidate in $reuseCandidates){
     if($candidate.slide_number -ne $s.number -or $candidate.status -ne 'approved' -or $candidate.rejected -eq $true -or $candidate.narration_sha256 -ne $asset.sha256 -or $candidate.preset_sha256 -ne $presetHash -or $candidate.validation.passed -ne $true -or $candidate.validation.authoritative_audio_verified -ne $true){continue}
     if(-not $candidate.engine){throw 'Previously approved avatar has unknown engine; reconcile metadata before generation.'}
     if((ConvertTo-LFCanonicalJson $candidate.engine) -ne (ConvertTo-LFCanonicalJson $engine)){continue}
     try{
      $path=Resolve-LFReusableAsset $Dir $candidate.path
      if((Test-Path $path) -and (Get-FileHash $path).Hash -eq $candidate.sha256){$reuse=[ordered]@{engine=$engine;id=$candidate.id;path=$candidate.path;sha256=$candidate.sha256;narration_sha256=$candidate.narration_sha256;preset_sha256=$candidate.preset_sha256};if($candidate.video_id){$reuse['video_id']=$candidate.video_id};break}
     }catch{ } # Invalid historical assets cannot earn reuse credit.
    }
   }catch{$asset=$null;$preparation=$null;$status='selected asset missing/invalid'}
  }
  [ordered]@{engine=$engine;cost_estimate=if($asset){Get-LFAvatarCost $s.number $engine $asset.duration_seconds ([bool]$reuse) $engine}else{$null};slide_id=$Id+'/'+$s.number;number=$s.number;title=$s.title;selected_take=$take;status=$status;narration=$asset;script_revision=if($r){$r.script_revision}else{$null};script_sha256=Get-LFTextHash $s.script;narration_revision=if($r){$r.id}else{$null};preparation=$preparation;placement_override=$s.placement_override;reusable_avatar=$reuse;new_jobs=if($asset -and -not $reuse){1}else{0}}
 })
 if(@($p.slides.number|Group-Object|Where-Object Count -gt 1).Count){throw 'Duplicate authoritative slide numbers.'}
 $valid=$rows.Count -gt 0 -and @($rows|Where-Object {$_.status -ne 'narration selected'}).Count -eq 0
 $input=[ordered]@{project_id=$Id;project_revision=$p.version;intent_revision=if($n.PSObject.Properties.Name -contains 'intent_revision'){$n.intent_revision}else{0};source_sha256=$p.source.sha256;enabled_slide_set=@($rows.number);excluded_slides=@($p.slides|Where-Object {-not $_.enabled}|ForEach-Object number);avatar_preset=$preset;avatar_preset_sha256=$presetHash;default_placement=$p.preset.placement;recording_policy=$p.preset.recording;registry_sha256=$registryHash;slides=$rows;can_authorize=$valid;expected_new_provider_jobs=@($rows|Where-Object {$_.new_jobs -eq 1}).Count;reusable_avatars=@($rows|Where-Object reusable_avatar).Count}
 @{snapshot=$input;binding_sha256=Get-LFTextHash (ConvertTo-LFCanonicalJson $input)}
}
function Write-LFImmutableJson([string]$Path,$Value){
 $text=ConvertTo-Json -InputObject $Value -Depth 30
 $temp=$Path+'.'+[guid]::NewGuid().ToString('N').Substring(0,8)+'.tmp'
 [IO.File]::WriteAllText($temp,$text,[Text.UTF8Encoding]::new($false))
 # Move is atomic and fails if the destination already exists. Never overwrite approvals.
 [IO.File]::Move($temp,$Path)
}
function Get-LFApprovalPath([string]$Dir,[string]$Id,[string]$Kind){
 if($Id -notmatch '^[A-F0-9]{64}$' -or $Kind -notin @('review','authorization','consumed')){throw 'Invalid approval identifier.'}
 Join-Path $Dir "approvals/$Id.$Kind.json"
}
function Read-LFApproval([string]$Dir,[string]$Id,[string]$Kind){
 $path=Get-LFApprovalPath $Dir $Id $Kind
 $record=Get-Content -Raw -Encoding UTF8 $path|ConvertFrom-Json
 if($record.id -ne $Id -or $record.binding_sha256 -ne (Get-LFTextHash (ConvertTo-LFCanonicalJson $record.snapshot)) -or $record.binding_sha256 -ne $Id){throw 'Approval integrity check failed.'}
 $record
}
function Get-LFAuthorizationStatus([string]$Dir,[string]$Id,$Current){
 $path=Get-LFApprovalPath $Dir $Id 'authorization'
 if(-not (Test-Path $path)){return 'not authorized'}
 $null=Read-LFApproval $Dir $Id 'authorization'
 if(Test-Path (Get-LFApprovalPath $Dir $Id 'consumed')){return 'consumed'}
 if($Id -ne $Current.binding_sha256 -or -not $Current.snapshot.can_authorize){return 'stale'}
 'authorized'
}
function Get-LFSelectionReview([string]$Root,[string]$Id){
 Invoke-LFNarrationLock $Root $Id {param($dir)
  $current=Get-LFSelectionInputs $Root $Id $dir;$saved=$null;$review=$null;$authorization=$null;$status='not authorized'
  $file=Join-Path $dir 'selection-review.json'
  if(Test-Path $file){
   $saved=Get-Content -Raw -Encoding UTF8 $file|ConvertFrom-Json
   if($saved.review_id){
    $review=Read-LFApproval $dir $saved.review_id 'review'
    $status=Get-LFAuthorizationStatus $dir $saved.review_id $current
    if(Test-Path (Get-LFApprovalPath $dir $saved.review_id 'authorization')){$authorization=Read-LFApproval $dir $saved.review_id 'authorization'}
   }
  }
  @{current=$current;saved=$saved;review=$review;authorization=$authorization;authorization_status=$status;review_stale=($review -and $review.id -ne $current.binding_sha256);provider_submission_enabled=$false;calibration=(Get-LFCalibrationPlan $Root $current.snapshot)}
 }
}
function Save-LFSelectionReview([string]$Root,[string]$Id,[string]$Expected,[string]$Phase='review'){
 Invoke-LFNarrationLock $Root $Id {param($dir)
  if($Phase -notin @('review','confirmation')){throw 'Invalid review phase.'}
  $current=Get-LFSelectionInputs $Root $Id $dir
  if($current.binding_sha256 -ne $Expected){throw 'Selections changed in another window. Review again.'}
  if($Phase -eq 'confirmation'){
   if(-not $current.snapshot.can_authorize){throw 'Resolve missing or stale selections first.'}
   Assert-LFCalibrationPlan $Root $current.snapshot
  }
  [void][IO.Directory]::CreateDirectory((Join-Path $dir 'approvals'))
  $rid=$current.binding_sha256;$file=Get-LFApprovalPath $dir $rid 'review'
  if(-not (Test-Path $file)){Write-LFImmutableJson $file @{schema='lectureforge-selection-review-1';id=$rid;timestamp=[DateTime]::UtcNow.ToString('o');binding_sha256=$rid;snapshot=$current.snapshot}}
  Write-LFJson (Join-Path $dir 'selection-review.json') @{review_id=$rid;phase=$Phase;slide=$null}
  Read-LFApproval $dir $rid 'review'
 }
}
function Save-LFReviewNavigation([string]$Root,[string]$Id,[int]$Slide){
 Invoke-LFNarrationLock $Root $Id {param($dir)
  $p=Read-LFProject $Root $Id
  if($Slide -notin @($p.slides.number)){throw 'Unknown slide.'}
  $file=Join-Path $dir 'selection-review.json';$saved=@{review_id=$null;phase='narration';slide=$Slide}
  if(Test-Path $file){$saved=Get-Content -Raw $file|ConvertFrom-Json;$saved.phase='narration';$saved.slide=$Slide}
  Write-LFJson $file $saved
 }
}
function Confirm-LFAvatarAuthorization([string]$Root,[string]$Id,[string]$ReviewId,[string]$Expected){
 Invoke-LFNarrationLock $Root $Id {param($dir)
  $current=Get-LFSelectionInputs $Root $Id $dir
  if($Expected -ne $ReviewId -or $current.binding_sha256 -ne $ReviewId -or -not $current.snapshot.can_authorize){throw 'Stale or incomplete summary. Review selections again.'}
  Assert-LFCalibrationPlan $Root $current.snapshot
  $review=Read-LFApproval $dir $ReviewId 'review'
  $saved=Get-Content -Raw (Join-Path $dir 'selection-review.json')|ConvertFrom-Json
  if($saved.review_id -ne $ReviewId -or $saved.phase -notin @('confirmation','authorized')){throw 'Open the final confirmation summary first.'}
  if(Test-Path (Get-LFApprovalPath $dir $ReviewId 'consumed')){throw 'Authorization already consumed. Resubmission is blocked.'}
  $path=Get-LFApprovalPath $dir $ReviewId 'authorization'
  if(-not (Test-Path $path)){
   Write-LFImmutableJson $path @{schema='lectureforge-avatar-authorization-1';id=$ReviewId;timestamp=[DateTime]::UtcNow.ToString('o');project_id=$Id;project_revision=$current.snapshot.project_revision;binding_sha256=$ReviewId;snapshot=$review.snapshot;authorization='paid avatar generation for these exact selections';provider_jobs_submitted=0;consumer_milestone='D'}
  }
  $record=Read-LFApproval $dir $ReviewId 'authorization'
  Write-LFJson (Join-Path $dir 'selection-review.json') @{review_id=$ReviewId;phase='authorized';slide=$null}
  @{record=$record;file_sha256=(Get-FileHash $path).Hash;status='authorized';provider_jobs_submitted=0}
 }
}
# Milestone D must validate exact inputs and atomically create its consumed receipt
# under the same project mutex BEFORE any request. This milestone has no consumer.
Export-ModuleMember -Function *-LF*
