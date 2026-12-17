# LectureForge 1.0 local-machine readiness. No provider calls, no credentials,
# no software installation, no Office automation. Thresholds are provisional.
Set-StrictMode -Version Latest

function Test-LFMediaUtility([string]$Name){
 try{
  $cmd=Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
  if(!$cmd){return 'missing'}
  $p=New-Object Diagnostics.Process
  try{
   $p.StartInfo.FileName=$cmd.Source;$p.StartInfo.Arguments='-version'
   $p.StartInfo.UseShellExecute=$false;$p.StartInfo.CreateNoWindow=$true
   $p.StartInfo.RedirectStandardOutput=$true;$p.StartInfo.RedirectStandardError=$true
   if(!$p.Start()){return 'failed'}
   $out=$p.StandardOutput.ReadToEndAsync();$err=$p.StandardError.ReadToEndAsync()
   if(!$p.WaitForExit(5000)){try{$p.Kill()}catch{};return 'failed'}
   if($p.ExitCode -ne 0 -or $out.Result -notmatch ('(?im)^'+[regex]::Escape($Name)+' version\b')){return 'failed'}
   return 'ready'
  }finally{$p.Dispose()}
 }catch{return 'unknown'}
}
function Get-LFReadinessFacts([string]$WorkspaceRoot){
 if(!$WorkspaceRoot){$WorkspaceRoot=Join-Path $env:LOCALAPPDATA 'LectureForgeFaculty'}
 $facts=[ordered]@{windows_build=$null;architecture=$null;memory_gib=$null;cpu_cores=$null;free_gib=$null;powerpoint=$null;ffmpeg='unknown';ffprobe='unknown';browser=$null;network=$null}
 try{$facts.windows_build=[int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -Name CurrentBuildNumber -ErrorAction Stop).CurrentBuildNumber}catch{}
 try{
  $cpu=@(Get-CimInstance Win32_Processor -OperationTimeoutSec 4 -ErrorAction Stop)
  $cores=($cpu|Measure-Object -Property NumberOfCores -Sum).Sum
  if($cores -gt 0){$facts.cpu_cores=[int]$cores}
  if($cpu.Count){$facts.architecture=switch([int]$cpu[0].Architecture){9{'x64'}12{'ARM64'}0{'x86'}default{'other'}}}
 }catch{}
 if(!$facts.architecture){try{$a=if($env:PROCESSOR_ARCHITEW6432){$env:PROCESSOR_ARCHITEW6432}else{$env:PROCESSOR_ARCHITECTURE};if($a){$facts.architecture=switch($a){'AMD64'{'x64'}'ARM64'{'ARM64'}'x86'{'x86'}default{'other'}}}}catch{}}
 try{$m=(Get-CimInstance Win32_ComputerSystem -OperationTimeoutSec 4 -ErrorAction Stop).TotalPhysicalMemory;if($m -gt 0){$facts.memory_gib=[math]::Round(([double]$m/1GB),2)}}catch{}
 try{$drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot([IO.Path]::GetFullPath($WorkspaceRoot)));if($drive.IsReady){$facts.free_gib=[math]::Round(([double]$drive.AvailableFreeSpace/1GB),2)}}catch{}
 try{$facts.powerpoint=$null -ne [Type]::GetTypeFromProgID('PowerPoint.Application')}catch{}
 $facts.ffmpeg=Test-LFMediaUtility 'ffmpeg';$facts.ffprobe=Test-LFMediaUtility 'ffprobe'
 try{
  $browserPaths=@()
  foreach($directory in @($env:ProgramFiles,[Environment]::GetEnvironmentVariable('ProgramFiles(x86)'),$env:LOCALAPPDATA)){
   if($directory){$browserPaths+= (Join-Path $directory 'Microsoft\Edge\Application\msedge.exe');$browserPaths+=(Join-Path $directory 'Google\Chrome\Application\chrome.exe')}
  }
  $facts.browser=(@($browserPaths|Where-Object {Test-Path -LiteralPath $_ -PathType Leaf}).Count -gt 0)
 }catch{}
 try{$facts.network=[Net.NetworkInformation.NetworkInterface]::GetIsNetworkAvailable()}catch{}
 [pscustomobject]$facts
}
function Get-LFReadinessAssessment($Facts){
 # Pure decision function for independent tests. Unknown readings are not
 # fabricated and are never mistaken for a pass.
 $rows=[Collections.Generic.List[object]]::new()
 function Row([string]$name,[string]$status,[string]$detail){
  $rows.Add([pscustomobject]@{check=$name;status=$status;detail=$detail})
 }
 if($null -eq $Facts.powerpoint){Row 'Desktop PowerPoint' 'Unknown' 'Could not verify desktop PowerPoint registration. Recheck or ask IT.'}
 elseif($Facts.powerpoint){Row 'Desktop PowerPoint' 'Ready' 'Desktop PowerPoint is registered. Open it once and confirm your license before production.'}
 else{Row 'Desktop PowerPoint' 'Blocked' 'Install and activate desktop Microsoft PowerPoint. PowerPoint for the web is not sufficient.'}
 foreach($tool in 'ffmpeg','ffprobe'){
  $v=$Facts.$tool
  switch($v){
   'ready'{Row $tool 'Ready' 'Installed, available on PATH and responds to the version check.'}
   'missing'{Row $tool 'Blocked' 'Install FFmpeg (including ffprobe), add its bin folder to PATH, then reopen LectureForge.'}
   'failed'{Row $tool 'Blocked' 'Utility failed its version check or timed out. Repair FFmpeg, check PATH, then reopen LectureForge.'}
   default{Row $tool 'Unknown' 'Could not verify the utility. Recheck; ask IT if it remains unavailable.'}
  }
 }
 if($null -eq $Facts.free_gib){Row 'Workspace storage' 'Unknown' 'Could not measure free space on the local lecture workspace volume. Check available storage in Windows.'}
 elseif($Facts.free_gib -lt 2){Row 'Workspace storage' 'Blocked' ("{0:N1} GB free. Free at least 2 GB before opening Studio; aim for 20 GB or more." -f $Facts.free_gib)}
 elseif($Facts.free_gib -lt 20){Row 'Workspace storage' 'Advisory' ("{0:N1} GB free. Aim for at least 20 GB; 50-100 GB is recommended for a lecture library." -f $Facts.free_gib)}
 else{Row 'Workspace storage' 'Ready' ("{0:N1} GB free on the local workspace volume. Check your separate output folder if applicable." -f $Facts.free_gib)}
 if($null -eq $Facts.windows_build -or !$Facts.architecture){Row 'Windows compatibility' 'Unknown' 'Could not verify Windows version or architecture. Windows 11 x64 is the tested target.'}
 elseif($Facts.windows_build -lt 22000 -or $Facts.architecture -ne 'x64'){Row 'Windows compatibility' 'Advisory' ("Windows build {0}, {1}. Only Windows 11 x64 is the tested target; older Windows and ARM are not validated." -f $Facts.windows_build,$Facts.architecture)}
 else{Row 'Windows compatibility' 'Ready' 'Windows 11 x64 detected (the current tested target).'}
 if($null -eq $Facts.memory_gib){Row 'Memory (RAM)' 'Unknown' 'Could not measure installed RAM. Aim for 8 GB or more; 16 GB is recommended.'}
 elseif($Facts.memory_gib -lt 7.5){Row 'Memory (RAM)' 'Advisory' ("{0:N1} GB detected. Aim for at least 8 GB; large decks may be slow or fail." -f $Facts.memory_gib)}
 elseif($Facts.memory_gib -lt 15.5){Row 'Memory (RAM)' 'Ready' ("{0:N1} GB detected. Meets provisional 8 GB guidance; 16 GB is recommended." -f $Facts.memory_gib)}
 else{Row 'Memory (RAM)' 'Ready' ("{0:N1} GB detected. Meets the recommended 16 GB guidance." -f $Facts.memory_gib)}
 if($null -eq $Facts.cpu_cores){Row 'CPU' 'Unknown' 'Could not detect physical CPU cores. Four cores are suggested; six or more recommended.'}
 elseif($Facts.cpu_cores -lt 4){Row 'CPU' 'Advisory' ("{0} physical cores. Four cores are suggested; local processing may be slow." -f $Facts.cpu_cores)}
 else{Row 'CPU' 'Ready' ("{0} physical cores. Meets provisional four-core guidance; six or more recommended." -f $Facts.cpu_cores)}
 if($null -eq $Facts.browser){Row 'Browser' 'Unknown' 'Could not check for Edge or Chrome. Confirm a current supported browser opens.'}
 elseif($Facts.browser){Row 'Browser' 'Ready' 'Microsoft Edge or Google Chrome detected in a standard installation folder.'}
 else{Row 'Browser' 'Advisory' 'Edge or Chrome not found in standard folders. Install a current browser or confirm your default browser works.'}
 if($null -eq $Facts.network){Row 'Network' 'Unknown' 'Could not check local network availability. Test provider connections after saving your API settings.'}
 elseif($Facts.network){Row 'Network' 'Ready' 'A local network interface is available. Internet and account access are not verified; use Test connections.'}
 else{Row 'Network' 'Advisory' 'No active local network detected. Offline editing may work; connect to the internet before provider generation.'}
 $blocked=@($rows|Where-Object status -eq 'Blocked').Count
 $advisories=@($rows|Where-Object status -in @('Advisory','Unknown')).Count
 [pscustomobject]@{blocked=$blocked;advisories=$advisories;overall=if($blocked){'Action needed'}elseif($advisories){'Ready with recommendations'}else{'Ready'};rows=@($rows.ToArray())}
}
function Get-LFComputerReadiness([string]$WorkspaceRoot){
 Get-LFReadinessAssessment (Get-LFReadinessFacts $WorkspaceRoot)
}
Export-ModuleMember -Function Get-LFReadinessFacts,Get-LFReadinessAssessment,Get-LFComputerReadiness
