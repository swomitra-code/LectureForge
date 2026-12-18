param([Parameter(Mandatory=$true)][string]$Root)
$ErrorActionPreference='Stop'
Import-Module (Join-Path $Root 'studio\PowerPointConnection.psm1') -Force
$mod=Get-Module PowerPointConnection
& $mod {
 $script:checks=0
 function Check($ok,$label){if(!$ok){throw "FAIL: $label"};$script:checks++;Write-Host "PASS: $label"}
 function ComError($code){[Runtime.InteropServices.COMException]::new('Injected COM failure',[Convert]::ToInt32($code,16))}
 function RunScenario($name,$processFunc,$createFunc,$attachFunc,$probeFunc){
  $state=@{create=0;attach=0;release=0;delay=0;progress=@();reads=0}
  $fake=[pscustomobject]@{marker='application'}
  $result=$null;$failure=$null
  try{
   $result=Invoke-LFPowerPointConnection -Processes {$state.reads++;& $processFunc $state} -Attach {$state.attach++;& $attachFunc $state $fake} -Create {$state.create++;& $createFunc $state $fake} -Probe {param($app)& $probeFunc $state $app} -Release {param($app)$state.release++} -Delay {$state.delay++} -Progress {param($step,$slide)$state.progress+=,$step}
  }catch{$failure=$_.Exception.Message}
  [pscustomobject]@{state=$state;result=$result;failure=$failure;name=$name}
 }
 $none={};$running={ [pscustomobject]@{MainWindowHandle=42;Responding=$true}};$ok={param($s,$app)$app};$noop={}
 $r=RunScenario 'cold' $none $ok $ok $noop
 Check ($r.result.mode -eq 'started' -and $r.result.owned -and $r.result.attempts -eq 1 -and $r.state.create -eq 1 -and $r.state.attach -eq 0) 'cold start succeeds once and is owned'
 $r=RunScenario 'warm' $running $ok $ok $noop
 Check ($r.result.mode -eq 'attached' -and !$r.result.owned -and $r.state.create -eq 0 -and $r.state.attach -eq 1) 'open automation-ready PowerPoint is attached, never factory-started or owned'
 $r=RunScenario 'DCOM transient' $none {param($s,$app)if($s.create -eq 1){throw (ComError '80080005')};$app} $ok $noop
 Check ($r.result.owned -and $r.result.attempts -eq 2 -and $r.state.create -eq 2 -and $r.state.delay -eq 1) '80080005 cold recovery retries once'
 $r=RunScenario 'late registration' {param($s)if($s.reads -gt 1){[pscustomobject]@{MainWindowHandle=42;Responding=$true}}} {throw (ComError '80080005')} $ok $noop
 Check ($r.result.mode -eq 'attached' -and !$r.result.owned -and $r.state.create -eq 1 -and $r.state.attach -eq 1) 'late-starting application reused without claiming ownership'
 $r=RunScenario 'ROT missing' $running $ok {throw (ComError '800401E3')} $noop
 Check ($r.failure -match 'Save your work, close all PowerPoint windows' -and $r.state.create -eq 0 -and $r.state.attach -eq 1 -and $r.state.delay -eq 0) 'open but unregistered app gets safe recoverable guidance without class factory'
 $r=RunScenario 'not responding' { [pscustomobject]@{MainWindowHandle=42;Responding=$false}} $ok $ok $noop
 Check ($r.failure -match 'unresponsive window' -and $r.state.create -eq 0 -and $r.state.attach -eq 0) 'unresponsive visible app avoids COM'
 $r=RunScenario 'active slide show' $running $ok $ok {throw 'PowerPoint slide show is active. Exit the slide show.'}
 Check ($r.failure -match 'slide show is active' -and $r.state.release -eq 1 -and $r.state.create -eq 0) 'active slide show blocks assembly and releases only the reference'
 $r=RunScenario 'repeated timeout' $none {throw (ComError '80080005')} $ok $noop
 Check ($r.failure -match '0x80080005' -and $r.failure -match 'Retry assembly' -and $r.state.create -eq 2 -and $r.state.delay -eq 1) 'repeated COM failure stops after two attempts with actionable guidance'
 $r=RunScenario 'registration error' $none {throw (ComError '80040154')} $ok $noop
 Check ($r.failure -match 'not registered' -and $r.state.create -eq 1 -and $r.state.delay -eq 0) 'permanent registration error not retried'
 $r=RunScenario 'access denied' $none {throw (ComError '80070005')} $ok $noop
 Check ($r.failure -match 'same Windows account' -and $r.state.create -eq 1) 'access denied is not retried'
 $r=RunScenario 'probe rejects' $running $ok $ok {throw (ComError '8001010A')}
 Check ($r.failure -match 'busy' -and $r.state.release -eq 1 -and $r.state.create -eq 0) 'busy attached probe releases reference and returns safe guidance'
 Check ($null -eq (Format-LFPowerPointFailure ([InvalidOperationException]::new('source hash mismatch')))) 'unrelated errors remain distinct'
 Write-Host "POWERPOINT CONNECTION PASS: $script:checks assertions"
}
