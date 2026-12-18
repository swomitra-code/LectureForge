$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'Production.psm1')
Import-Module (Join-Path $PSScriptRoot 'Narration.psm1')
Import-Module (Join-Path $PSScriptRoot 'AvatarProduction.psm1')
Import-Module (Join-Path $PSScriptRoot 'Assembly.psm1')
function Get-LFTrashLecturePath($Root,[string]$Id){
 if($Id -notmatch '^[a-f0-9]{12}$'){throw 'Invalid lecture ID.'}
 Join-Path (Get-LFRoot $Root) ('Trash/Lectures/'+$Id)
}
function Get-LFTrashLectures($Root){
 $base=Join-Path (Get-LFRoot $Root) 'Trash/Lectures'
 if(Test-Path -LiteralPath $base){foreach($dir in Get-ChildItem -LiteralPath $base -Directory){
  if($dir.Name -notmatch '^[a-f0-9]{12}$'){continue}
  $p=Read-LFSharedJson (Join-Path $dir.FullName 'project.json')
  if($p.id -ne $dir.Name){throw 'Invalid trashed lecture identity.'}
  $info=Join-Path $dir.FullName 'trash-info.json'
  @{id=$p.id;name=$p.name;slides=$p.source.slide_count;trashed_utc=if(Test-Path -LiteralPath $info){(Read-LFSharedJson $info).trashed_utc}else{$dir.LastWriteTimeUtc.ToString('o')}}
 }}
}
function Assert-LFTrashIdle($Dir){
 if(!(Test-Path -LiteralPath (Join-Path $Dir 'project.json'))){throw 'Lecture not found.'}
 $a=Read-LFAssembly $Dir
 if($a.current -and ($a.current.stage -notin @('Complete','Exception') -or $a.current.lease)){throw 'An assembly is active. Wait until it finishes.'}
 $n=Read-LFNarrationFile $Dir
 foreach($r in $n.revisions){foreach($t in $r.takes){if($t.state -in @('queued','dispatched','generating','uncertain')){throw 'Narration is queued, active, or uncertain. Resolve it first.'}}}
 $q=Read-LFAvatarQueue $Dir
 foreach($id in $q.jobs){$j=Read-LFAvatarJob $Dir $id
  if($j.stage -notin @('Avatar Ready','Exception','In Trash') -or $j.lease -or ($j.submission_intent -and !$j.provider_terminal)){throw 'Avatar jobs are queued, active, or unresolved. Finish or reconcile them first.'}
 }
 $review=Join-Path $Dir 'selection-review.json'
 if(Test-Path -LiteralPath $review){$s=Read-LFSharedJson $review;if($s.phase -eq 'authorized' -and $s.review_id -and $s.review_id -notin @($q.batches.authorization)){throw 'A paid authorization has not been consumed. Resolve it before moving this lecture or video.'}}
 $thumb=Join-Path $Dir 'thumbs/status.json';$request=Join-Path $Dir 'thumbs/request.json'
 if((Test-Path -LiteralPath $request) -and (!(Test-Path -LiteralPath $thumb) -or (Read-LFSharedJson $thumb).state -eq 'exporting')){throw 'Slide preview export is pending or active. Wait for it to finish.'}
 $folder=Join-Path $Dir 'folder-choice.json';if((Test-Path -LiteralPath $folder) -and (Read-LFSharedJson $folder).state -eq 'pending'){throw 'Close the output folder picker first.'}
}
function Invoke-LFTrashLocked($Root,$Id,[scriptblock]$Action){
 $gate=New-LFTrashGate $Root;$held=$false
 try{
  try{$held=$gate.WaitOne(15000)}catch [Threading.AbandonedMutexException]{$held=$true}
  if(!$held){throw 'LectureForge is busy. Try again when production is idle.'}
  Invoke-LFProjectLock $Root $Id $Action 15000
 }finally{if($held){$gate.ReleaseMutex()};$gate.Dispose()}
}
function Move-LFLectureToTrash($Root,$Id,$Confirm){
 if($Confirm -isnot [bool] -or !$Confirm){throw 'Confirm moving the lecture to Trash.'}
 Invoke-LFTrashLocked $Root $Id {param($dir)
  Assert-LFTrashIdle $dir
  $dest=Get-LFTrashLecturePath $Root $Id
  if(Test-Path -LiteralPath $dest){throw 'This lecture is already in Trash.'}
  [void][IO.Directory]::CreateDirectory((Split-Path $dest))
  Write-LFJson (Join-Path $dir 'trash-info.json') @{trashed_utc=[DateTime]::UtcNow.ToString('o')}
  [IO.Directory]::Move($dir,$dest)
  @{trashed=$true;id=$Id}
 }
}
function Restore-LFLectureFromTrash($Root,$Id,$Confirm){
 if($Confirm -isnot [bool] -or !$Confirm){throw 'Confirm restoring the lecture.'}
 Invoke-LFTrashLocked $Root $Id {param($dir)
  $src=Get-LFTrashLecturePath $Root $Id
  if(!(Test-Path -LiteralPath $src) -or (Test-Path -LiteralPath $dir)){throw 'Trashed lecture unavailable or destination already exists.'}
  $p=Read-LFSharedJson (Join-Path $src 'project.json');if($p.id -ne $Id){throw 'Trashed lecture identity mismatch.'}
  if((Get-FileHash -LiteralPath (Join-Path $src 'source.pptx')).Hash -ne $p.source.sha256){throw 'Trashed source hash mismatch. Files preserved.'}
  [void][IO.Directory]::CreateDirectory((Split-Path $dir))
  [IO.Directory]::Move($src,$dir)
  @{restored=$true;id=$Id}
 }
}
function Get-LFVideoTrashPath($Dir,$Job){
 if($Job -notmatch '^[a-f0-9]{16}$'){throw 'Invalid video ID.'}
 Join-Path $Dir ('video-trash/'+$Job)
}
function Move-LFVideoToTrash($Root,$Id,$Job,$Confirm){
 if($Confirm -isnot [bool] -or !$Confirm){throw 'Confirm moving this generated video to Trash.'}
 Invoke-LFTrashLocked $Root $Id {param($dir)
  Assert-LFTrashIdle $dir
  $q=Read-LFAvatarQueue $dir
  if($Job -notin @($q.jobs)){throw 'Generated video not found.'}
  $j=Read-LFAvatarJob $dir $Job
  if($j.stage -notin @('Avatar Ready','Exception')){throw 'Only finished local videos can be moved to Trash.'}
  $trash=Get-LFVideoTrashPath $dir $Job
  if(Test-Path -LiteralPath $trash){throw 'Video already in Trash or an earlier move must be restored.'}
  $files=@(foreach($relative in @($j.raw_path,$j.output_path)|Where-Object {$_}|Select-Object -Unique){
   if($relative -notlike "a/$Job/*"){throw 'This media is shared or legacy. Move the entire test lecture to Trash instead.'}
   $path=Resolve-LFAvatarPath $dir $relative
   if(!(Test-Path -LiteralPath $path)){continue}
   foreach($other in $q.jobs){if($other -ne $Job){$o=Read-LFAvatarJob $dir $other;if($relative -in @($o.raw_path,$o.output_path,$o.row.reusable_avatar.path)){throw 'Another job uses this media. Move the entire test lecture to Trash instead.'}}}
   $hash=(Get-FileHash -LiteralPath $path).Hash
   $expected=if($relative -eq $j.raw_path){$j.raw_sha256}else{$j.output_sha256}
   if($expected -and $hash -ne $expected){throw 'Local video hash mismatch. Existing files preserved.'}
   @{relative=$relative;filename=(Split-Path $path -Leaf);sha256=$hash}
  })
  if(!$files.Count){throw 'No local generated video files were found.'}
  [void][IO.Directory]::CreateDirectory($trash)
  # Immutable original job and verified file inventory; restore handles a partially completed move.
  Write-LFJson (Join-Path $trash 'manifest.json') @{schema='lectureforge-video-trash-1';job=$j;files=$files;trashed_utc=[DateTime]::UtcNow.ToString('o')}
  $j.stage='In Trash';$j|Add-Member NoteProperty updated_utc ([DateTime]::UtcNow.ToString('o')) -Force;Write-LFJson (Get-LFAvatarJobPath $dir $Job) $j
  foreach($f in $files){[IO.File]::Move((Resolve-LFAvatarPath $dir $f.relative),(Join-Path $trash $f.filename))}
  @{trashed=$true;job=$Job;files=$files.Count}
 }
}
function Restore-LFVideoFromTrash($Root,$Id,$Job,$Confirm){
 if($Confirm -isnot [bool] -or !$Confirm){throw 'Confirm restoring the generated video.'}
 Invoke-LFTrashLocked $Root $Id {param($dir)
  Assert-LFTrashIdle $dir
  $q=Read-LFAvatarQueue $dir;if($Job -notin @($q.jobs)){throw 'Video not found.'}
  $trash=Get-LFVideoTrashPath $dir $Job;$manifest=Read-LFSharedJson (Join-Path $trash 'manifest.json')
  $j=Read-LFAvatarJob $dir $Job
  if($manifest.schema -ne 'lectureforge-video-trash-1' -or $manifest.job.id -ne $Job -or $j.stage -ne 'In Trash'){throw 'Invalid video Trash record. Files preserved.'}
  foreach($f in $manifest.files){
   if($f.relative -notlike "a/$Job/*" -or $f.filename -ne (Split-Path $f.relative -Leaf)){throw 'Invalid archived media path.'}
   $dest=Resolve-LFAvatarPath $dir $f.relative;$src=Join-Path $trash $f.filename
   if((Test-Path -LiteralPath $dest) -and (Test-Path -LiteralPath $src)){throw 'Restore would overwrite existing media. Files preserved.'}
   $existing=if(Test-Path -LiteralPath $dest){$dest}else{$src}
   if(!(Test-Path -LiteralPath $existing) -or (Get-FileHash -LiteralPath $existing).Hash -ne $f.sha256){throw 'Archived video hash mismatch. Files preserved.'}
  }
  foreach($f in $manifest.files){$src=Join-Path $trash $f.filename;if(Test-Path -LiteralPath $src){[IO.File]::Move($src,(Resolve-LFAvatarPath $dir $f.relative))}}
  Write-LFJson (Get-LFAvatarJobPath $dir $Job) $manifest.job
  # Keep the previous manifest as a receipt; a later archive uses a fresh directory.
  [IO.Directory]::Move($trash,($trash+'-restored-'+[guid]::NewGuid().ToString('N').Substring(0,8)))
  @{restored=$true;job=$Job}
 }
}
Export-ModuleMember -Function Get-LFTrashLectures,Get-LFTrashLecturePath,Move-LFLectureToTrash,Restore-LFLectureFromTrash,Move-LFVideoToTrash,Restore-LFVideoFromTrash
