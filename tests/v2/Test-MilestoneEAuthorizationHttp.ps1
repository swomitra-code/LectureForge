param([Parameter(Mandatory=$true)][string]$RuntimeRoot,[int]$Port=18984)
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
if(-not ([IO.Path]::GetFullPath($RuntimeRoot)).StartsWith((Join-Path $repo 'work/reauth-'),[StringComparison]::OrdinalIgnoreCase)){throw 'Isolated reauth fixture required.'}
Import-Module (Join-Path $repo 'studio/AvatarProduction.psm1') -Force
. (Join-Path $repo 'studio/RuntimeVersion.ps1')
if((Get-Content -Raw (Join-Path $RuntimeRoot 'avatar-policy.json')|ConvertFrom-Json).provider_calls_enabled -ne $false){throw 'Providers must be disabled.'}
function Check($Label,$OK){if(-not $OK){throw "FAIL: $Label"};"PASS: $Label"}
$revision=Get-LFStudioRevision
$legacy=[pscustomobject]@{instance='test';ready=$true;milestone='E';api_version=2}
Check 'Launcher rejects healthy legacy backend with current disk UI' (-not (Test-LFStudioRuntime $legacy test $revision))
$legacy|Add-Member NoteProperty backend_revision old
Check 'Launcher rejects obsolete loaded backend' (-not (Test-LFStudioRuntime $legacy test $revision))
$legacy.backend_revision=$revision
Check 'Launcher reuses matching backend' (Test-LFStudioRuntime $legacy test $revision)
$server=Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "'+$repo+'/studio/Server.ps1" -RuntimeRoot "'+$RuntimeRoot+'" -Port '+$Port+' -Instance milestone-http -WorkerPid '+$PID) -RedirectStandardOutput "$RuntimeRoot/milestone-http.log" -RedirectStandardError "$RuntimeRoot/milestone-http.err"
$url="http://127.0.0.1:$Port";$boot=$null;$id='abcdef123456';$dir=Get-LFProjectPath $RuntimeRoot $id
function Post($Path,$Body){Invoke-RestMethod -Method Post ($url+$Path) -Headers @{'X-LF-Token'=$boot.token} -ContentType application/json -Body ($Body|ConvertTo-Json) -TimeoutSec 20}
try{
 for($i=0;$i -lt 60;$i++){try{$boot=Invoke-RestMethod ($url+'/api/bootstrap');break}catch{Start-Sleep -Milliseconds 150}}
 Check 'Milestone E server started' ($boot.milestone -eq 'E')
 Check 'Health exposes loaded backend revision' ((Invoke-RestMethod ($url+'/api/health')).backend_revision -eq $revision)
 foreach($case in @(@{slide=2;endpoint='reauthorize'},@{slide=3;endpoint='replacement'})){
  $state=Invoke-RestMethod ($url+"/api/avatar-status?id=$id")
  $job=$state.jobs|Where-Object slide -eq $case.slide
  $before=@(Get-ChildItem "$dir/approvals" -Filter '*.authorization.json').Count
  $path="/api/avatar-$($case.endpoint)?id=$id"
  $summary=Invoke-RestMethod ($url+$path+'&job='+$job.id)
  Check "$($case.endpoint) GET reaches dispatcher and is read-only" ($summary.slide -eq $case.slide -and @(Get-ChildItem "$dir/approvals" -Filter '*.authorization.json').Count -eq $before)
  $rejected=$false
  try{Post $path @{job=$job.id;confirm=$false;expected=$summary.selection_binding}|Out-Null}catch{$rejected=$_.ErrorDetails.Message -match 'Explicit generation authorization'}
  Check "$($case.endpoint) requires explicit confirmation through HTTP" $rejected
  $result=Post $path @{job=$job.id;confirm=$true;expected=$summary.selection_binding}
  $repeat=Post $path @{job=$job.id;confirm=$true;expected=$summary.selection_binding}
  $fresh=Read-LFAvatarJob $dir $result.job
  Check "$($case.endpoint) POST authorizes once without provider submission" ($result.stage -eq 'Authorized' -and $repeat.job -eq $result.job -and $fresh.provider_calls -eq 0 -and -not $fresh.submission_intent -and -not $fresh.video_id -and @(Get-ChildItem "$dir/approvals" -Filter '*.authorization.json').Count -eq $before+1)
 }
 $blocked=$false
 try{Invoke-RestMethod ($url+'/api/avatar-arbitrary')|Out-Null}catch{$blocked=$_.ErrorDetails.Message -match 'This action is not available in Milestone E'}
 Check 'Unknown actions remain blocked by the same Milestone E dispatcher' $blocked
 Check 'Authorization does not schedule provider work' (@(Get-LFAvatarTasks $RuntimeRoot test).Count -eq 0)
}finally{
 if($boot){Post '/api/stop' @{}|Out-Null}
 if(-not $server.WaitForExit(10000)){throw 'Fixture server failed to stop.'}
}
