param([Parameter(Mandatory=$true)][string]$Fixture)
$ErrorActionPreference='Stop';$WarningPreference='SilentlyContinue'
$repo=Split-Path (Split-Path $PSScriptRoot)
Import-Module (Join-Path $repo 'studio\Production.psm1')
Import-Module (Join-Path $repo 'studio\Trash.psm1')
Import-Module (Join-Path $repo 'studio\AvatarProduction.psm1')
$root=Join-Path $env:TEMP ('lf-trash-'+[guid]::NewGuid().ToString('N').Substring(0,8))
$script:checks=0
function Check($ok,$label){if(!$ok){throw "FAIL: $label"};$script:checks++;Write-Host "PASS: $label"}
function Reject([scriptblock]$op,$label){$failed=$false;try{& $op|Out-Null}catch{$failed=$true;Write-Host "Rejected: $($_.Exception.Message)"};Check $failed $label}
try{
 $p=New-LFProject $root 'Synthetic comparison' 'fixture.pptx' ([IO.File]::ReadAllBytes($Fixture))
 $parent=New-LFProject $root 'Synthetic original' 'fixture.pptx' ([IO.File]::ReadAllBytes($Fixture))
 $id=$p.id;$dir=Get-LFProjectPath $root $id;$parentDir=Get-LFProjectPath $root $parent.id
 $job='a'*16;$raw="a/$job/raw.webm";$out="a/$job/w-12345678.mp4";New-Item -ItemType Directory (Join-Path $dir "a/$job")|Out-Null
 Set-Content (Join-Path $dir $raw) 'synthetic raw bytes';Set-Content (Join-Path $dir $out) 'synthetic white bytes'
 $rawHash=(Get-FileHash (Join-Path $dir $raw)).Hash;$outHash=(Get-FileHash (Join-Path $dir $out)).Hash
 $j=[ordered]@{id=$job;slide=1;stage='Avatar Ready';lease=$null;submission_intent=$true;provider_terminal=$true;video_id='synthetic';provider_status='completed';raw_path=$raw;raw_sha256=$rawHash;output_path=$out;output_sha256=$outHash;row=@{reusable_avatar=$null};history=@('Avatar Ready');validation=@{passed=$true}}
 $q=[ordered]@{schema='lectureforge-avatar-queue-1';paused=$false;jobs=@($job);batches=@()}
 Write-LFJson (Join-Path $dir "a/$job/job.json") $j;Write-LFJson (Join-Path $dir 'avatar-queue.json') $q
 $sourceHash=(Get-FileHash (Join-Path $dir 'source.pptx')).Hash;$parentHash=(Get-FileHash (Join-Path $parentDir 'project.json')).Hash
 Reject {Move-LFVideoToTrash $root $id $job $false} 'no unconfirmed video move'
 $j.stage='Queued';Write-LFJson (Join-Path $dir "a/$job/job.json") $j
 Reject {Move-LFLectureToTrash $root $id $true} 'queued avatar blocks lecture trash'
 Reject {Move-LFVideoToTrash $root $id $job $true} 'queued avatar blocks video trash'
 $j.stage='Avatar Ready';Write-LFJson (Join-Path $dir "a/$job/job.json") $j
 $other='b'*16;New-Item -ItemType Directory (Join-Path $dir "a/$other")|Out-Null
 $k=@{id=$other;stage='Avatar Ready';lease=$null;submission_intent=$false;provider_terminal=$true;raw_path=$null;output_path=$out;row=@{reusable_avatar=$null}}
 Write-LFJson (Join-Path $dir "a/$other/job.json") $k;$q.jobs=@($job,$other);Write-LFJson (Join-Path $dir 'avatar-queue.json') $q
 Reject {Move-LFVideoToTrash $root $id $job $true} 'shared path cannot be removed'
 $q.jobs=@($job);Write-LFJson (Join-Path $dir 'avatar-queue.json') $q
 $r=Move-LFVideoToTrash $root $id $job $true
 Check ($r.trashed -and $r.files -eq 2 -and !(Test-Path (Join-Path $dir $raw)) -and !(Test-Path (Join-Path $dir $out))) 'both local video files moved'
 Check ((Read-LFAvatarJob $dir $job).stage -eq 'In Trash') 'job explicitly marked in Trash and not ready'
 Check ((Get-FileHash (Join-Path $dir 'source.pptx')).Hash -eq $sourceHash) 'source unaffected'
 Check ((Get-FileHash (Join-Path $parentDir 'project.json')).Hash -eq $parentHash) 'original project unaffected'
 $rest=Restore-LFVideoFromTrash $root $id $job $true
 Check ($rest.restored -and (Get-FileHash (Join-Path $dir $raw)).Hash -eq $rawHash -and (Get-FileHash (Join-Path $dir $out)).Hash -eq $outHash) 'video restore exact hashes'
 Check ((Read-LFAvatarJob $dir $job).stage -eq 'Avatar Ready') 'exact original job state restored'
 $r=Move-LFVideoToTrash $root $id $job $true
 # Simulate a partially restored move with one file already back at its exact hash.
 [IO.File]::Move((Join-Path $dir "video-trash/$job/raw.webm"),(Join-Path $dir $raw))
 $r=Restore-LFVideoFromTrash $root $id $job $true;Check $r.restored 'partial move recovery supported'
 Reject {Move-LFLectureToTrash $root $id $false} 'no unconfirmed lecture move'
 $r=Move-LFLectureToTrash $root $id $true
 Check ($r.trashed -and !(Test-Path $dir) -and @(Get-LFProjects $root).Count -eq 1) 'lecture disappears from active library'
 Check (@(Get-LFTrashLectures $root).Count -eq 1 -and (Get-LFTrashLectures $root).id -eq $id) 'lecture listed in Trash'
 Check ((Get-FileHash (Join-Path $parentDir 'project.json')).Hash -eq $parentHash) 'original stays intact'
 $r=Restore-LFLectureFromTrash $root $id $true
 Check ($r.restored -and @(Get-LFProjects $root).Count -eq 2 -and @(Get-LFTrashLectures $root).Count -eq 0) 'lecture restored to library'
 Check ((Get-FileHash (Join-Path $dir 'source.pptx')).Hash -eq $sourceHash -and (Get-FileHash (Join-Path $dir $out)).Hash -eq $outHash) 'restored original source and media hashes'
 Write-Host "PASS: $script:checks checks"
}finally{if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}}
