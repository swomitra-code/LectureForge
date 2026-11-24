param([string]$SourceRoot=(Join-Path $env:LOCALAPPDATA 'LectureForge'),[string]$ProjectId='07fad5700b8f',[switch]$SandboxFileWrites)
$ErrorActionPreference='Stop'
function global:Invoke-RestMethod {throw 'Provider/network call forbidden in assembly regression.'}
function global:Invoke-WebRequest {throw 'Provider/network call forbidden in assembly regression.'}
Import-Module (Join-Path $PSScriptRoot '../../studio/Assembly.psm1') -Force -DisableNameChecking
# Restricted Windows runner denies File.Replace, even inside the workspace.
# Optional fixture-only writer leaves all readiness/assembly/provenance logic real.
if($SandboxFileWrites){
 foreach($module in Get-Module -All|Where-Object {$_.Name -in @('Production','Authorization','AvatarProduction','Assembly')}){& $module {function script:Write-LFJson([string]$Path,$Value){[IO.File]::WriteAllText($Path,(ConvertTo-Json -InputObject $Value -Depth 30),[Text.UTF8Encoding]::new($false))}}}
 function Write-LFJson([string]$Path,$Value){[IO.File]::WriteAllText($Path,(ConvertTo-Json -InputObject $Value -Depth 30),[Text.UTF8Encoding]::new($false))}
}
function Check($Name,$OK){if(-not $OK){throw "FAIL: $Name"};Write-Host "PASS: $Name"}
$root=Join-Path ([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../work'))) ('legacy-assembly-'+[guid]::NewGuid().ToString('N').Substring(0,8))
$source=Get-LFProjectPath $SourceRoot $ProjectId;$dir=Get-LFProjectPath $root $ProjectId
[void][IO.Directory]::CreateDirectory($dir)
# Copy into isolation. No original file is ever written.
foreach($f in Get-ChildItem $source -Recurse -File){
 $rel=$f.FullName.Substring($source.Length).TrimStart('\');$dest=Join-Path $dir $rel
 [void][IO.Directory]::CreateDirectory((Split-Path $dest))
 if($f.Extension -eq '.json'){Copy-Item -LiteralPath $f.FullName -Destination $dest}
 elseif($rel -match '^(n|avatars)[\\/]' -or $f.Name -eq 'source.pptx' -or $f.Name -like 'w-*.mp4'){Copy-Item -LiteralPath $f.FullName -Destination $dest}
}
Write-LFJson (Join-Path $root 'avatar-policy.json') @{provider_calls_enabled=$false}
$before=@(Get-ChildItem $source -Recurse -File -Filter '*.json'|ForEach-Object {(Get-FileHash $_.FullName).Hash}) -join ','
$ready=Get-LFAssemblyReadiness $root $ProjectId
Check 'Existing Slides 1-11 independently pass historical readiness' (@($ready.snapshot.slides|Where-Object {$_.slide -le 11}).Count -eq 11)
Check 'Mixed legacy and modern project is ready' $ready.ready
Check 'Unknown engine is explicitly legacy' (@($ready.snapshot.slides|Where-Object {$_.slide -le 11 -and $_.engine_label -eq 'Unknown (legacy)'}).Count -eq 11)
$j=Read-LFAvatarJob $dir $ready.snapshot.slides[1].job
# Build isolated immutable historical IV authorization: never edit original receipts.
$a=Read-LFApproval $dir $j.authorization authorization
$copy=$a.snapshot|ConvertTo-Json -Depth 40|ConvertFrom-Json
$row=@($copy.slides|Where-Object number -eq $j.slide)[0]
$row|Add-Member NoteProperty engine ([pscustomobject]@{type='avatar_iv'}) -Force
$j.row=$row;$j|Add-Member NoteProperty engine ([pscustomobject]@{type='avatar_iv'}) -Force
$aid=Get-LFTextHash (ConvertTo-LFCanonicalJson $copy)
Write-LFImmutableJson (Get-LFApprovalPath $dir $aid authorization) @{id=$aid;binding_sha256=$aid;project_id=$ProjectId;snapshot=$copy}
Write-LFImmutableJson (Get-LFApprovalPath $dir $aid consumed) @{authorization=$aid;consumer='lectureforge-avatar-worker-1';authorization_sha256=(Get-FileHash (Get-LFApprovalPath $dir $aid authorization)).Hash}
$j.authorization=$aid;Save-LFAvatarJob $dir $j
$ready=Get-LFAssemblyReadiness $root $ProjectId
Check 'Historical IV on Slide 2 coexists with modern III jobs' ($ready.ready -and @($ready.snapshot.slides|Where-Object {$_.slide -eq 2})[0].engine_label -eq 'Avatar IV' -and @($ready.snapshot.slides|Where-Object {$_.engine.type -eq 'avatar_iii'}).Count -gt 0)
$blocked=$false;try{Assert-LFAvatarJobBinding $copy $j}catch{$blocked=$true}
Check 'Same IV job cannot pass NEW Slide 2 generation guard' $blocked
$originalPath=$j.output_path;$j.output_path='avatars/missing.mp4';Save-LFAvatarJob $dir $j
Check 'Missing media blocks assembly' (-not (Get-LFAssemblyReadiness $root $ProjectId).ready)
$j.output_path=$originalPath;$originalHash=$j.output_sha256;$j.output_sha256='DAMAGED';Save-LFAvatarJob $dir $j
Check 'Damaged media hash blocks assembly' (-not (Get-LFAssemblyReadiness $root $ProjectId).ready)
$j.output_sha256=$originalHash;$oldTake=$j.take;$j.take=99;Save-LFAvatarJob $dir $j
Check 'Wrong narration take blocks assembly' (-not (Get-LFAssemblyReadiness $root $ProjectId).ready)
$j.take=$oldTake;$oldSlide=$j.slide;$j.slide=1;Save-LFAvatarJob $dir $j
Check 'Wrong slide binding blocks assembly' (-not (Get-LFAssemblyReadiness $root $ProjectId).ready)
$j.slide=$oldSlide;Save-LFAvatarJob $dir $j
$receipt=Get-LFApprovalPath $dir $aid consumed;$receiptText=[IO.File]::ReadAllText($receipt)
Write-LFJson $receipt @{consumer='unverified'}
Check 'Unverified provenance blocks assembly' (-not (Get-LFAssemblyReadiness $root $ProjectId).ready)
[IO.File]::WriteAllText($receipt,$receiptText)
$j|Add-Member NoteProperty request ([pscustomobject]@{engine=@{type='avatar_iii'}}) -Force
Save-LFAvatarJob $dir $j
Check 'Conflicting request engine blocks historical assembly' (-not (Get-LFAssemblyReadiness $root $ProjectId).ready)
$j.request.engine=@{type='avatar_iv'};Save-LFAvatarJob $dir $j
Check 'Authoritative matching recorded request reconciles read-only' ((Get-LFAssemblyReadiness $root $ProjectId).ready)
$audioHash=$j.validation.narration_sha256;$j.validation.narration_sha256='WRONG-NARRATION';Save-LFAvatarJob $dir $j
Check 'Mismatched validated narration blocks assembly' (-not (Get-LFAssemblyReadiness $root $ProjectId).ready)
$j.validation.narration_sha256=$audioHash;Save-LFAvatarJob $dir $j
$jobHashes=@(Get-ChildItem $dir/a -Recurse -Filter job.json|ForEach-Object {(Get-FileHash $_.FullName).Hash}) -join ','
$ready=Get-LFAssemblyReadiness $root $ProjectId
$a=Request-LFAssembly $root $ProjectId $ready.binding (Join-Path $root 'Output')
$again=Request-LFAssembly $root $ProjectId $ready.binding (Join-Path $root 'Output')
Check 'Recording readiness queues exactly one assembly attempt' ($a.current.id -eq $again.current.id -and $a.current.stage -eq 'Queued')
$manifest=Read-LFSharedJson (Join-Path $dir "r/$($a.current.id)/input.json")
Check 'Assembly manifest retains verified mixed historical media' ((Get-LFTextHash (ConvertTo-LFCanonicalJson $manifest)) -eq $ready.binding)
$task=Start-LFAssemblyTask $root
Check 'Recording assembly scheduler accepts readiness manifest' ($task.attempt -eq $a.current.id)
Check 'Readiness-to-assembly changes no job or provider count' ((@(Get-ChildItem $dir/a -Recurse -Filter job.json|ForEach-Object {(Get-FileHash $_.FullName).Hash}) -join ',') -eq $jobHashes)
Check 'All original project JSON and recovery state unchanged' ((@(Get-ChildItem $source -Recurse -File -Filter '*.json'|ForEach-Object {(Get-FileHash $_.FullName).Hash}) -join ',') -eq $before)
Write-Host "Fixture retained: $root"
