param([Parameter(Mandatory=$true)][string]$FixtureProject,[string]$RuntimeRoot=(Join-Path $env:TEMP ('LFAV-'+[guid]::NewGuid().ToString('N').Substring(0,8))))
$ErrorActionPreference='Stop'
Remove-Item Env:HEYGEN_API_KEY,Env:ELEVENLABS_API_KEY -ErrorAction SilentlyContinue
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
Import-Module (Join-Path $repo 'studio/AvatarProduction.psm1') -Force
Import-Module (Join-Path $repo 'studio/AvatarPicker.psm1') -Force
$module=Get-Module AvatarPicker
$root=Get-LFRoot $RuntimeRoot
if(Test-Path -LiteralPath $root){throw 'Use a fresh test root.'}
$id=(Split-Path $FixtureProject -Leaf)
$dir=Get-LFProjectPath $root $id
[void][IO.Directory]::CreateDirectory($dir)
foreach($item in 'project.json','source.pptx','narration.json','n','assembly.json'){
 Copy-Item -LiteralPath (Join-Path $FixtureProject $item) -Destination $dir -Recurse
}
Write-LFJson (Join-Path $root 'avatar-policy.json') @{provider_calls_enabled=$false;max_concurrent_videos=1}
function Check($name,[bool]$condition){if(-not $condition){throw "FAIL: $name"};Write-Host "PASS: $name"}
function Inventory($path){ @(Get-ChildItem -LiteralPath $path -Recurse -File|Sort-Object FullName|ForEach-Object { $_.FullName+'|'+(Get-FileHash -LiteralPath $_.FullName).Hash }) -join "\n" }
$original=Inventory $dir
$p=Read-LFProject $root $id
$prior=(Get-LFSelectionReview $root $id).current.snapshot
Check 'Real fixture has verified selected narration' ($prior.can_authorize -and $prior.slides.Count -gt 0)
$look=@{id='dddddddddddddddddddddddddddddddd';name='New avatar QA';selectable=$true;status='completed';orientation='landscape'}
$blocked=$false;try{$null=& $module {param($root,$id,$v,$look) New-LFAvatarVersionFromLook $root $id $v $look} $root $id ($p.version-1) $look}catch{$blocked=$true}
Check 'Stale source revision rejected without creating projects' ($blocked -and @(Get-LFProjects $root).Count -eq 1)
$new=& $module {param($root,$id,$v,$look) New-LFAvatarVersionFromLook $root $id $v $look} $root $id $p.version $look
$newDir=Get-LFProjectPath $root $new.id
$review=Get-LFSelectionReview $root $new.id
$s=$review.current.snapshot
Check 'New version has separate project and correct avatar identity' ($new.id -ne $id -and $new.avatar_version_of -eq $id -and $new.preset.avatar.id -eq $look.id)
Check 'Exact source and slide scope preserved' ($s.source_sha256 -eq $prior.source_sha256 -and ($s.enabled_slide_set -join ',') -eq ($prior.enabled_slide_set -join ','))
Check 'All selected narration is preserved and ready; hash for every selected take matches' ($s.can_authorize -and (@($s.slides|ForEach-Object {$_.narration.sha256}) -join ',') -eq (@($prior.slides|ForEach-Object {$_.narration.sha256}) -join ',') -and (@($s.slides.selected_take) -join ',') -eq (@($prior.slides.selected_take) -join ','))
Check 'Original project files remain byte identical' ((Inventory $dir) -eq $original)
Check 'No inherited avatar jobs, assembly, authorization or paid calls; new choice editable' ($review.authorization_status -eq 'not authorized' -and -not (Test-LFAvatarChoiceLocked $newDir) -and -not (Test-Path (Join-Path $newDir 'assembly.json')) -and -not (Test-Path (Join-Path $newDir 'avatar-queue.json')) -and (Get-LFNarration $root $new.id).provider_calls -eq 0)
Check 'Requires a fresh generation estimate for all included slides' ($s.expected_new_provider_jobs -eq $prior.slides.Count -and $s.reusable_avatars -eq 0)
# Select just one slide for a controlled test, preserving other scripts and takes.
$one=$s.enabled_slide_set[0]
foreach($slide in $new.slides){$slide.enabled=$slide.number -eq $one}
$null=Update-LFProject $root $new.id ([pscustomobject]@{version=$new.version;slides=$new.slides})
$c=Get-LFSelectionReview $root $new.id
Check 'Single-slide production plan preserves the corresponding narration' ($c.current.snapshot.can_authorize -and $c.current.snapshot.expected_new_provider_jobs -eq 1 -and $c.current.snapshot.enabled_slide_set[0] -eq $one)
Start-LFAvatarBatch $root $new.id
Check 'No generation queued before explicit confirmation' ((Read-LFAvatarQueue $newDir).jobs.Count -eq 0)
$null=Save-LFSelectionReview $root $new.id $c.current.binding_sha256 confirmation
$a=Confirm-LFAvatarAuthorization $root $new.id $c.current.binding_sha256 $c.current.binding_sha256
Start-LFAvatarBatch $root $new.id
$q=Read-LFAvatarQueue $newDir
Check 'Fresh explicit confirmation creates one local queue job' ($q.jobs.Count -eq 1 -and $a.record.snapshot.avatar_preset.avatar.id -eq $look.id)
Check 'Paid provider calls remain zero; original still unchanged' ((Get-LFAvatarStatus $root $new.id).provider_calls -eq 0 -and (Inventory $dir) -eq $original)
# A bad selected file fails closed with no partially published project.
$take=$prior.slides[0].narration.path
$copy=Join-Path $dir $take
[IO.File]::AppendAllText($copy,'tamper')
$blocked=$false;try{$null=& $module {param($root,$id,$v,$look) New-LFAvatarVersionFromLook $root $id $v $look} $root $id $p.version $look}catch{$blocked=$true;Write-Host $_.Exception.Message}
Check 'Tampered approved audio blocks clone with no published partial project' ($blocked -and @(Get-LFProjects $root).Count -eq 2 -and @(Get-ChildItem (Join-Path $root 'Projects') -Directory|Where-Object Name -like '*.staging').Count -eq 0)
Write-Host "QA root: $root"
