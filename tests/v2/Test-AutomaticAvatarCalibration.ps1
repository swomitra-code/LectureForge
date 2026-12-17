param([Parameter(Mandatory=$true)][string]$FixtureProject,[Parameter(Mandatory=$true)][string]$Job)
$ErrorActionPreference='Stop'
Remove-Item Env:HEYGEN_API_KEY,Env:ELEVENLABS_API_KEY -ErrorAction SilentlyContinue
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
Import-Module (Join-Path $repo 'studio/AvatarProduction.psm1') -Force
Import-Module (Join-Path $repo 'studio/Assembly.psm1') -Force
Import-Module (Join-Path $repo 'studio/AvatarCalibration.psm1') -Force
$root=Join-Path $env:TEMP ('LF-AutoCal-'+[guid]::NewGuid().ToString('N').Substring(0,8))
$id=Split-Path $FixtureProject -Leaf;$dir=Get-LFProjectPath $root $id
[void][IO.Directory]::CreateDirectory((Split-Path $dir))
Copy-Item -LiteralPath $FixtureProject -Destination $dir -Recurse
Write-LFJson (Join-Path $root 'avatar-policy.json') @{provider_calls_enabled=$false;max_concurrent_videos=1}
Write-LFJson (Join-Path $root 'avatar-calibration-enabled.json') @{enabled=$true}
function Check($name,[bool]$pass){if(-not $pass){throw "FAIL: $name"};Write-Host "PASS: $name"}
$j=Read-LFAvatarJob $dir $Job
Check 'Existing completed paid asset' ($j.stage -eq 'Avatar Ready' -and $j.provider_status -eq 'completed' -and $j.raw_path)
$auth=Get-LFApprovalPath $dir $j.authorization authorization;$receipt=Get-LFApprovalPath $dir $j.authorization consumed
$hash=(Get-FileHash $auth).Hash;$rh=(Get-FileHash $receipt).Hash;$projectHash=(Get-FileHash (Join-Path $dir 'project.json')).Hash
$look=$j.preset.avatar.id;$engine=$j.engine.type
$single=@{avatar_preset=@{avatar=@{id=$look}};slides=@(@{new_jobs=1;engine=@{type=$engine}})}
$batch=@{avatar_preset=$single.avatar_preset;slides=@($single.slides[0],$single.slides[0])}
Check 'Pilot allowed, uncalibrated multi-slide batch blocked' (-not(Get-LFCalibrationPlan $root $single).blocked -and (Get-LFCalibrationPlan $root $batch).blocked)
# Only the isolated copy is reset for a genuine local retry.
$j.stage='Exception';$j.error='Calibration fixture retry';$j.exception_kind='local validation';$j.lease=$null;Save-LFAvatarJob $dir $j
Repair-LFAvatarJob $root $id $Job convert
foreach($step in 1..2){
 $task=@(Get-LFAvatarTasks $root 'auto-calibration-qa' 1)
 Check "Worker stage $step reserved" ($task.Count -eq 1)
 & (Join-Path $repo 'studio/Invoke-AvatarStep.ps1') -RuntimeRoot $root -Id $id -Job $Job
 if($LASTEXITCODE){throw "Local worker failed: $((Read-LFAvatarJob $dir $Job).error)"}
}
$result=Read-LFAvatarJob $dir $Job
Check 'Automatic crop and audio pass' ($result.stage -eq 'Avatar Ready' -and $result.validation.authoritative_audio_verified -and $result.render_crop.analysis.samples.Count -eq 5)
Check 'No new provider calls or changed source/approval' ($j.video_id -eq $result.video_id -and $j.provider_calls -eq $result.provider_calls -and $j.raw_sha256 -eq $result.raw_sha256 -and (Get-FileHash $auth).Hash -eq $hash -and (Get-FileHash $receipt).Hash -eq $rh -and (Get-FileHash (Join-Path $dir 'project.json')).Hash -eq $projectHash)
$cal=Get-LFCalibration $root $look $engine
Check 'Verified preview saved and batch still blocked' ($cal.status -eq 'preview ready' -and (Get-LFCalibrationPlan $root $batch).blocked)
$denied=$false;try{Approve-LFCalibration $root $look $engine ('A'*64) $true|Out-Null}catch{$denied=$true};Check 'Stale preview approval denied' $denied
$null=Approve-LFCalibration $root $look $engine $cal.sha256 $true
Check 'Approval unlocks exact look and engine' (-not(Get-LFCalibrationPlan $root $batch).blocked -and (Get-LFCalibration $root $look 'avatar_iv').status -eq 'calibration required')
$null=Assert-LFAvatarArtifactAuthorization $dir $result
$ready=Get-LFAssemblyReadiness $root $id
Check 'Assembly readiness with original authorization' ($ready.ready -or $ready.can_assemble)
Write-Host "Isolated QA root: $root"