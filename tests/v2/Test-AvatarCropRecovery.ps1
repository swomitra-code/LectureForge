param([Parameter(Mandatory=$true)][string]$FixtureProject,[Parameter(Mandatory=$true)][string]$Job)
$ErrorActionPreference='Stop'
Remove-Item Env:HEYGEN_API_KEY,Env:ELEVENLABS_API_KEY -ErrorAction SilentlyContinue
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
Import-Module (Join-Path $repo 'studio/AvatarProduction.psm1') -Force
Import-Module (Join-Path $repo 'studio/Assembly.psm1') -Force
$root=Join-Path $env:TEMP ('LF-CropRecovery-'+[guid]::NewGuid().ToString('N').Substring(0,8))
$id=Split-Path $FixtureProject -Leaf;$dir=Get-LFProjectPath $root $id
[void][IO.Directory]::CreateDirectory((Split-Path $dir))
Copy-Item -LiteralPath $FixtureProject -Destination $dir -Recurse
Write-LFJson (Join-Path $root 'avatar-policy.json') @{provider_calls_enabled=$false;max_concurrent_videos=1}
function Check($n,[bool]$ok){if(-not $ok){throw "FAIL: $n"};Write-Host "PASS: $n"}
$j=Read-LFAvatarJob $dir $Job
Check 'Fixture is completed provider job with local motion exception' ($j.stage -eq 'Exception' -and $j.provider_status -eq 'completed' -and $j.raw_path -and $j.video_id)
$copy=$j|ConvertTo-Json -Depth 30|ConvertFrom-Json
$crop=Get-LFLocalAvatarCrop $j
Check 'Exact tested look and Turbo get center crop without changing the approved preset' ($crop.applied_crop.x -eq 640 -and $crop.applied_crop.y -eq 150 -and $j.preset.avatar.crop.x -eq 870)
$copy.engine.type='avatar_iii'
Check 'Other engines retain approved crop' ((Get-LFLocalAvatarCrop $copy).applied_crop.x -eq 870)
$copy.engine.type='heygen-avatar-6-turbo';$copy.preset.avatar.id='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
Check 'Other avatar identities retain approved crop' ((Get-LFLocalAvatarCrop $copy).applied_crop.x -eq 870)
$authPath=Get-LFApprovalPath $dir $j.authorization authorization
$receiptPath=Get-LFApprovalPath $dir $j.authorization consumed
$authHash=(Get-FileHash $authPath).Hash;$receiptHash=(Get-FileHash $receiptPath).Hash;$projectHash=(Get-FileHash (Join-Path $dir 'project.json')).Hash
$providerCalls=$j.provider_calls;$videoId=$j.video_id;$rawHash=(Get-FileHash (Join-Path $dir $j.raw_path)).Hash
Repair-LFAvatarJob $root $id $Job convert
Check 'Retry enters local conversion rather than provider submission' ((Read-LFAvatarJob $dir $Job).stage -eq 'Avatar Downloaded')
foreach($step in 1..2){
 $task=@(Get-LFAvatarTasks $root 'crop-qa' 1)
 if($task.Count -ne 1){throw "Expected one task; got $($task.Count)"}
 & (Join-Path $repo 'studio/Invoke-AvatarStep.ps1') -RuntimeRoot $root -Id $id -Job $Job
 if($LASTEXITCODE){throw "Worker step failed $LASTEXITCODE"}
}
$result=Read-LFAvatarJob $dir $Job
Check 'Existing downloaded video recovered to Avatar Ready' ($result.stage -eq 'Avatar Ready' -and $result.validation.passed -and $result.validation.motion.distinct_mouth_frames -gt 1)
Check 'Verified audio and explicit crop evidence recorded' ($result.validation.authoritative_audio_verified -and $result.validation.narration_sha256 -eq $j.row.narration.sha256 -and $result.validation.render_crop.applied_crop.x -eq 640 -and $result.validation.render_crop.authorized_crop.x -eq 870)
Check 'No extra provider calls, same provider video and raw file' ($result.provider_calls -eq $providerCalls -and $result.video_id -eq $videoId -and (Get-FileHash (Join-Path $dir $result.raw_path)).Hash -eq $rawHash)
Check 'Authorization, consumed receipt and source project metadata byte-identical' ((Get-FileHash $authPath).Hash -eq $authHash -and (Get-FileHash $receiptPath).Hash -eq $receiptHash -and (Get-FileHash (Join-Path $dir 'project.json')).Hash -eq $projectHash)
$null=Assert-LFAvatarArtifactAuthorization $dir $result
Check 'Recovered media passes assembly authorization verification' $true
$ready=Get-LFAssemblyReadiness $root $id
Check 'Assembly readiness accepts recovered avatar' ($ready.ready -or $ready.can_assemble)
Write-Host "QA root: $root"
