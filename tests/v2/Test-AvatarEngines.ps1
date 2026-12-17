$ErrorActionPreference='Stop'
Import-Module "$PSScriptRoot/../../studio/AvatarProduction.psm1" -Force
$count=0
function Check($Name,$Value){if(-not $Value){throw "FAIL: $Name"};$script:count++;"PASS: $Name"}
function Blocks($Action){try{& $Action;return $false}catch{return $true}}
Check 'Slide 1 selects v3 Avatar IV object' ((ConvertTo-LFCanonicalJson (Get-LFAvatarEngine 1)) -eq '{"type":"avatar_iv"}')
Check 'Slide 2 selects v3 Avatar III object' ((Get-LFAvatarEngine 2).type -eq 'avatar_iii')
foreach($bad in @($null,0,-1,1.5,'slide1.mp4','01',$true,'999999999999')){Check "Invalid metadata blocked: $bad" (Blocks {Get-LFAvatarEngine $bad})}
Check 'Missing engine fails closed' (Blocks {Assert-LFAvatarEngine 1 $null})
Check 'Wrong engine fails closed' (Blocks {Assert-LFAvatarEngine 2 @{type='avatar_iv'}})
Check 'Unknown engine properties fail closed' (Blocks {Assert-LFAvatarEngine 1 @{type='avatar_iv';unknown=1}})
$engine=Get-LFAvatarEngine 2
$cost=Get-LFAvatarCost 2 $engine 60
Check 'Avatar III cost records engine and published range' ($cost.minimum_usd -eq .60 -and $cost.maximum_usd -eq .99 -and $cost.engine.type -eq 'avatar_iii')
Check 'Avatar IV cost uses IV rates' ((Get-LFAvatarCost 1 (Get-LFAvatarEngine 1) 60).maximum_usd -eq 4.83)
Check 'Approved reuse costs zero' ((Get-LFAvatarCost 2 $engine 60 $true).maximum_usd -eq 0)
Check 'Invalid duration blocks cost authorization' (Blocks {Get-LFAvatarCost 2 $engine ([double]::NaN)})
$row=[pscustomobject]@{number=2;selected_take=1;engine=$engine;cost_estimate=$cost;narration=@{sha256='audio';path='arbitrary-slide1.wav'}}
$job=[pscustomobject]@{slide=2;take=1;engine=$engine;cost_estimate=$cost;row=$row;preset=@{id='identity'}}
$snapshot=@{slides=@($row);avatar_preset=$job.preset}
Assert-LFAvatarJobBinding $snapshot $job
Check 'Metadata wins over arbitrary audio filename' ($job.engine.type -eq 'avatar_iii')
$copy=$job|ConvertTo-Json -Depth 20|ConvertFrom-Json
Check 'Same engine asset reuses cache identity' (Test-LFAvatarSameAsset $job $copy)
$copy.engine=@{type='avatar_iv'}
Check 'Engine change invalidates cache identity' (-not (Test-LFAvatarSameAsset $job $copy))
Check 'Engine tampering blocked before provider work' (Blocks {Assert-LFAvatarJobBinding $snapshot $copy})
$copy.engine=$null
Check 'Legacy unknown engine blocked' (Blocks {Assert-LFAvatarJobBinding $snapshot $copy})
Check 'Duplicate authorized slide blocked' (Blocks {Assert-LFAvatarJobBinding @{slides=@($row,$row);avatar_preset=$job.preset} $job})
$worker=Get-Content -Raw "$PSScriptRoot/../../studio/Invoke-AvatarStep.ps1"
Check 'Paid request explicitly carries v3 engine object' ($worker.Contains('$body=@{engine=$j.engine;'))
Check 'Input check precedes provider lookup' ($worker.IndexOf(' CheckInputs') -lt $worker.IndexOf('$look=Request GET'))
# Selection snapshots and approved registry reuse: isolated local fixture with mocked narration.
$fixture=Join-Path $PSScriptRoot ('engine-fixture-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory((Join-Path $fixture 'avatars'))
try{
 $auth=Get-Module -All Authorization | Select-Object -First 1
 & $auth {
  param($fixture)
  function Read-LFProject {param($Root,$Id) [pscustomobject]@{version=1;source=@{sha256='source'};preset=@{id='test';version=1;avatar=@{id='SKM-BLUE-7'};recording=@{authoritative_selected_narration=$true};encoding=@{};placement=@{}};slides=@([pscustomobject]@{number=1;enabled=$true;script='test';title='One'},[pscustomobject]@{number=2;enabled=$true;script='test';title='Two'})}}
  function Read-LFNarrationFile {param($Dir) @{revisions=@();intent_revision=1}}
  function Get-LFCurrentRevision {param($n,$p,$s) @{id='revision';selected_take=1;script_sha256=(Get-LFTextHash 'test');pause_seconds=0;takes=@(@{number=1;attempts=@(@{id='attempt'});asset=@{decode_ok=$true;duration_seconds=60;path='arbitrary-slide99.wav';sha256='narration';post_speech_silence_seconds=0;pause_samples=0;pause_sample_rate=48000}})}}
  function Test-LFTake {param($Dir,$t) $true}
  $first=Get-LFSelectionInputs 'unused' 'project' $fixture
  if(-not $first.snapshot.can_authorize -or $first.snapshot.slides[0].engine.type -ne 'avatar_iv' -or $first.snapshot.slides[1].engine.type -ne 'avatar_iii'){throw 'Snapshot engine selection failed.'}
  [IO.File]::WriteAllText((Join-Path $fixture 'avatars/approved.mp4'),'fixture bytes; no media processing')
  $candidate=@{id='approved';slide_number=2;engine=@{type='avatar_iii'};status='approved';narration_sha256='narration';preset_sha256=$first.snapshot.avatar_preset_sha256;path='avatars/approved.mp4';sha256=(Get-FileHash (Join-Path $fixture 'avatars/approved.mp4')).Hash;validation=@{passed=$true;authoritative_audio_verified=$true}}
  [IO.File]::WriteAllText((Join-Path $fixture 'avatars.json'),(ConvertTo-Json -Depth 20 @{assets=@($candidate)}))
  $reused=Get-LFSelectionInputs 'unused' 'project' $fixture
  if($reused.snapshot.expected_new_provider_jobs -ne 1 -or $reused.snapshot.slides[1].cost_estimate.maximum_usd -ne 0 -or -not $reused.snapshot.slides[1].reusable_avatar){throw 'Approved engine-bound registry reuse failed.'}
  $candidate.engine.type='avatar_iv';[IO.File]::WriteAllText((Join-Path $fixture 'avatars.json'),(ConvertTo-Json -Depth 20 @{assets=@($candidate)}))
  $changed=Get-LFSelectionInputs 'unused' 'project' $fixture
  if($changed.snapshot.expected_new_provider_jobs -ne 2 -or $changed.binding_sha256 -eq $reused.binding_sha256){throw 'Engine mismatch failed to invalidate reuse fingerprint.'}
  $candidate.engine=$null;[IO.File]::WriteAllText((Join-Path $fixture 'avatars.json'),(ConvertTo-Json -Depth 20 @{assets=@($candidate)}))
  $unknown=Get-LFSelectionInputs 'unused' 'project' $fixture
  if($unknown.snapshot.can_authorize -or $unknown.snapshot.slides[1].reusable_avatar){throw 'Unknown approved engine must block authorization and reuse.'}
 } $fixture
 Check 'Selection snapshot records model and costs for both slides' $true
 Check 'Approved matching engine registry output reused at zero cost' $true
 Check 'Wrong or unknown registry engine cannot earn reuse; fingerprint changes' $true
}finally{Remove-Item -LiteralPath $fixture -Recurse -Force}


$p=[pscustomobject]@{preset=Get-LFPreset;avatar_choice=$null}
$p.preset.avatar.id='dddddddddddddddddddddddddddddddd'
$p.avatar_choice=[pscustomobject]@{id=$p.preset.avatar.id;status='completed';orientation='landscape';engines=@('avatar_iv','avatar_iii','heygen-avatar-6-turbo','unknown');engines_verified=$true}
Check 'New verified look exposes only recognized provider-compatible engines' (('heygen-avatar-6-turbo' -in @(Get-LFEngineOptions $p)) -and 'unknown' -notin @(Get-LFEngineOptions $p) -and 'avatar_v' -notin @(Get-LFEngineOptions $p))
$p.avatar_choice.engines_verified=$false
Check 'Unverified choice does not unlock Turbo' ('heygen-avatar-6-turbo' -notin @(Get-LFEngineOptions $p))
$p.avatar_choice.engines_verified=$true;$p.avatar_choice.id='eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee'
Check 'Mismatched avatar identity cannot unlock Turbo' ('heygen-avatar-6-turbo' -notin @(Get-LFEngineOptions $p))

"$count checks passed; no provider transport invoked."
