param([string]$Version='1.0.0-rc2',[Parameter(Mandatory=$true)][string]$Package,[Parameter(Mandatory=$true)][string]$Install,[Parameter(Mandatory=$true)][string]$Fixture,[Parameter(Mandatory=$true)][string]$PreviousPackage,[string]$Evidence='C:\LF-Version1-QA')
$ErrorActionPreference='Stop'
$results=[Collections.Generic.List[object]]::new()
function Check($name,$ok){$results.Add([pscustomobject]@{name=$name;passed=[bool]$ok});if($ok){Write-Host "PASS: $name"}else{Write-Host "FAIL: $name" -ForegroundColor Red}}
function Reject($name,[scriptblock]$fn,[string]$match='.'){$failed=$false;try{& $fn|Out-Null}catch{$failed=($_.Exception.Message+' '+$_.ErrorDetails.Message) -match $match};Check $name $failed}
function Hash($p){(Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash}
$store=Join-Path $env:LOCALAPPDATA ('LectureForgeFaculty-Test-'+[guid]::NewGuid().ToString('N').Substring(0,8))
$base=Join-Path $env:LOCALAPPDATA 'Programs\LectureForgeFaculty-Test-V1'
$trial=Join-Path $Evidence ('tamper-'+[guid]::NewGuid().ToString('N').Substring(0,8));[void][IO.Directory]::CreateDirectory($trial)
$production=(Invoke-RestMethod http://127.0.0.1:8770/api/health).instance
$qa=(Invoke-RestMethod http://127.0.0.1:8871/api/health).instance
$sourceHash=Hash $Fixture
Import-Module (Join-Path $Install 'faculty\Profiles.psm1') -Force
function Profile($name,$voice,$mode='voice',$e='',$h='') {
 $args=@{Store=$store;Name=$name;VoiceId=$voice;Mode=$mode}
 if($e){$args.ElevenKey=ConvertTo-SecureString $e -AsPlainText -Force}
 if($h){$args.HeyGenKey=ConvertTo-SecureString $h -AsPlainText -Force}
 Save-LFFacultyProfile @args
}
function Stop-Practice($p){if(!$p){return};$u="http://127.0.0.1:$($p.port)/";try{$b=Invoke-RestMethod ($u+'api/bootstrap') -TimeoutSec 2;if($b.profile.practice -and $b.profile.name -eq $p.name){$null=Invoke-RestMethod ($u+'api/stop') -Method Post -Headers @{'X-LF-Token'=$b.token} -ContentType application/json -Body '{}' -TimeoutSec 5}}catch{};for($i=0;$i -lt 40;$i++){try{if(!(Get-LFFacultyRunning $store $p.id)){return}}catch{};Start-Sleep -Milliseconds 250}}
try{
 $a=Profile 'Pressure Instructor A' 'faculty_a_voice' 'voice' 'dummy-A-voice-original'
 $b=Profile 'Pressure Instructor B' 'faculty_b_voice' 'avatar' 'dummy-B-voice' 'dummy-B-avatar'
 $c=Profile 'Pressure Instructor C' 'faculty_c_voice'
 $aPath=Join-Path (Get-LFFacultyPath $store $a.id) 'profile.json';$bPath=Join-Path (Get-LFFacultyPath $store $b.id) 'profile.json';$origB=Hash $bPath
 for($i=4;$i -le 8;$i++){$null=Profile "Pressure Instructor $i" "voice_$i"}
 $all=@(Get-LFFacultyProfiles $store)
 Check 'Eight separate profiles and distinct local ports' ($all.Count -eq 8 -and @($all.port|Sort-Object -Unique).Count -eq 8)
 Check 'All ports within reserved local range' (@($all|Where-Object {$_.port -lt 8800 -or $_.port -gt 8860}).Count -eq 0)
 Reject 'Duplicate name rejected case-insensitively' {Profile 'pressure instructor a' 'voice_duplicate'} 'already exists'
 Reject 'Blank name rejected' {Profile '  ' 'voice_a'} 'profile name'
 Reject 'Invalid voice ID rejected' {Profile 'Bad voice' 'voice/../../'} 'voice ID'
 Reject 'Existing production runtime refused as profile store' {Get-LFFacultyStore (Join-Path $env:LOCALAPPDATA 'LectureForge')} 'dedicated'
 Reject 'Path traversal ID rejected' {Get-LFFacultyPath $store '../..'} 'Invalid faculty profile'
 Reject 'Test store cannot start live mode' {Start-LFFacultyProfile $store $a.id -NoBrowser} 'Test stores cannot'
 $aOld=Get-Content $aPath -Raw|ConvertFrom-Json
 $a=Save-LFFacultyProfile -Store $store -Id $a.id -Name $a.name -VoiceId $a.voice_id -Mode voice
 $aKeep=Get-Content $aPath -Raw|ConvertFrom-Json
 Check 'Blank key field preserves saved credential' ($aKeep.eleven_protected -eq $aOld.eleven_protected)
 $a=Save-LFFacultyProfile -Store $store -Id $a.id -Name $a.name -VoiceId $a.voice_id -Mode voice -ElevenKey (ConvertTo-SecureString 'dummy-A-voice-rotated' -AsPlainText -Force)
 $aRotated=Get-Content $aPath -Raw|ConvertFrom-Json
 Check 'Credential rotation changes ciphertext without affecting colleague' ($aRotated.eleven_protected -ne $aOld.eleven_protected -and (Hash $bPath) -eq $origB)
 $b=Save-LFFacultyProfile -Store $store -Id $b.id -Name $b.name -VoiceId $b.voice_id -Mode voice -ClearHeyGen
 Check 'Remove optional HeyGen does not clear ElevenLabs' (!$b.heygen_configured -and $b.eleven_configured)
 $b=Save-LFFacultyProfile -Store $store -Id $b.id -Name $b.name -VoiceId $b.voice_id -Mode avatar -HeyGenKey (ConvertTo-SecureString 'dummy-B-avatar' -AsPlainText -Force)
 $beforeProfileHash=Hash $aPath
 & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Package 'Install-Faculty.ps1') -InstallRoot $base -NoShortcut|Out-Host
 Check 'Same version reinstall is idempotent and leaves profile bytes unchanged' ($LASTEXITCODE -eq 0 -and (Hash $aPath) -eq $beforeProfileHash)
 & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PreviousPackage 'Install-Faculty.ps1') -InstallRoot $base -NoShortcut|Out-Host
 Check 'Previous release can coexist with v1; profile unchanged' ($LASTEXITCODE -eq 0 -and (Test-Path (Join-Path $base 'versions\0.1.3-pilot\Start-Faculty.ps1')) -and (Test-Path (Join-Path $Install 'Start-Faculty.ps1')) -and (Hash $aPath) -eq $beforeProfileHash)
 foreach($kind in 'modified','missing','unlisted','empty-manifest'){
  $copy=Join-Path $trial $kind;Copy-Item $Package $copy -Recurse
  switch($kind){
   'modified'{Add-Content (Join-Path $copy 'payload\studio\web\faculty.js') '// tamper'}
   'missing'{Remove-Item -LiteralPath (Join-Path $copy 'payload\Start-Faculty.ps1')}
   'unlisted'{Set-Content (Join-Path $copy 'payload\unlisted.txt') 'test'}
   'empty-manifest'{Get-ChildItem (Join-Path $copy 'payload')|Remove-Item -Recurse -Force;@{schema='lectureforge-faculty-release-1';version=$Version;files=@()}|ConvertTo-Json|Set-Content (Join-Path $copy 'release.json')}
  }
  # Test isolated roots only. No shortcut or live credentials.
  $testInstall=Join-Path $env:LOCALAPPDATA ('Programs\LectureForgeFaculty-Test-'+$kind)
  $priorError=$ErrorActionPreference;$ErrorActionPreference='Continue';try{$out=& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $copy 'Install-Faculty.ps1') -InstallRoot $testInstall -NoShortcut 2>&1}finally{$ErrorActionPreference=$priorError}
  Check ("Installer rejects "+$kind) ($LASTEXITCODE -ne 0 -and !(Test-Path (Join-Path $testInstall "versions\$Version\Start-Faculty.ps1")))
 }
 $ra=Start-LFFacultyProfile $store $a.id -Practice -NoBrowser
 $boot=Invoke-RestMethod ($ra.url+'api/bootstrap')
 $token=$boot.token
 $ra2=Start-LFFacultyProfile $store $a.id -Practice -NoBrowser
 Check 'Starting same active profile reuses instance' ($ra.instance -eq $ra2.instance)
 $m0=(curl.exe -sS -X POST -H 'Content-Type: application/octet-stream' --data-binary 'bad' ($ra.url+'api/new?name=Bad&filename=Bad.pptx')|ConvertFrom-Json);Check 'Missing session token rejected' ($m0.error -match 'Invalid session token')
 $m1=(curl.exe -sS -X POST -H ('X-LF-Token: '+$token) -H 'Origin: https://example.invalid' -H 'Content-Type: application/octet-stream' --data-binary 'bad' ($ra.url+'api/new?name=Bad&filename=Bad.pptx')|ConvertFrom-Json);Check 'Cross-origin mutation rejected even with token' ($m1.error -match 'Invalid origin')
 Reject 'Malformed PowerPoint rejected' {Invoke-RestMethod ($ra.url+'api/new?name=Bad&filename=Bad.pptx') -Method Post -Headers @{'X-LF-Token'=$token} -ContentType application/octet-stream -Body ([byte[]]@(1,2))} '.'
 Check 'Bad upload does not leave a visible project' (@((Invoke-RestMethod ($ra.url+'api/bootstrap')).projects).Count -eq 0)
 $p=(curl.exe -sS --fail -H ("X-LF-Token: "+$token) -H 'Content-Type: application/octet-stream' --data-binary ("@"+$Fixture) ($ra.url+'api/new?name=Pressure%20Lecture&filename=Source.pptx&preset=renewable-energy&mode=voice')|ConvertFrom-Json)
 Check 'Valid deck works after rejected upload' ($p.id -and $p.faculty_profile -eq $a.id)
 Stop-Practice $a
 $ra=Start-LFFacultyProfile $store $a.id -Practice -NoBrowser
 $next=Invoke-RestMethod ($ra.url+'api/bootstrap')
 Check 'Restart creates a fresh operation token but retains project' ($next.token -ne $token -and $next.projects[0].id -eq $p.id)
 $m2=(curl.exe -sS -X POST -H ('X-LF-Token: '+$token) -H 'Content-Type: application/json' --data '{}' ($ra.url+'api/save?id=invalid')|ConvertFrom-Json);Check 'Stale token cannot mutate after restart' ($m2.error -match 'Invalid session token')
 Stop-Practice $a
 # Test real connection-validation routine with a module-local transport double. No networks, no provider credentials.
 $m=Get-Module Profiles
 & $m {
  $script:mockCalls=[Collections.Generic.List[object]]::new();$script:mockStatus=0;$script:badHeygen=$false
  function script:Invoke-RestMethod {
   param($Method,$Uri,$Headers,[switch]$UseBasicParsing,$TimeoutSec)
   $script:mockCalls.Add(@{method=$Method;uri=[string]$Uri;headers=$Headers})
   if($script:mockStatus){$e=[Exception]::new('Injected failure; no real provider');$e|Add-Member NoteProperty Response ([pscustomobject]@{StatusCode=$script:mockStatus});throw $e}
   if($Uri -like 'https://api.elevenlabs.io/*'){return [pscustomobject]@{voice_id=([string]$Uri).Split('/')[-1]}}
   if($Uri -like 'https://api.heygen.com/*'){if($script:badHeygen){return [pscustomobject]@{error='denied';code=400}};return [pscustomobject]@{data=@()}}
   throw 'Unexpected mocked URI'
  }
 }
 $none=Test-LFFacultyConnections $store $c.id
 Check 'No credentials configured: no outbound request attempted' (!$none.eleven_ok -and !$none.heygen_ok -and (& $m {$script:mockCalls.Count}) -eq 0)
 $good=Test-LFFacultyConnections $store $a.id
 Check 'Voice-only validation uses only selected rotated ElevenLabs key and GET' ($good.eleven_ok -and !$good.heygen_ok -and (& $m {$script:mockCalls.Count -eq 1 -and $script:mockCalls[0].method -eq 'Get' -and $script:mockCalls[0].headers['xi-api-key'] -eq 'dummy-A-voice-rotated'}))
 $good2=Test-LFFacultyConnections $store $b.id
 Check 'Avatar profile connection test sends its own two keys (mock GET only)' ($good2.eleven_ok -and $good2.heygen_ok -and (& $m {$script:mockCalls.Count -eq 3 -and $script:mockCalls[1].headers['xi-api-key'] -eq 'dummy-B-voice' -and $script:mockCalls[2].headers['x-api-key'] -eq 'dummy-B-avatar'}))
 foreach($case in @(@(401,'Authentication'),@(403,'Permission'),@(404,'not found'),@(402,'credits'),@(429,'Rate limit'),@(503,'temporarily unavailable'))){
  & $m {param($status) $script:mockStatus=$status} $case[0]
  $result=Test-LFFacultyConnections $store $b.id
  Check ("Provider error "+$case[0]+" gives actionable safe guidance") (!$result.eleven_ok -and !$result.heygen_ok -and $result.eleven -match $case[1] -and $result.heygen -match $case[1] -and ($result|ConvertTo-Json) -notmatch 'dummy-|Injected failure')
 }
 & $m {$script:mockStatus=0;$script:badHeygen=$true}
 $bad=Test-LFFacultyConnections $store $b.id
 Check 'Malformed successful HTTP response does not falsely indicate HeyGen connection' (!$bad.heygen_ok)
 Check 'No mutated original fixture on disk' ((Hash $Fixture) -eq $sourceHash)
 Check 'Production and existing QA instance IDs unchanged' ((Invoke-RestMethod http://127.0.0.1:8770/api/health).instance -eq $production -and (Invoke-RestMethod http://127.0.0.1:8871/api/health).instance -eq $qa)
}finally{
 # Remove the transport mock before stopping only test profiles.
 if($m){& $m {Remove-Item Function:script:Invoke-RestMethod -ErrorAction SilentlyContinue}}
 if($a){Stop-Practice $a}
 $file=Join-Path $Evidence ("pressure-$Version-"+(Get-Date -Format 'yyyyMMdd-HHmmss')+'.json')
 $results|ConvertTo-Json|Set-Content $file -Encoding UTF8
 Write-Host "RESULT $file : $(@($results|Where-Object passed).Count) pass; $(@($results|Where-Object {!$_.passed}).Count) fail"
}
if(@($results|Where-Object {!$_.passed}).Count){exit 1}


