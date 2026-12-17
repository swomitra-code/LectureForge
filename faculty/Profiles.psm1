Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot '../studio/Production.psm1')
function Get-LFFacultyStore([string]$Store){
 if(!$Store){$Store=Join-Path $env:LOCALAPPDATA 'LectureForgeFaculty'}
 $path=[IO.Path]::GetFullPath($Store).TrimEnd('\')
 if((Split-Path $path) -ne [IO.Path]::GetFullPath($env:LOCALAPPDATA).TrimEnd('\') -or (Split-Path $path -Leaf) -notmatch '^LectureForgeFaculty(?:-Test-[a-zA-Z0-9-]{1,20})?$'){throw 'Choose the dedicated LectureForge Faculty profile store. The existing Studio is not a faculty profile.'}
 $path
}
function Get-LFFacultyPath([string]$Store,[string]$Id){
 if($Id -notmatch '^[a-f0-9]{12}$'){throw 'Invalid faculty profile.'}
 Join-Path (Join-Path (Get-LFFacultyStore $Store) 'Profiles') $Id
}
function Read-LFFacultyProfile([string]$Store,[string]$Id){
 $path=Join-Path (Get-LFFacultyPath $Store $Id) 'profile.json'
 if(!(Test-Path -LiteralPath $path)){throw 'Profile not found.'}
 $p=Read-LFSharedJson $path
 if($p.schema -ne 'lectureforge-faculty-1' -or $p.id -ne $Id -or $p.port -lt 8800 -or $p.port -gt 8860){throw 'Invalid faculty profile configuration.'}
 $p
}
function Get-LFFacultyProfiles([string]$Store){
 $dir=Join-Path (Get-LFFacultyStore $Store) 'Profiles'
 if(Test-Path -LiteralPath $dir){foreach($d in Get-ChildItem -LiteralPath $dir -Directory){
  if($d.Name -notmatch '^[a-f0-9]{12}$' -or !(Test-Path (Join-Path $d.FullName 'profile.json'))){continue}
  $p=Read-LFFacultyProfile $Store $d.Name
  [pscustomobject]@{id=$p.id;name=$p.name;voice_id=$p.voice_id;mode=$p.mode;port=$p.port;eleven_configured=[bool]$p.eleven_protected;heygen_configured=[bool]$p.heygen_protected}
 }}
}
function Get-LFFacultyRunning([string]$Store,[string]$Id){
 $rt=Join-Path (Get-LFFacultyPath $Store $Id) 'Studio\runtime.json'
 if(!(Test-Path -LiteralPath $rt)){return $null}
 $state=Read-LFSharedJson $rt
 if($state.status -ne 'running'){
  # Stop acknowledgement can precede a worker's final exit. Never rotate credentials or switch while that worker still owns the profile.
  $worker=Get-CimInstance Win32_Process -Filter ('ProcessId='+[int]$state.worker_pid) -ErrorAction SilentlyContinue
  if($worker -and $worker.CommandLine -like ('*'+$state.instance+'*') -and $worker.CommandLine -like ('*'+(Get-LFFacultyPath $Store $Id)+'*')){throw 'This faculty worker is still stopping. Wait before switching, editing or updating.'}
  return $null
 }
 $p=Read-LFFacultyProfile $Store $Id
 if($state.url -ne "http://127.0.0.1:$($p.port)/"){throw 'Profile runtime does not match its configured port. Contact support.'}
 try{$h=Invoke-RestMethod -UseBasicParsing -Uri ($state.url+'api/health') -TimeoutSec 2
 if($h.instance -eq $state.instance){return [pscustomobject]@{url=$state.url;worker=$h.worker;instance=$h.instance;revision=$h.backend_revision;ready=$h.ready}}}catch{}
 if((Get-Process -Id $state.server_pid -ErrorAction SilentlyContinue) -or (Get-Process -Id $state.worker_pid -ErrorAction SilentlyContinue)){throw 'A profile may still be active. Check Studio before switching or editing.'}
 $null
}
function Invoke-LFFacultyStoreLock([string]$Store,[scriptblock]$Action){
 $root=Get-LFFacultyStore $Store;$sha=[Security.Cryptography.SHA256]::Create()
 try{$lockHash=([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($root.ToLowerInvariant())))).Replace('-','').Substring(0,24)}finally{$sha.Dispose()}
 $m=[Threading.Mutex]::new($false,'Local\LF-Faculty-'+$lockHash);$held=$false
 try{try{$held=$m.WaitOne(10000)}catch [Threading.AbandonedMutexException]{$held=$true};if(!$held){throw 'Another profile manager is busy.'}; & $Action}finally{if($held){$m.ReleaseMutex()};$m.Dispose()}
}
function Save-LFFacultyProfile([string]$Store,[string]$Id,[string]$Name,[string]$VoiceId,[ValidateSet('voice','avatar')][string]$Mode='voice',[Security.SecureString]$ElevenKey,[Security.SecureString]$HeyGenKey,[switch]$ClearHeyGen,[switch]$ClearEleven){
 $root=Get-LFFacultyStore $Store
 $Name=$Name.Trim();$VoiceId=$VoiceId.Trim()
 if(!$Name -or $Name.Length -gt 80 -or $Name -match '[\x00-\x1f]'){throw 'Enter an instructor profile name (1-80 characters).'}
 if($VoiceId -and $VoiceId -notmatch '^[A-Za-z0-9_-]{1,128}$'){throw 'Enter a valid ElevenLabs voice ID, not a voice name.'}
 Invoke-LFFacultyStoreLock $root {
  $profiles=@(Get-LFFacultyProfiles $root)
  if(@($profiles|Where-Object {$_.name -eq $Name -and $_.id -ne $Id}).Count){throw 'That instructor profile name already exists.'}
  if($Id){$old=Read-LFFacultyProfile $root $Id;if(Get-LFFacultyRunning $root $Id){throw 'Save your lecture and Stop Studio before editing this profile.'};$port=$old.port;$el=$old.eleven_protected;$hg=$old.heygen_protected}else{
   $Id=[guid]::NewGuid().ToString('N').Substring(0,12);$el='';$hg='';$port=0
   for($i=8800;$i -le 8860;$i++){if($i -notin @($profiles|ForEach-Object port)){$probe=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,$i);try{$probe.Start();$port=$i;break}catch{}finally{$probe.Stop()}}}
   if(!$port){throw 'No profile ports are available. Close another local service.'}
  }
  if($ClearEleven){$el=''}elseif($ElevenKey -and $ElevenKey.Length){$el=ConvertFrom-SecureString $ElevenKey}
  if($ClearHeyGen){$hg=''}elseif($HeyGenKey -and $HeyGenKey.Length){$hg=ConvertFrom-SecureString $HeyGenKey}
  $p=[ordered]@{schema='lectureforge-faculty-1';id=$Id;name=$Name;voice_id=$VoiceId;mode=$Mode;port=$port;eleven_protected=$el;heygen_protected=$hg}
  $dir=Get-LFFacultyPath $root $Id;[void][IO.Directory]::CreateDirectory($dir);Write-LFJson (Join-Path $dir 'profile.json') $p
  Get-LFFacultyProfiles $root|Where-Object id -eq $Id
 }
}
function Get-LFFacultyPlain([string]$Protected){
 if(!$Protected){return ''}
 try{$secure=ConvertTo-SecureString $Protected;$ptr=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
 try{[Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)}finally{[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr);$secure.Dispose()}}catch{throw 'Saved credential cannot be decrypted by this Windows user. Re-enter it in the profile manager.'}
}
function Get-LFFacultyConnectionIssue($ErrorRecord){
 $status=0;try{$status=[int]$ErrorRecord.Exception.Response.StatusCode}catch{}
 switch($status){401{'Authentication failed. Check or replace the API key.'};403{'Permission denied. Check API key scopes and voice/avatar access.'};404{'Voice or resource not found. Check the selected ID.'};402{'Account requires API credits. Check the provider dashboard.'};429{'Rate limit reached. Wait and try again.'};default{if($status -ge 500){'Provider temporarily unavailable. Try again later.'}else{'Could not reach provider. Check internet access, key permissions, and provider status.'}}}
}
function Test-LFFacultyConnections([string]$Store,[string]$Id){
 $p=Read-LFFacultyProfile $Store $Id;$el=Get-LFFacultyPlain $p.eleven_protected;$hg=Get-LFFacultyPlain $p.heygen_protected
 $result=[ordered]@{eleven='Not configured. Add a key and voice ID.';heygen='Optional - not configured.';eleven_ok=$false;heygen_ok=$false}
 if($el -and $p.voice_id){try{$r=Invoke-RestMethod -Method Get -Uri ('https://api.elevenlabs.io/v1/voices/'+[uri]::EscapeDataString($p.voice_id)) -Headers @{'xi-api-key'=$el} -UseBasicParsing -TimeoutSec 15;if($r.voice_id -ne $p.voice_id){throw 'Voice ID did not match.'};$result.eleven='Connected. Voice metadata accessible; no narration generated.';$result.eleven_ok=$true}catch{$result.eleven=Get-LFFacultyConnectionIssue $_}}
 if($hg){try{$r=Invoke-RestMethod -Method Get -Uri 'https://api.heygen.com/v3/avatars/looks?ownership=private&limit=1' -Headers @{'x-api-key'=$hg} -UseBasicParsing -TimeoutSec 15
  if($r -and $r.PSObject.Properties['data'] -and $r.data -is [array] -and !($r.PSObject.Properties['error'] -and $r.error)){$result.heygen='Connected. Avatar metadata accessible; no video generated.';$result.heygen_ok=$true}else{$result.heygen='HeyGen response could not be verified. Check your key and account; contact support if this persists.'}
 }catch{$result.heygen=Get-LFFacultyConnectionIssue $_}}
 [pscustomobject]$result
}
function Start-LFFacultyProfile([string]$Store,[string]$Id,[switch]$Practice,[switch]$NoBrowser){
 $store=Get-LFFacultyStore $Store
 if($Practice -and (Split-Path $store -Leaf) -notmatch '^LectureForgeFaculty-Test-'){throw 'Practice launch is reserved for a disposable test store.'}
 if(!$Practice -and (Split-Path $store -Leaf) -match '^LectureForgeFaculty-Test-'){throw 'Test stores cannot run provider generation.'}
 Invoke-LFFacultyStoreLock $store {
  $p=Read-LFFacultyProfile $store $Id
  foreach($other in @(Get-LFFacultyProfiles $store)){if($other.id -ne $Id -and (Get-LFFacultyRunning $store $other.id)){throw "Another faculty profile ($($other.name)) is open. Save your work and use Stop Studio before switching."}}
  $running=Get-LFFacultyRunning $store $Id
  if($running){if(!$running.ready){throw 'This profile is starting or unavailable. Wait and try again.'};if(!$NoBrowser){Start-Process $running.url};return $running}
  $root=Join-Path (Get-LFFacultyPath $store $Id) 'Studio'
  if($root.Length -gt 100){throw 'Profile runtime is too long. Contact support.'}
  $el=if($Practice){''}else{Get-LFFacultyPlain $p.eleven_protected};$hg=if($Practice){''}else{Get-LFFacultyPlain $p.heygen_protected}
  if(!$Practice -and (!$el -or !$p.voice_id)){throw 'Add an ElevenLabs API key and voice ID before opening the Studio.'}
  if(!$Practice -and $p.mode -eq 'avatar' -and !$hg){throw 'Add a HeyGen API key for Avatar + narration, or choose Voice-only.'}
  [void][IO.Directory]::CreateDirectory($root)
  Write-LFJson (Join-Path $root 'faculty-profile.json') @{schema='lectureforge-faculty-runtime-1';id=$Id;name=$p.name;voice_id=if($p.voice_id){$p.voice_id}else{'configure_voice'};mode=$p.mode;has_eleven=[bool]$el;has_heygen=[bool]$hg;practice=[bool]$Practice}
  $vars=@('ELEVENLABS_API_KEY','HEYGEN_API_KEY','LF_FACULTY_PROFILE_ID','LF_FACULTY_VOICE_ID','LF_FACULTY_DEFAULT_MODE');$previous=@{};foreach($v in $vars){$previous[$v]=[Environment]::GetEnvironmentVariable($v,'Process');[Environment]::SetEnvironmentVariable($v,$null,'Process')}
  try{
   [Environment]::SetEnvironmentVariable('ELEVENLABS_API_KEY',$el,'Process');[Environment]::SetEnvironmentVariable('HEYGEN_API_KEY',$hg,'Process')
   $env:LF_FACULTY_PROFILE_ID=$Id;$env:LF_FACULTY_VOICE_ID=if($p.voice_id){$p.voice_id}else{'configure_voice'};$env:LF_FACULTY_DEFAULT_MODE=$p.mode
   $launcher=Join-Path $PSScriptRoot '../Start-LectureForge.ps1'
   $arguments=@('-NoProfile','-ExecutionPolicy','Bypass','-File',$launcher,'-RuntimeRoot',$root,'-Port',[string]$p.port,'-FacultyProfile','-NoBrowser')
   if($Practice){$arguments+='-FacultyPractice'}
   $cmd=($arguments|ForEach-Object {if($_ -match '\s'){ '"'+$_+'"' }else{$_}}) -join ' '
   $proc=Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList $cmd -WindowStyle Hidden -PassThru
   if(!$proc.WaitForExit(35000)){throw 'Studio launch timed out. Wait before retrying and check the active profile.'}
   if($proc.ExitCode -ne 0){throw 'Studio could not start. Check PowerPoint, FFmpeg, provider settings, and local port availability.'}
  }finally{foreach($v in $vars){[Environment]::SetEnvironmentVariable($v,$previous[$v],'Process')}}
  $state=Get-LFFacultyRunning $store $Id;if(!$state -or !$state.ready){throw 'Studio did not report ready. Open support and try again.'}
  if(!$NoBrowser){Start-Process $state.url}
  $state
 }
}
Export-ModuleMember -Function Get-LFFacultyStore,Get-LFFacultyPath,Get-LFFacultyProfiles,Get-LFFacultyRunning,Save-LFFacultyProfile,Test-LFFacultyConnections,Start-LFFacultyProfile
