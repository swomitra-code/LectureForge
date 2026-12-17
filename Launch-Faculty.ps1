# Console-hidden entry point used by the installed desktop and Start menu icons.
param([string]$Store,[switch]$Practice,[string]$StartupEvidence)
$ErrorActionPreference='Stop'
$mutex=$null;$owned=$false;$exitCode=0;$qa=$false
try{
 $isTestInstall=(Split-Path (Split-Path (Split-Path $PSScriptRoot)) -Leaf) -match '^LectureForgeFaculty-Test-'
 Import-Module (Join-Path $PSScriptRoot 'faculty\Profiles.psm1') -Force
 $Store=Get-LFFacultyStore $Store
 $qa=(Split-Path $Store -Leaf) -match '^LectureForgeFaculty-Test-'
 if($qa -ne [bool]$Practice -or ($isTestInstall -and !$qa) -or ($StartupEvidence -and !$qa)){throw 'Invalid faculty launcher mode.'}
 # Per-store single-instance guard: a second icon click cannot open another
 # onboarding editor or launch a competing Studio.
 $sha=[Security.Cryptography.SHA256]::Create()
 try{$hash=([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Store.ToLowerInvariant())))).Replace('-','').Substring(0,24)}finally{$sha.Dispose()}
 $mutex=[Threading.Mutex]::new($false,('Local\LF-Faculty-Launcher-'+$hash))
 try{$owned=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$owned=$true}
 if(!$owned){
  Add-Type -AssemblyName System.Windows.Forms
  [void][Windows.Forms.MessageBox]::Show('LectureForge is already open. Select its Instructor profiles window or the open Studio in your browser.','LectureForge','OK','Information')
  exit 0
 }
 $settings=@{Store=$Store;Practice=$Practice}
 if($StartupEvidence){$settings.StartupEvidence=$StartupEvidence}
 & (Join-Path $PSScriptRoot 'Start-Faculty.ps1') @settings
}catch{
 $exitCode=1
 if($qa -and $Practice -and $StartupEvidence){
  @{success=$false;stage='launcher';message='The installed onboarding launcher could not start.'}|ConvertTo-Json|Set-Content -LiteralPath $StartupEvidence -Encoding UTF8
 }else{
  Add-Type -AssemblyName System.Windows.Forms
  [void][Windows.Forms.MessageBox]::Show('LectureForge could not start. Re-extract the trusted release and run its installer again. If the problem continues, contact your support contact. Your lecture projects have not been changed by the launcher.','LectureForge - Startup problem','OK','Warning')
 }
}finally{if($mutex){if($owned){$mutex.ReleaseMutex()};$mutex.Dispose()}}
exit $exitCode
