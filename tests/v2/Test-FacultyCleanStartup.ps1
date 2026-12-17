param([Parameter(Mandatory=$true)][string]$Package,[Parameter(Mandatory=$true)][string]$Evidence,[string]$TestName='RC5')
$ErrorActionPreference='Stop'
if($TestName -notmatch '^RC[0-9]+[a-zA-Z0-9-]{0,10}$'){throw 'Use a disposable RC test name.'}
[void][IO.Directory]::CreateDirectory($Evidence)
$root=Join-Path $env:LOCALAPPDATA ('Programs\LectureForgeFaculty-Test-'+$TestName)
$store=Join-Path $env:LOCALAPPDATA ('LectureForgeFaculty-Test-'+$TestName)
if((Test-Path $root) -or (Test-Path $store)){throw 'Fresh test root/store required; use another TestName.'}
$setupEvidence=Join-Path $Evidence 'setup.json';$startupEvidence=Join-Path $Evidence 'startup.json'
$script:passed=0
function Assert($value,$label){if(!$value){throw "FAIL: $label"};$script:passed++;Write-Host "PASS: $label"}
function Await-Json($file){
 $timer=[Diagnostics.Stopwatch]::StartNew()
 while($timer.Elapsed.TotalSeconds -lt 90){if(Test-Path $file){try{return (Get-Content $file -Raw|ConvertFrom-Json)}catch{}};Start-Sleep -Milliseconds 250}
 throw "Timed out waiting for QA evidence: $file"
}
$desktop=[Environment]::GetFolderPath('Desktop');$programs=[Environment]::GetFolderPath('Programs')
$oldLinks=@(Get-ChildItem $desktop -Filter '*LectureForge*.lnk'|ForEach-Object {[pscustomobject]@{path=$_.FullName;hash=(Get-FileHash $_.FullName).Hash}})
$before=@{};foreach($port in 8770,8871,8801){$before[$port]=(Invoke-RestMethod "http://127.0.0.1:$port/api/health").instance}
$p=$null;$state=$null
try{
 $cmd=Join-Path $Package 'Install-LectureForge.cmd'
 # Invoke the actual distributable CMD entry point. QA options automatically
 # press the same GUI Install button and capture evidence without paid calls.
 & $cmd -InstallRoot $root -TestShortcuts -QAEvidence $setupEvidence -StartupEvidence $startupEvidence
 $setup=Await-Json $setupEvidence
 Assert ($setup.success -and $setup.open_visible) 'actual package entry point installed with graphical success'
 Assert ((Test-Path ([IO.Path]::ChangeExtension($setupEvidence,'initial.png'))) -and (Test-Path ([IO.Path]::ChangeExtension($setupEvidence,'result.png')))) 'setup screenshots captured'
 $manifest=Get-Content (Join-Path $Package 'release.json') -Raw|ConvertFrom-Json
 $install=Join-Path $root ('versions\'+$manifest.version)
 Assert (Test-Path (Join-Path $install 'Launch-Faculty.ps1')) 'verified launcher installed'
 $identical=$true;foreach($f in $manifest.files){if((Get-FileHash (Join-Path $install $f.path)).Hash -ne $f.sha256){$identical=$false}}
 Assert $identical 'fresh installed payload matches release manifest'
 $name='LectureForge Faculty '+$TestName+' QA.lnk'
 $linkPath=Join-Path $desktop $name;$menuPath=Join-Path $programs $name
 Assert ((Test-Path $linkPath) -and (Test-Path $menuPath)) 'installer generated native Desktop and Start menu shortcuts'
 $shell=New-Object -ComObject WScript.Shell
 $link=$shell.CreateShortcut($linkPath);$menu=$shell.CreateShortcut($menuPath)
 Assert ($link.TargetPath -like '*\WindowsPowerShell\v1.0\powershell.exe' -and $link.Arguments -match '-WindowStyle Hidden' -and $link.Arguments -match 'Launch-Faculty.ps1' -and $link.Arguments -match '-Practice') 'shortcut uses Windows host hidden mode and isolated practice store'
 Assert ($menu.Arguments -eq $link.Arguments -and $menu.TargetPath -eq $link.TargetPath -and $link.IconLocation -like '*favicon.ico*') 'Start menu shortcut is identical and branded'
 Start-Process $linkPath
 $startup=Await-Json $startupEvidence
 Assert ($startup.success -and $startup.ready) 'actual Desktop shortcut opens native onboarding with readiness passed'
 Assert ($startup.profile_saved -and $startup.practice_connection) 'onboarding buttons save profile and practice connection without provider requests'
 Assert ($startup.studio_started -and $startup.instance_reused) 'Open Studio and repeat Open Studio reuse one instance'
 $state=$startup
 $h=Invoke-RestMethod ($startup.url+'api/health');$b=Invoke-RestMethod ($startup.url+'api/bootstrap')
 Assert ($h.ready -and $h.instance -eq $startup.instance -and $b.profile.practice -and $b.profile.name -eq 'Launcher QA Instructor') 'independent HTTP confirms isolated practice Studio ready'
 $response=Invoke-WebRequest -Uri $startup.url -UseBasicParsing
 Assert ($response.StatusCode -eq 200 -and $response.Content -match 'LectureForge') 'actual Studio web interface served'
 Assert ((Test-Path ([IO.Path]::ChangeExtension($startupEvidence,'onboarding.png'))) -and (Test-Path ([IO.Path]::ChangeExtension($startupEvidence,'studio.png')))) 'onboarding and Studio-ready screenshots'
 # Stop only the synthetic profile reached through its verified practice bootstrap.
 $null=Invoke-RestMethod ($startup.url+'api/stop') -Method Post -Headers @{'X-LF-Token'=$b.token} -ContentType application/json -Body '{}'
 Import-Module (Join-Path $install 'faculty\Profiles.psm1') -Force
 for($i=0;$i -lt 60;$i++){try{if(!(Get-LFFacultyRunning $store $startup.profile_id)){break}}catch{};Start-Sleep -Milliseconds 250}
 Assert (!(Get-LFFacultyRunning $store $startup.profile_id)) 'synthetic Studio stopped cleanly'
 $state=$null
 # Idempotent installer refreshes shortcuts for manual practice review (no automation flags).
 & (Join-Path $Package 'Install-Faculty.ps1') -InstallRoot $root -TestShortcuts
 $link=$shell.CreateShortcut($linkPath)
 Assert ($link.Arguments -match '-WindowStyle Hidden' -and $link.Arguments -notmatch '-StartupEvidence' -and $link.Arguments -match '-Practice') 'reinstall preserves profile and leaves normal practice shortcut'
 Assert (@(Get-LFFacultyProfiles $store).Count -eq 1) 'saved instructor survives reinstall'
 $same=$true;foreach($old in $oldLinks){if(!(Test-Path $old.path) -or (Get-FileHash $old.path).Hash -ne $old.hash){$same=$false}}
 Assert $same 'all existing LectureForge desktop shortcuts unchanged'
 $same=$true;foreach($port in 8770,8871,8801){if((Invoke-RestMethod "http://127.0.0.1:$port/api/health").instance -ne $before[$port]){$same=$false}}
 Assert $same 'production, legacy QA, and RC2 services unchanged'
 Write-Host "CLEAN STARTUP PASS: $script:passed assertions; installed $install"
 @{passed=$script:passed;failed=0;install=$install;desktop_shortcut=$linkPath;start_menu_shortcut=$menuPath}|ConvertTo-Json|Set-Content (Join-Path $Evidence 'summary.json') -Encoding UTF8
}finally{
 if($state -and $state.url){try{$b=Invoke-RestMethod ($state.url+'api/bootstrap');if($b.profile.practice -and $b.profile.name -eq 'Launcher QA Instructor'){$null=Invoke-RestMethod ($state.url+'api/stop') -Method Post -Headers @{'X-LF-Token'=$b.token} -ContentType application/json -Body '{}'}}catch{}}
}
