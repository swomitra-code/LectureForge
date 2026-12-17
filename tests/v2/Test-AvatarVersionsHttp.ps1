param([Parameter(Mandatory=$true)][string]$FixtureProject,[int]$Port=8897)
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
Import-Module (Join-Path $repo 'studio/Production.psm1') -Force
Import-Module (Join-Path $repo 'studio/LibraryFolders.psm1') -Force
if(-not $env:HEYGEN_API_KEY){$env:HEYGEN_API_KEY=[Environment]::GetEnvironmentVariable('HEYGEN_API_KEY','User')}
if(-not $env:HEYGEN_API_KEY){throw 'HeyGen test key is not available'}
Remove-Item Env:ELEVENLABS_API_KEY -ErrorAction SilentlyContinue
$root=Join-Path $env:TEMP ('LFAVHTTP-'+[guid]::NewGuid().ToString('N').Substring(0,8))
$id=Split-Path $FixtureProject -Leaf
$dir=Get-LFProjectPath $root $id;[void][IO.Directory]::CreateDirectory($dir)
foreach($item in 'project.json','source.pptx','narration.json','n','assembly.json'){Copy-Item -LiteralPath (Join-Path $FixtureProject $item) -Destination $dir -Recurse}
$lib=Update-LFLibrary $root ([pscustomobject]@{version=0;operation='create';name='Test lecture folder';parent=''})
$folder=$lib.folders[0].id
$null=Update-LFLibrary $root ([pscustomobject]@{version=$lib.version;operation='move';project_ids=@($id);folder_id=$folder})
$server=Start-Process (Join-Path $PSHOME 'powershell.exe') -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $root 'server.log') -RedirectStandardError (Join-Path $root 'server.err') -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "'+(Join-Path $repo 'studio/Server.ps1')+'" -RuntimeRoot "'+$root+'" -Port '+$Port+' -Instance avatar-version-test -WorkerPid '+$PID)
function Check($n,[bool]$ok){if(-not $ok){throw "FAIL: $n"};Write-Host "PASS: $n"}
try{
 $url="http://127.0.0.1:$Port/";$boot=$null
 for($i=0;$i -lt 40;$i++){Start-Sleep -Milliseconds 250;try{$boot=Invoke-RestMethod ($url+'api/bootstrap') -TimeoutSec 1;break}catch{}}
 if(-not $boot){throw 'Test server did not start'}
 $h=@{'X-LF-Token'=$boot.token}
 function Post($route,$body){Invoke-RestMethod ($url+$route) -Method Post -Headers $h -ContentType 'application/json' -Body (ConvertTo-Json $body -Compress) -TimeoutSec 60}
 $catalog=Post ("api/avatar-looks?id=$id") @{}
 Check 'Live catalog returns locked project with fresh group labels' ($catalog.locked -and $catalog.group_names_synced -and @($catalog.looks|Where-Object group_name).Count -gt 0)
 $look=$catalog.looks|Where-Object {$_.selectable -and $_.id -ne $catalog.selected_id -and 'heygen-avatar-6-turbo' -in $_.engines}|Select-Object -First 1
 Check 'New real HeyGen avatar can be selected' ([bool]$look)
 $body=@{version=$catalog.version;look_id=$look.id;confirm=$false}
 $blocked=$false;try{$null=Post ("api/avatar-version?id=$id") $body}catch{$blocked=$true}
 Check 'HTTP route rejects unconfirmed creation' ($blocked -and @(Get-LFProjects $root).Count -eq 1)
 $body.confirm=$true
 $p=Post ("api/avatar-version?id=$id") $body
 Check 'HTTP creates independent version with selected live avatar' ($p.id -ne $id -and $p.preset.avatar.id -eq $look.id -and @(Get-LFProjects $root).Count -eq 2)
 Check 'New version stays in the original lecture folder' (@((Get-LFLibrary $root).assignments|Where-Object {$_.project_id -eq $p.id -and $_.folder_id -eq $folder}).Count -eq 1)
 $review=Invoke-RestMethod ($url+'api/selections?id='+$p.id) -TimeoutSec 30
 Check 'New version is ready for fresh review and no jobs have started' ($review.current.snapshot.can_authorize -and $review.authorization_status -eq 'not authorized' -and $review.current.snapshot.expected_new_provider_jobs -gt 0 -and -not (Test-Path (Join-Path (Get-LFProjectPath $root $p.id) 'avatar-queue.json')))
 # Simulate a version created before the engine capability patch, as in production.
 $newDir=Get-LFProjectPath $root $p.id
 $legacy=Read-LFProject $root $p.id;$legacy.avatar_choice.engines=@('avatar_iii','avatar_iv')
 $legacy.avatar_choice.PSObject.Properties.Remove('engines_verified')
 Write-LFJson (Join-Path $newDir 'project.json') $legacy
 $current=Post ('api/engine-settings?id='+$p.id) @{}
 Check 'Refresh migrates legacy choices and enables provider-reported VI Turbo' ($current.catalog_status -eq 'current' -and 'heygen-avatar-6-turbo' -in $current.available -and $current.version -eq $legacy.version)
 Check 'Crop warning is independent of provider engine compatibility' ($look.id -eq '3425dc336b42484f86f2cd3ff404a14c' -or $look.id -eq (Get-LFPreset).avatar.id -or $current.crop_calibrated -eq $false)
 $select=Post ('api/engine-choice?id='+$p.id) @{version=$current.version;settings=@{intro='heygen-avatar-6-turbo';body='avatar_iii';overrides=@()}}
 $plan=Invoke-RestMethod ($url+'api/selections?id='+$p.id) -TimeoutSec 30
 $first=$plan.current.snapshot.slides|Where-Object number -eq 1|Select-Object -First 1
 Check 'VI Turbo saved in the production plan and price uses Turbo rate' ($select.engine_selection.intro -eq 'heygen-avatar-6-turbo' -and $first.engine.type -eq 'heygen-avatar-6-turbo' -and $first.cost_estimate.maximum_usd -eq [math]::Round($first.narration.duration_seconds/60*3,4))
 Check 'Engine selection cannot start paid jobs' ($plan.authorization_status -eq 'not authorized' -and -not (Test-Path (Join-Path $newDir 'avatar-queue.json')))
 $lockedBytes=(Get-FileHash (Join-Path $dir 'project.json')).Hash
 $locked=Post ("api/engine-settings?id=$id") @{}
 Check 'Locked original engine settings and project bytes stay unchanged' ($locked.locked -and (Get-FileHash (Join-Path $dir 'project.json')).Hash -eq $lockedBytes)
 Write-Host "Verified live catalog: $(@($catalog.looks).Count) looks; test root: $root"
}finally{
 # Test server only; no worker is started and no provider POST is issued.
 if(-not $server.HasExited){Stop-Process -Id $server.Id}
}
