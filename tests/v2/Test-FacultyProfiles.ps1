# Independent installed-package smoke on Jagatron; requires existing 8770/8871 health services.
param([Parameter(Mandatory=$true)][string]$Install,[Parameter(Mandatory=$true)][string]$Fixture,[switch]$KeepOpen)
$ErrorActionPreference='Stop'
if(!(Test-Path -LiteralPath $Fixture -PathType Leaf)){throw 'Provide a disposable PPTX fixture.'}
$Store=Join-Path $env:LOCALAPPDATA ('LectureForgeFaculty-Test-'+[guid]::NewGuid().ToString('N').Substring(0,8))
Import-Module (Join-Path $Install 'faculty\Profiles.psm1') -Force
function Assert($ok,[string]$label){if(!$ok){throw "FAIL: $label"};Write-Host "PASS: $label"}
function ExpectFail([scriptblock]$fn,[string]$match,[string]$label){$failed=$false;try{& $fn|Out-Null}catch{$failed=($_.Exception.Message+" "+$_.ErrorDetails.Message) -match $match};Assert $failed $label}
function Boot($p){Invoke-RestMethod -UseBasicParsing -Uri ("http://127.0.0.1:"+$p.port+"/api/bootstrap")}
function StopPilot($p){$s=Get-LFFacultyRunning $Store $p.id;if($s){$b=Boot $p;$null=Invoke-RestMethod -UseBasicParsing -Uri ($s.url+'api/stop') -Method Post -Headers @{'X-LF-Token'=$b.token} -ContentType 'application/json' -Body '{}';for($i=0;$i -lt 60;$i++){Start-Sleep -Milliseconds 250;if(!(Get-LFFacultyRunning $Store $p.id)){break}};Assert (!(Get-LFFacultyRunning $Store $p.id)) 'Practice studio stopped'}}
$before=Invoke-RestMethod -UseBasicParsing http://127.0.0.1:8770/api/health
$qaBefore=Invoke-RestMethod -UseBasicParsing http://127.0.0.1:8871/api/health
# Dummy credentials only. No actual provider requests.
$a=Save-LFFacultyProfile -Store $Store -Name 'Practice Instructor A' -VoiceId 'faculty_a_voice' -Mode voice -ElevenKey (ConvertTo-SecureString 'dummy-voice-A-not-a-real-key' -AsPlainText -Force)
$b=Save-LFFacultyProfile -Store $Store -Name 'Practice Instructor B' -VoiceId 'faculty_b_voice' -Mode avatar -ElevenKey (ConvertTo-SecureString 'dummy-voice-B-not-a-real-key' -AsPlainText -Force) -HeyGenKey (ConvertTo-SecureString 'dummy-avatar-B-not-a-real-key' -AsPlainText -Force)
Assert ($a.id -ne $b.id -and $a.port -ne $b.port) 'Unique profiles and local ports'
Assert ($a.eleven_configured -and !$a.heygen_configured -and $b.heygen_configured) 'Independent credential flags'
$all=Get-LFFacultyProfiles $Store|ConvertTo-Json
Assert ($all -notmatch 'dummy-|protected') 'Public profile list excludes keys and ciphertext'
foreach($p in @($a,$b)){$raw=Get-Content (Join-Path (Get-LFFacultyPath $Store $p.id) 'profile.json') -Raw;Assert ($raw -notmatch 'dummy-' -and ($raw|ConvertFrom-Json).eleven_protected.Length -gt 100) 'Credentials stored as Windows-protected ciphertext'}
ExpectFail {Start-LFFacultyProfile -Store $Store -Id $a.id -NoBrowser} 'Test stores cannot' 'Test profiles cannot start live provider generation'
try{
 $ra=Start-LFFacultyProfile -Store $Store -Id $a.id -Practice -NoBrowser
 $ba=Boot $a
 Assert ($ra.ready -and $ba.offline_qa -and $ba.profile.name -eq $a.name -and $ba.profile.mode -eq 'voice') 'Installed profile A starts in offline voice mode'
 Assert ($ba.presets[0].narration.voice_id -eq 'faculty_a_voice') 'Profile A default voice matches instructor'
 Assert (($ba|ConvertTo-Json -Depth 20) -notmatch 'dummy-') 'Bootstrap contains no credentials'
 ExpectFail {Start-LFFacultyProfile -Store $Store -Id $b.id -Practice -NoBrowser} 'Another faculty profile' 'Switch requires stopping active Studio'
 ExpectFail {Save-LFFacultyProfile -Store $Store -Id $a.id -Name 'Practice Instructor A' -VoiceId 'changed' -Mode voice} 'Stop Studio' 'Cannot change credentials/settings during active Studio'
 $headers=@{'X-LF-Token'=$ba.token}
 $file=$Fixture
 $p=(curl.exe -sS --fail -H ("X-LF-Token: "+$ba.token) -H "Content-Type: application/octet-stream" --data-binary ("@"+$file) ($ra.url+"api/new?name=Practice%20Lecture%20A&filename=Practice.pptx&preset=renewable-energy&mode=voice")|ConvertFrom-Json)
 Assert ($p.output_mode -eq 'voice' -and $p.faculty_profile -eq $a.id) 'Voice-only lecture imported into profile A'
 Assert ((Boot $a).projects.Count -eq 1) 'Profile A local library has one lecture'
 foreach($route in @('narration-generate','avatar-authorize','assembly-create')){ExpectFail {Invoke-RestMethod -UseBasicParsing -Method Post -Uri ($ra.url+'api/'+$route+'?id='+$p.id) -Headers $headers -Body '{}' -ContentType 'application/json'} 'Offline QA' ("Practice blocks "+$route)}
 StopPilot $a
 $rb=Start-LFFacultyProfile -Store $Store -Id $b.id -Practice -NoBrowser
 $bb=Boot $b
 Assert ($bb.profile.name -eq $b.name -and $bb.profile.mode -eq 'avatar'-and $bb.projects.Count -eq 0) 'Profile B starts with an empty library and own format'
 Assert ($bb.presets[0].narration.voice_id -eq 'faculty_b_voice') 'Profile B default voice matches instructor'
 ExpectFail {Invoke-RestMethod -UseBasicParsing -Uri ($rb.url+'api/project?id='+$p.id)} 'not found|not exist|Invalid|Cannot find' 'B cannot open A lecture by ID'
 StopPilot $b
 $ra=Start-LFFacultyProfile -Store $Store -Id $a.id -Practice -NoBrowser
 Assert ((Boot $a).projects[0].id -eq $p.id) 'Switching back retains A lecture'
 # Keep A practice open for independent browser/UI smoke; only test runtime.
 if(!$KeepOpen){StopPilot $a}
 Assert ((Invoke-RestMethod -UseBasicParsing http://127.0.0.1:8770/api/health).instance -eq $before.instance) 'Personal production instance untouched'
 Assert ((Invoke-RestMethod -UseBasicParsing http://127.0.0.1:8871/api/health).instance -eq $qaBefore.instance) 'Existing QA instance untouched'
}catch{Write-Host $_.ScriptStackTrace;Write-Host $_.Exception.Message;StopPilot $a;StopPilot $b;throw}





