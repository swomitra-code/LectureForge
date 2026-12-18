param([string]$Install='C:\LF-ENGINE-QA',[Parameter(Mandatory=$true)][string]$FixtureProject)
$ErrorActionPreference='Stop';$WarningPreference='SilentlyContinue'
Remove-Item Env:HEYGEN_API_KEY,Env:ELEVENLABS_API_KEY -ErrorAction SilentlyContinue
Import-Module (Join-Path $Install 'studio\AvatarPicker.psm1') -Force
Import-Module (Join-Path $Install 'studio\AvatarProduction.psm1') -Force
$root=Join-Path 'C:\' ('LF-Engine-Compare-'+[guid]::NewGuid().ToString('N').Substring(0,8));$id=Split-Path $FixtureProject -Leaf
$dir=Get-LFProjectPath $root $id;[void][IO.Directory]::CreateDirectory((Split-Path $dir));Copy-Item -LiteralPath $FixtureProject -Destination $dir -Recurse
Write-LFJson (Join-Path $root 'avatar-policy.json') @{provider_calls_enabled=$false;max_concurrent_videos=1}
Write-LFJson (Join-Path $root 'offline-qa.json') @{offline=$true}
$script:checks=0
function Check($ok,$msg){if(!$ok){throw "FAIL: $msg"};$script:checks++;Write-Host "PASS: $msg"}
function Reject([scriptblock]$task,$msg){$bad=$false;try{$null=& $task}catch{$bad=$true};Check $bad $msg}
function Inventory($path){@(Get-ChildItem -LiteralPath $path -Recurse -File|Sort-Object FullName|ForEach-Object {$_.FullName+'|'+(Get-FileHash -LiteralPath $_.FullName).Hash}) -join ([char]10)}
$p=Read-LFProject $root $id;$before=Inventory $dir
$prior=Get-LFSelectionReview $root $id
$settings=Get-LFEngineSettings $root $id
Check ($settings.locked -and 'avatar_iv' -in $settings.comparison_engines) 'locked original offers compatible Avatar IV comparison'
Reject {Set-LFEngineSettings $root $id $p.version ([pscustomobject]@{intro='avatar_iv';body='avatar_iv';overrides=@()})} 'existing paid engine is not overwritten'
Reject {New-LFEngineVersion $root $id ($p.version-1) avatar_iv} 'stale version rejected'
Reject {New-LFEngineVersion $root $id $p.version unknown_engine} 'unsupported engine rejected'
Check (@(Get-LFProjects $root).Count -eq 1) 'invalid requests create no projects'
$new=New-LFEngineVersion $root $id $p.version avatar_iv
$newDir=Get-LFProjectPath $root $new.id
$review=Get-LFSelectionReview $root $new.id
$s=$review.current.snapshot;$old=$prior.current.snapshot
Check ($new.id -ne $id -and $new.engine_comparison_of -eq $id -and $new.name -match 'Avatar IV comparison$') 'new uniquely named comparison project'
Check ((ConvertTo-LFCanonicalJson $new.preset.avatar) -eq (ConvertTo-LFCanonicalJson $p.preset.avatar)) 'exact same avatar and crop preserved'
Check ($s.source_sha256 -eq $old.source_sha256 -and ($s.enabled_slide_set -join ',') -eq ($old.enabled_slide_set -join ',')) 'source and enabled slides unchanged'
Check ((@($s.slides|ForEach-Object {$_.narration.sha256}) -join ',') -eq (@($old.slides|ForEach-Object {$_.narration.sha256}) -join ',') -and (@($s.slides.selected_take) -join ',') -eq (@($old.slides.selected_take) -join ',')) 'selected narration is reused exactly'
Check (@($new.slides|Where-Object { (Get-LFAvatarEngine $_.number $new).type -ne 'avatar_iv' }).Count -eq 0) 'Avatar IV applied to intro, body and every slide'
if(Test-Path (Join-Path $dir 'placement.json')){Check ((Get-FileHash (Join-Path $dir 'placement.json')).Hash -eq (Get-FileHash (Join-Path $newDir 'placement.json')).Hash) 'avatar placement file copied byte-for-byte'}
Check (!(Test-LFAvatarChoiceLocked $newDir) -and $review.authorization_status -eq 'not authorized' -and !(Test-Path (Join-Path $newDir 'avatar-queue.json')) -and !(Test-Path (Join-Path $newDir 'assembly.json'))) 'new version unlocked and contains no paid job or prior output'
Check ($s.expected_new_provider_jobs -eq $old.slides.Count -and $s.reusable_avatars -eq 0) 'new paid plan requires separate approval'
Check ((Get-LFNarration $root $new.id).provider_calls -eq 0 -and [int](Get-LFAvatarStatus $root $new.id).provider_calls -eq 0) 'no paid or provider calls'
Check ((Inventory $dir) -eq $before) 'original project is byte-identical'
$summary=@{passed=$script:checks;root=$root;original=$id;comparison=$new.id;provider_calls=0}
$summary|ConvertTo-Json|Set-Content (Join-Path $root 'engine-comparison-qa.json') -Encoding UTF8
$summary|ConvertTo-Json
