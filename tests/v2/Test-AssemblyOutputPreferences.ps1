param([string]$Install='C:\LF-OUTPUT-QA',[Parameter(Mandatory=$true)][string]$FixtureProject,[switch]$Native)
$ErrorActionPreference='Stop';$WarningPreference='SilentlyContinue'
Import-Module (Join-Path $Install 'studio\Assembly.psm1') -Force
$root=Join-Path 'C:\' ('LF-Output-Test-'+[guid]::NewGuid().ToString('N').Substring(0,8))
[void][IO.Directory]::CreateDirectory($root)
Write-LFJson (Join-Path $root 'offline-qa.json') @{offline=$true}
Write-LFJson (Join-Path $root 'avatar-policy.json') @{provider_calls_enabled=$false}
$id=Split-Path $FixtureProject -Leaf;$dir=Get-LFProjectPath $root $id
[void][IO.Directory]::CreateDirectory((Split-Path $dir));Copy-Item -LiteralPath $FixtureProject -Destination $dir -Recurse
$script:checks=0
function Check($ok,[string]$label){if(!$ok){throw "FAIL: $label"};$script:checks++;Write-Host "PASS: $label"}
function Reject([scriptblock]$task,[string]$label){$bad=$false;try{$null=& $task}catch{$bad=$true};Check $bad $label}
$src=(Get-FileHash -LiteralPath (Join-Path $dir 'source.pptx')).Hash
$ready=Get-LFAssemblyReadiness $root $id
Check ($ready.ready -and $ready.default_filename.EndsWith('_RECORDING.pptx')) 'readiness offers legacy automatic avatar filename'
Check ((Resolve-LFAssemblyFilename '' 'Test Lecture' voice) -eq 'Test Lecture_VOICE_ONLY.pptx') 'legacy automatic voice filename'
Check ((Resolve-LFAssemblyFilename 'Hydrogen M1 - Section 2 (final)' 'Test') -eq 'Hydrogen M1 - Section 2 (final).pptx') 'append pptx to a custom filename'
Check ((Resolve-LFAssemblyFilename 'Hydrogen M1.PPTX' 'Test') -ceq 'Hydrogen M1.PPTX') 'existing extension is not doubled'
foreach($name in '..\pretend','C:\file.pptx','NUL.pptx','CON','a?.pptx','a.','.pptx','LPT1.other','a .pptx',('x'*81)){Reject {Resolve-LFAssemblyFilename $name 'Test'} "invalid filename blocked: $name"}
Check ((Resolve-LFAssemblyFolder 'C:\') -eq 'C:\') 'drive root stays absolute'
foreach($folder in 'relative','C:relative','\relative','\\?\C:\Output','C:\x?y'){Reject {Resolve-LFAssemblyFolder $folder} "invalid folder blocked: $folder"}
Check (!(Get-LFOutputPreferences $root).default_folder) 'new profile starts without a configured default'
$default=Join-Path $root 'Default Output';$override=Join-Path $root 'One-time Output'
$null=Set-LFOutputPreferences $root $default
Check ((Get-LFOutputPreferences $root).default_folder -eq $default) 'saved default persists to disk'
Reject {Set-LFOutputPreferences $root 'relative'} 'invalid default is rejected'
Check ((Get-LFOutputPreferences $root).default_folder -eq $default) 'invalid default leaves old preference intact'
$other=Join-Path $root 'OtherProfile'
Check (!(Get-LFOutputPreferences $other).default_folder) 'another profile has its own default'
# The existing template contains a previous assembly. Keep this test independent of that result.
Write-LFJson (Join-Path $dir 'assembly.json') @{schema='lectureforge-assembly-1';current=$null;last_success=$null;history=@()}
$name='Hydrogen QA [custom].pptx'
$a=Request-LFAssembly $root $id $ready.binding '' avatar $name
Check ($a.current.folder -eq $default -and $a.current.filename -eq $name) 'blank folder uses saved default and exact typed name'
$b=Request-LFAssembly $root $id $ready.binding '' avatar $name
Check ($a.current.id -eq $b.current.id) 'duplicate same name/folder reuses queued attempt'
Reject {Request-LFAssembly $root $id $ready.binding $override avatar $name} 'a different destination cannot replace a queued attempt'
Reject {Request-LFAssembly $root $id $ready.binding '' avatar 'Other'} 'a different filename cannot replace a queued attempt'
# Simulate a previous completed output for duplicate/different filename checks.
[void][IO.Directory]::CreateDirectory($default)
$existing=Join-Path $default $name
[IO.File]::WriteAllText($existing,'prior output sentinel')
$hash=(Get-FileHash -LiteralPath $existing).Hash
$a.current.stage='Complete';$a.current.output=$existing;$a.current.output_sha256=$hash;$a.last_success=$a.current
Write-LFJson (Join-Path $dir 'assembly.json') $a
$c=Request-LFAssembly $root $id $ready.binding '' avatar $name
Check ($c.current.id -eq $a.current.id) 'same completed destination is reused'
$d=Request-LFAssembly $root $id $ready.binding $override avatar 'New name'
Check ($d.current.id -ne $a.current.id -and $d.current.filename -eq 'New name.pptx' -and $d.current.folder -eq $override) 'new name or override creates distinct attempt'
Check ((Get-LFOutputPreferences $root).default_folder -eq $default) 'one-off folder does not alter saved default'
$d.current.stage='Exception';Write-LFJson (Join-Path $dir 'assembly.json') $d
# Native collision test: a completed prior file must be preserved (not overwritten).
if($Native){
 if(Get-Process POWERPNT -ErrorAction SilentlyContinue){throw 'PowerPoint already open; native test not started. No user documents touched.'}
 $n=Request-LFAssembly $root $id $ready.binding '' avatar $name
 $task=Start-LFAssemblyTask $root
 & powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File (Join-Path $Install 'studio\Invoke-Assembly.ps1') -RuntimeRoot $root -Id $id -Attempt $task.attempt
 $done=Get-LFAssemblyStatus $root $id
 Check ($LASTEXITCODE -eq 0 -and $done.current.stage -eq 'Complete') 'native assembly completes'
 $v=Read-LFSharedJson (Join-Path $dir ('r/'+$task.attempt+'/v/validation.json'))
 Check ($v.passed -and $v.reopened -and $v.avatar_count -eq 1 -and $v.provider_calls -eq 0) 'native result is valid with embedded avatar and zero provider calls'
 Check ($done.current.output -eq (Join-Path $default ('Hydrogen QA [custom]_'+$task.attempt+'.pptx')) -and (Test-Path -LiteralPath $done.current.output)) 'collision gets a unique filename in the chosen folder'
 Check ((Get-FileHash -LiteralPath $existing).Hash -eq $hash) 'prior output remains byte-identical'
}
$null=Set-LFOutputPreferences $root ''
Check (!(Get-LFOutputPreferences $root).default_folder) 'clear default restores project output fallback'
if(!$Native){$d.current.stage='Exception';Write-LFJson (Join-Path $dir 'assembly.json') $d}
Check ((Get-FileHash -LiteralPath (Join-Path $dir 'source.pptx')).Hash -eq $src) 'source deck unchanged'
# Keep a clean fixture for an isolated HTTP/browser test, not the finished QA deck.
$summary=@{passed=$script:checks;native=[bool]$Native;root=$root;project=$id;default=$default;provider_calls=0}
$summary|ConvertTo-Json|Set-Content (Join-Path $root 'output-test-summary.json') -Encoding UTF8
$summary|ConvertTo-Json
