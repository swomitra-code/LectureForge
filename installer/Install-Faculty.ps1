param([string]$InstallRoot=(Join-Path $env:LOCALAPPDATA 'Programs\LectureForgeFaculty'),[switch]$NoShortcut)
$ErrorActionPreference='Stop'
$InstallRoot=[IO.Path]::GetFullPath($InstallRoot).TrimEnd('\')
$programs=Join-Path $env:LOCALAPPDATA 'Programs'
if((Split-Path $InstallRoot) -ne $programs -or (Split-Path $InstallRoot -Leaf) -notmatch '^LectureForgeFaculty(?:-Test-[a-zA-Z0-9-]{1,20})?$'){throw 'Invalid faculty installation directory.'}
$isTest=(Split-Path $InstallRoot -Leaf) -match '-Test-'
if($isTest -and !$NoShortcut){throw 'Test installation requires -NoShortcut.'}
$manifest=Get-Content (Join-Path $PSScriptRoot 'release.json') -Raw|ConvertFrom-Json
if($manifest.schema -ne 'lectureforge-faculty-release-1' -or $manifest.version -notmatch '^\d+\.\d+\.\d+(?:-[a-z0-9-]+)?$'){throw 'Invalid release manifest.'}
$payload=Join-Path $PSScriptRoot 'payload'
function Verify-Payload([string]$root){
 $expected=@{};foreach($f in $manifest.files){
  if($f.path -notmatch '^(?:[a-zA-Z0-9_-]+\\)*[a-zA-Z0-9_.-]+\.[a-zA-Z0-9]+$' -or $expected.ContainsKey($f.path) -or $f.sha256 -notmatch '^[A-Fa-f0-9]{64}$'){throw 'Malformed release entry.'}
  $expected[$f.path]=$true;$p=Join-Path $root $f.path
  if(!(Test-Path -LiteralPath $p -PathType Leaf) -or (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash -ne $f.sha256){throw ('Package integrity check failed: '+$f.path)}
 }
 foreach($f in Get-ChildItem -LiteralPath $root -Recurse -File){if(!$expected.ContainsKey($f.FullName.Substring($root.Length+1))){throw 'Unlisted file found in payload.'}}
}
Verify-Payload $payload
$destination=Join-Path (Join-Path $InstallRoot 'versions') $manifest.version
if(Test-Path $destination){Verify-Payload $destination}else{
 $parent=Split-Path $destination;[void][IO.Directory]::CreateDirectory($parent)
 $temp=Join-Path $parent ('incoming-'+[guid]::NewGuid().ToString('N'))
 try{Copy-Item -LiteralPath $payload -Destination $temp -Recurse;Verify-Payload $temp;Move-Item -LiteralPath $temp -Destination $destination}finally{if(Test-Path $temp){Remove-Item -LiteralPath $temp -Recurse -Force}}
}
if(!$NoShortcut){
 Import-Module (Join-Path $destination 'faculty\Profiles.psm1') -Force
 foreach($p in @(Get-LFFacultyProfiles)){if(Get-LFFacultyRunning -Id $p.id){throw 'Stop the currently active faculty Studio before switching installed versions. Run the installer again afterward.'}}
 $link=(New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path ([Environment]::GetFolderPath('Desktop')) 'LectureForge Faculty.lnk'))
 $link.TargetPath=Join-Path $PSHOME 'powershell.exe'
 $link.Arguments='-NoProfile -STA -ExecutionPolicy Bypass -File "'+(Join-Path $destination 'Start-Faculty.ps1')+'"'
 $link.WorkingDirectory=$destination;$link.IconLocation=(Join-Path $destination 'studio\web\favicon.ico');$link.Save()
}
Write-Host ('Installed LectureForge Faculty '+$manifest.version+' at '+$destination)
Write-Host 'Existing LectureForge and faculty data are not overwritten. Updates install side-by-side.'
if(!$isTest){Write-Host 'Open LectureForge Faculty from the desktop.'}
if(!$([Type]::GetTypeFromProgID('PowerPoint.Application'))){Write-Warning 'Desktop PowerPoint is missing. Install licensed desktop PowerPoint before creating lectures.'}
if(!(Get-Command ffmpeg -ErrorAction SilentlyContinue) -or !(Get-Command ffprobe -ErrorAction SilentlyContinue)){Write-Warning 'Install FFmpeg (ffmpeg and ffprobe) and add it to PATH before opening Studio.'}
