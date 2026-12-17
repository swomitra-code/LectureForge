param([Parameter(Mandatory=$true)][string]$Install,[Parameter(Mandatory=$true)][string]$Evidence)
$ErrorActionPreference='Stop'
[void][IO.Directory]::CreateDirectory($Evidence)
$store=Join-Path $env:LOCALAPPDATA ('LectureForgeFaculty-Test-Readiness-'+[guid]::NewGuid().ToString('N').Substring(0,8))
Import-Module (Join-Path $Install 'faculty\Readiness.psm1') -Force
$script:passed=0
function Assert($value,$message){if(!$value){throw "FAIL: $message"};$script:passed++;Write-Host "PASS: $message"}
function Facts($changes=@{}){
 $h=@{windows_build=26100;architecture='x64';memory_gib=15.8;cpu_cores=6;free_gib=50;powerpoint=$true;ffmpeg='ready';ffprobe='ready';browser=$true;network=$true}
 foreach($k in $changes.Keys){$h[$k]=$changes[$k]}
 [pscustomobject]$h
}
function Check($changes,$blocks,$advice,$description){
 $result=Get-LFReadinessAssessment (Facts $changes)
 Assert ($result.blocked -eq $blocks -and $result.advisories -eq $advice -and $result.rows.Count -eq 9) $description
}
Check @{} 0 0 'healthy baseline'
Check @{powerpoint=$false} 1 0 'missing desktop PowerPoint blocks'
Check @{ffmpeg='missing'} 1 0 'missing ffmpeg blocks'
Check @{ffprobe='failed'} 1 0 'nonworking ffprobe blocks'
Check @{free_gib=1.99} 1 0 'storage below 2 GB blocks'
Check @{free_gib=2} 0 1 '2 GB boundary advises'
Check @{free_gib=19.99} 0 1 'under 20 GB advises'
Check @{free_gib=20} 0 0 '20 GB boundary passes'
Check @{memory_gib=4} 0 1 '4 GB memory advises'
Check @{memory_gib=7.6} 0 0 'nominal 8 GB memory passes'
Check @{cpu_cores=2} 0 1 'two cores advise'
Check @{windows_build=19045} 0 1 'Windows 10 not validated'
Check @{architecture='ARM64'} 0 1 'ARM not validated'
Check @{browser=$false} 0 1 'missing common browser advises'
Check @{network=$false} 0 1 'disconnected network advises'
Check @{powerpoint=$false;ffmpeg='missing';ffprobe='failed';free_gib=1.1;memory_gib=4} 4 1 'combined blocks and guidance'
Check @{powerpoint=$null;ffmpeg='unknown';ffprobe='unknown';free_gib=$null;memory_gib=$null;cpu_cores=$null;windows_build=$null;architecture=$null;browser=$null;network=$null} 0 9 'unverified checks never falsely reported ready'
$drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($store))
$freeBefore=$drive.AvailableFreeSpace/1GB
$live=Get-LFReadinessFacts $store
$freeAfter=$drive.AvailableFreeSpace/1GB
Assert ($live.powerpoint -eq ($null -ne [Type]::GetTypeFromProgID('PowerPoint.Application'))) 'actual PowerPoint registration cross-check'
Assert ($live.memory_gib -eq [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory/1GB,2)) 'actual RAM cross-check'
Assert ($live.cpu_cores -eq (Get-CimInstance Win32_Processor|Measure-Object NumberOfCores -Sum).Sum) 'actual physical core cross-check'
Assert ($live.free_gib -ge ([math]::Min($freeBefore,$freeAfter)-1) -and $live.free_gib -le ([math]::Max($freeBefore,$freeAfter)+1)) 'actual free space cross-check (allows concurrent disk activity)'
foreach($media in 'ffmpeg','ffprobe'){
 $null=& $media -version
 Assert ($LASTEXITCODE -eq 0 -and $live.$media -eq 'ready') "actual $media execution cross-check"
}
$module=Get-Module Readiness
Assert ((& $module {Test-LFMediaUtility 'lectureforge-nonexistent-test-tool'}) -eq 'missing') 'actual nonexistent utility detection'
Get-LFReadinessAssessment $live|ConvertTo-Json -Depth 5|Set-Content (Join-Path $Evidence 'actual-readiness.json') -Encoding UTF8
$cases=@(
 @{name='actual';changes=$null;blocked=0;advice=0}
 @{name='advisory';changes=@{memory_gib=4;cpu_cores=2;free_gib=6;network=$false};blocked=0;advice=4}
 @{name='blocked';changes=@{powerpoint=$false;ffmpeg='missing';ffprobe='failed';free_gib=1.2};blocked=4;advice=0}
)
foreach($case in $cases){
 $name=$case.name
 $ui=Join-Path $Evidence "$name-ui.json"
 $argsList=@('-NoProfile','-STA','-ExecutionPolicy','Bypass','-File',(Join-Path $Install 'Start-Faculty.ps1'),'-Store',$store,'-Practice','-ReadinessEvidence',$ui,'-Screenshot',(Join-Path $Evidence "$name-onboarding.png"),'-ReadinessScreenshot',(Join-Path $Evidence "$name-dialog.png"))
 if($null -ne $case.changes){$fixture=Join-Path $Evidence "$name-facts.json";Facts $case.changes|ConvertTo-Json|Set-Content $fixture -Encoding UTF8;$argsList+=@('-ReadinessFixture',$fixture)}
 & powershell.exe @argsList
 Assert ($LASTEXITCODE -eq 0 -and (Test-Path $ui)) "$name installed native onboarding completed"
 $result=Get-Content $ui -Raw|ConvertFrom-Json
 Assert ($result.blocked -eq $case.blocked -and $result.advisories -eq $case.advice -and $result.grid_rows -eq 9) "$name count and dialog rows"
 Assert ($result.open_enabled -eq ($case.blocked -eq 0) -and $result.save_enabled -and $result.check_enabled) "$name Studio gate and profile actions"
 Assert ($result.recheck_enabled -and $result.recheck_returned) "$name recheck completed"
 Assert ((Get-Item (Join-Path $Evidence "$name-onboarding.png")).Length -gt 1000 -and (Get-Item (Join-Path $Evidence "$name-dialog.png")).Length -gt 1000) "$name captured UI"
}
Write-Host "READINESS PASS: $script:passed assertions; evidence at $Evidence"
