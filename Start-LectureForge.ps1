param([string]$RuntimeRoot=(Join-Path $env:LOCALAPPDATA 'LectureForge'),[ValidateRange(1024,65535)][int]$Port=8770,[switch]$NoBrowser,[switch]$OfflineQA,[switch]$FacultyProfile,[switch]$FacultyPractice)
$ErrorActionPreference='Stop'
if(!$FacultyProfile -and $PSScriptRoot -like (Join-Path $env:LOCALAPPDATA 'Programs\LectureForgeFaculty*')){throw 'Open LectureForge Faculty instead of starting Studio directly.'}
. (Join-Path $PSScriptRoot 'studio/RuntimeVersion.ps1')
$backendRevision=Get-LFStudioRevision
Import-Module (Join-Path $PSScriptRoot 'studio/Production.psm1') -Force
$qaRoot=Join-Path $env:LOCALAPPDATA 'LectureForge-UI-QA'
if($OfflineQA){
 if($PSBoundParameters.ContainsKey('RuntimeRoot') -and [IO.Path]::GetFullPath($RuntimeRoot) -ne [IO.Path]::GetFullPath($qaRoot)){throw 'Offline QA uses its dedicated runtime only.'}
 if($PSBoundParameters.ContainsKey('Port') -and $Port -ne 8871){throw 'Offline QA uses port 8871 only.'}
 $RuntimeRoot=$qaRoot;$Port=8871;Remove-Item Env:ELEVENLABS_API_KEY,Env:HEYGEN_API_KEY -ErrorAction SilentlyContinue
}
$root=Get-LFRoot $RuntimeRoot
if($FacultyProfile){
 if($OfflineQA -or $Port -lt 8800 -or $Port -gt 8860){throw 'Invalid faculty profile launch.'}
 $profileRoot=Split-Path (Split-Path (Split-Path $root))
 if((Split-Path $profileRoot) -ne $env:LOCALAPPDATA -or (Split-Path $profileRoot -Leaf) -notmatch '^LectureForgeFaculty(?:-Test-[a-zA-Z0-9-]{1,20})?$' -or (Split-Path $root -Leaf) -ne 'Studio' -or (Split-Path (Split-Path $root) -Leaf) -notmatch '^[a-f0-9]{12}$' -or !(Test-Path (Join-Path $root 'faculty-profile.json'))){throw 'Use the dedicated faculty launcher.'}
 $faculty=Read-LFSharedJson (Join-Path $root 'faculty-profile.json');if($faculty.id -ne $env:LF_FACULTY_PROFILE_ID -or [bool]$faculty.practice -ne [bool]$FacultyPractice){throw 'Faculty launch identity mismatch.'}
 if($FacultyPractice -and (Split-Path $profileRoot -Leaf) -notmatch '^LectureForgeFaculty-Test-'){throw 'Practice requires a test store.'}
 if(!$FacultyPractice -and (Split-Path $profileRoot -Leaf) -match '^LectureForgeFaculty-Test-'){throw 'Test stores cannot generate.'}
 if($FacultyPractice){Remove-Item Env:ELEVENLABS_API_KEY,Env:HEYGEN_API_KEY -ErrorAction SilentlyContinue;Write-LFJson (Join-Path $root 'offline-qa.json') @{offline=$true};Write-LFJson (Join-Path $root 'avatar-policy.json') @{provider_calls_enabled=$false;max_concurrent_videos=1}}
}elseif($FacultyPractice -or (Test-Path (Join-Path $root 'faculty-profile.json'))){throw 'Use the faculty profile launcher.'}
$qaMarker=Join-Path $root 'offline-qa.json'
if(-not $OfflineQA -and -not $FacultyPractice -and (([IO.Path]::GetFullPath($root) -eq [IO.Path]::GetFullPath($qaRoot)) -or (Test-Path $qaMarker))){throw 'Use -OfflineQA for this dedicated QA runtime.'}
# Loopback control traffic must not use a machine-configured outbound proxy.
[Net.WebRequest]::DefaultWebProxy=$null
function Check($Condition,[string]$Label){if(-not $Condition){throw "$Label unavailable. Correct the prerequisite and run Start-LectureForge.ps1 again."};Write-Host ([char]0x2713+' '+$Label) -ForegroundColor Green}
try{
 if($FacultyPractice){Write-Host 'Faculty practice: provider generation and assembly disabled'}elseif($OfflineQA){Write-Host 'Offline QA: provider generation and assembly disabled';[void][IO.Directory]::CreateDirectory($root);Write-LFJson $qaMarker @{offline=$true};Write-LFJson (Join-Path $root 'avatar-policy.json') @{provider_calls_enabled=$false;max_concurrent_videos=1}}else{
 Check (-not [string]::IsNullOrWhiteSpace($env:ELEVENLABS_API_KEY)) 'ElevenLabs API key found'
 if(-not $FacultyProfile -or $faculty.mode -eq 'avatar'){Check (-not [string]::IsNullOrWhiteSpace($env:HEYGEN_API_KEY)) 'HeyGen API key found'}else{Write-Host 'HeyGen optional for voice-only'}}
 Check ($null -ne [Type]::GetTypeFromProgID('PowerPoint.Application')) 'PowerPoint found'
 Check ($null -ne (Get-Command ffmpeg -ErrorAction SilentlyContinue) -and $null -ne (Get-Command ffprobe -ErrorAction SilentlyContinue)) 'FFmpeg found'
 [void][IO.Directory]::CreateDirectory((Join-Path $root 'Projects'))
 $hash=[Security.Cryptography.SHA256]::Create();try{$name=([BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($root)))).Replace('-','').Substring(0,16)}finally{$hash.Dispose()}
 $mutex=[Threading.Mutex]::new($false,"Local\LectureForge-$name")
 if(-not $mutex.WaitOne(10000)){throw 'Another LectureForge launcher is starting.'}
 try{
  $running=$false;$runtime=Join-Path $root 'runtime.json'
  if(Test-Path $runtime){
   $old=Read-LFSharedJson $runtime
   if($old.status -eq 'running'){
    try{$health=Invoke-RestMethod -UseBasicParsing -Uri ($old.url+'api/health') -TimeoutSec 2;$running=Test-LFStudioRuntime $health $old.instance $backendRevision}catch{}
    if($running){$url=$old.url}else{
     # Signal only the old instance; never terminate unrelated/user-owned processes.
     [IO.File]::WriteAllText((Join-Path $root ($old.instance+'.stop')),'stop')
     for($i=0;$i -lt 60;$i++){
      if(-not (Get-Process -Id $old.server_pid -ErrorAction SilentlyContinue) -and -not (Get-Process -Id $old.worker_pid -ErrorAction SilentlyContinue)){break}
      Start-Sleep -Milliseconds 250
     }
     if((Get-Process -Id $old.server_pid -ErrorAction SilentlyContinue) -or (Get-Process -Id $old.worker_pid -ErrorAction SilentlyContinue)){throw 'Previous LectureForge instance is still stopping. Wait and reopen Development.'}
    }
   }
  }
  if(-not $running){
   $probe=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,$Port);try{$probe.Start()}finally{$probe.Stop()}
   $instance=[guid]::NewGuid().ToString('N').Substring(0,12)
   $exe=Join-Path $PSHOME 'powershell.exe'
   $common='-NoProfile -ExecutionPolicy Bypass -File '
   $worker=Start-Process $exe -WindowStyle Hidden -PassThru -RedirectStandardError (Join-Path $root "$instance.worker-error.log") -RedirectStandardOutput (Join-Path $root "$instance.worker.log") -ArgumentList ($common+'"'+(Join-Path $PSScriptRoot 'studio/Worker.ps1')+'" -RuntimeRoot "'+$root+'" -Instance '+$instance)
   $server=Start-Process $exe -WindowStyle Hidden -PassThru -RedirectStandardError (Join-Path $root "$instance.server-error.log") -RedirectStandardOutput (Join-Path $root "$instance.server.log") -ArgumentList ($common+'"'+(Join-Path $PSScriptRoot 'studio/Server.ps1')+'" -RuntimeRoot "'+$root+'" -Instance '+$instance+' -Port '+$Port+' -WorkerPid '+$worker.Id)
   $url="http://127.0.0.1:$Port/";$ready=$false
   for($i=0;$i -lt 40;$i++){
    Start-Sleep -Milliseconds 250
    try{$health=Invoke-RestMethod -UseBasicParsing -Uri ($url+'api/health') -TimeoutSec 1;if(Test-LFStudioRuntime $health $instance $backendRevision){$ready=$true;break}}catch{}
    if($server.HasExited){break}
   }
   if(-not $ready){[IO.File]::WriteAllText((Join-Path $root "$instance.stop"),'stop');throw 'LectureForge could not start. Check the runtime folder and port availability.'}
  }
  if(-not $NoBrowser){Start-Process $url}
  Write-Host ([char]0x2713+' LectureForge ready') -ForegroundColor Green
 }finally{$mutex.ReleaseMutex();$mutex.Dispose()}
}catch{Write-Host $_.Exception.Message -ForegroundColor Red;exit 1}
