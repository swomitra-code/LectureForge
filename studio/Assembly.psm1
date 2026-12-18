$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'AvatarProduction.psm1')
function Read-LFAssembly($Dir){$file=Join-Path $Dir 'assembly.json';if(Test-Path $file){Read-LFSharedJson $file}else{[pscustomobject]@{schema='lectureforge-assembly-1';current=$null;last_success=$null;history=@()}}}
function Add-LFAssemblyEvent($Attempt,[string]$Stage,[int]$Slide=0,[string]$Message=''){
 if(-not ($Attempt.PSObject.Properties.Name -contains 'events')){$Attempt|Add-Member -NotePropertyName events -NotePropertyValue @()}
 $Attempt.events+=@{utc=[DateTime]::UtcNow.ToString('o');stage=$Stage;slide=$Slide;message=$Message}
}
function Read-LFPlacement($Dir){$file=Join-Path $Dir 'placement.json';if(Test-Path $file){Read-LFSharedJson $file}else{[pscustomobject]@{version=0;overrides=@()}}}
function Assert-LFPlacement($Placement,$Project){
 foreach($key in 'left','top','width','height'){if($null -eq $Placement.$key){throw "Missing placement $key"};$v=[double]$Placement.$key;if([double]::IsNaN($v) -or [double]::IsInfinity($v)){throw 'Placement must be finite.'}}
 if($Placement.left -lt 0 -or $Placement.top -lt 0 -or $Placement.width -le 0 -or $Placement.height -le 0 -or $Placement.width -gt .3 -or $Placement.height -gt .3 -or $Placement.left+$Placement.width -gt 1 -or $Placement.top+$Placement.height -gt 1){throw 'Avatar must be compact and inside the slide (maximum 30% width/height).'}
 $ratio=$Placement.width*$Project.source.width_emu/($Placement.height*$Project.source.height_emu)
 if([math]::Abs($ratio-640.0/560.0) -gt .002){throw 'Preserve the 640:560 avatar aspect ratio.'}
}
function Set-LFAssemblyPlacement($Root,$Id,[int]$Slide,$Placement,[int]$Expected){
 Invoke-LFNarrationLock $Root $Id {param($dir)
  $p=Read-LFProject $Root $Id;$v=Read-LFPlacement $dir
  if($v.version -ne $Expected){throw 'Placement changed in another window. Reload.'}
  if($Slide -notin $p.slides.number){throw 'Unknown slide.'}
  if($null -ne $Placement){Assert-LFPlacement $Placement $p}
  $v.overrides=@($v.overrides|Where-Object slide -ne $Slide)
  if($null -ne $Placement){$v.overrides+=@{slide=$Slide;placement=$Placement}}
  $v.version++;Write-LFJson (Join-Path $dir 'placement.json') $v
 }
}
# Apply one validated placement atomically to the enabled slide set. Excluded slides
# and, by default, custom overrides on other slides are retained.
function Set-LFAssemblyPlacementAll($Root,$Id,[int]$Slide,$Placement,[int]$Expected,[bool]$Preserve=$true){
 Invoke-LFNarrationLock $Root $Id {param($dir)
  $p=Read-LFProject $Root $Id;$v=Read-LFPlacement $dir
  if($v.version -ne $Expected){throw 'Placement changed in another window. Reload.'}
  $enabled=@($p.slides|Where-Object enabled)
  if($Slide -notin $enabled.number){throw 'Select an included slide.'}
  if($null -eq $Placement){throw 'Choose a valid placement.'}
  Assert-LFPlacement $Placement $p
  $targets=@(foreach($s in $enabled){
   $existing=@($v.overrides|Where-Object slide -eq $s.number).Count -gt 0 -or $null -ne $s.placement_override
   if($s.number -eq $Slide -or -not $Preserve -or -not $existing){[int]$s.number}
  })
  $v.overrides=@($v.overrides|Where-Object {$_.slide -notin $targets})
  foreach($number in $targets){$v.overrides+=@{slide=$number;placement=$Placement}}
  $v.version++;Write-LFJson (Join-Path $dir 'placement.json') $v
  @{saved=$true;applied=$targets.Count;preserved=$enabled.Count-$targets.Count;version=$v.version}
 }
}
function Get-LFVoiceAssemblyInputs($Root,$Id,$Dir){
 $p=Read-LFProject $Root $Id;$state=Read-LFNarrationFile $Dir
 $errors=@();$rows=@()
 $source=Join-Path $Dir 'source.pptx'
 if(-not (Test-Path $source) -or (Get-FileHash $source).Hash -ne $p.source.sha256){$errors+='Source PowerPoint missing or changed.'}
 if(@($p.slides.number|Group-Object|Where-Object Count -gt 1).Count){throw 'Duplicate authoritative slide numbers.'}
 foreach($s in $p.slides|Where-Object enabled){
  try{
   $r=Get-LFCurrentRevision $state $p $s
   if(-not $r -or -not $r.selected_take){throw 'Select a take for the current saved narration.'}
   if($r.script_sha256 -ne (Get-LFTextHash $s.script)){throw 'Narration script changed.'}
   $t=@($r.takes|Where-Object number -eq $r.selected_take)|Select-Object -First 1
   if(-not $t -or -not (Test-LFTake $Dir $t) -or -not $t.asset.decode_ok -or [double]$t.asset.duration_seconds -le 0 -or [double]::IsNaN([double]$t.asset.duration_seconds) -or [double]::IsInfinity([double]$t.asset.duration_seconds)){throw 'Selected narration missing, invalid or not ready.'}
   if([double]$t.asset.post_speech_silence_seconds -ne [double]$r.pause_seconds){throw 'Prepared pause mismatch.'}
   if($r.pause_seconds -gt 0 -and ([long]$t.asset.pause_samples -ne [long][math]::Round($r.pause_seconds*$t.asset.pause_sample_rate))){throw 'Pause samples mismatch.'}
   $path=Resolve-LFNarrationAsset $Dir $t.asset.path
   $rows+=@{slide=$s.number;take=$r.selected_take;revision=$r.id;attempt=$t.attempts[-1].id;script_sha256=$r.script_sha256;path=$path;sha256=$t.asset.sha256;duration_seconds=$t.asset.duration_seconds;preparation=@{post_speech_silence_seconds=$r.pause_seconds;pause_samples=$t.asset.pause_samples;sample_rate=$t.asset.pause_sample_rate}}
  }catch{$errors+="Slide $($s.number) - $($_.Exception.Message)"}
 }
 if(-not @($p.slides|Where-Object enabled).Count){$errors+='No enabled slides.'}
 $snapshot=@{mode='voice';project=$Id;source_sha256=$p.source.sha256;slides=$rows}
 @{mode='voice';ready=($errors.Count -eq 0);errors=$errors;binding=Get-LFTextHash (ConvertTo-LFCanonicalJson $snapshot);snapshot=$snapshot;project_name=$p.name}
}
function Get-LFAssemblyInputs($Root,$Id,$Dir,[string]$Mode='avatar'){
 if(-not $Mode){$Mode='avatar'}
 if($Mode -eq 'voice'){return Get-LFVoiceAssemblyInputs $Root $Id $Dir}
 if($Mode -ne 'avatar'){throw 'Unknown assembly mode.'}
 $p=Read-LFProject $Root $Id;$selection=Get-LFSelectionInputs $Root $Id $Dir -ForAssembly;$queue=Read-LFAvatarQueue $Dir;$placement=Read-LFPlacement $Dir
 $errors=@();$rows=@();$batch=$queue.batches|Select-Object -Last 1
 if(-not $batch){$errors+='No confirmed production batch.'}
 foreach($s in $selection.snapshot.slides){
  try{
   if($s.status -ne 'narration selected'){throw $s.status}
   $latest=@(foreach($jid in $queue.jobs){$job=Read-LFAvatarJob $Dir $jid;if($job.slide -eq $s.number){$job}})|Select-Object -Last 1
   if($latest.stage -eq 'In Trash'){throw 'avatar video is in Trash; restore it in Production before assembling'}
   $matches=@(foreach($jid in $queue.jobs){$j=Read-LFAvatarJob $Dir $jid;if($j.slide -eq $s.number -and $j.stage -eq 'Avatar Ready' -and -not $j.error -and -not $j.lease -and $j.validation.passed){$j}})
   if(-not $matches.Count){throw 'avatar not ready or unresolved exception'};$j=$matches[-1]
   $approval=Assert-LFAvatarArtifactAuthorization $Dir $j
   if($approval.project_id -ne $Id){throw 'Avatar authorization belongs to another project.'}
   $recordedEngine=Get-LFAvatarRecordedEngine $j $approval.snapshot
   if((ConvertTo-LFCanonicalJson $j.preset) -ne (ConvertTo-LFCanonicalJson $selection.snapshot.avatar_preset)){throw 'stale avatar generation binding'}
   if($j.take -ne $s.selected_take -or $j.row.selected_take -ne $s.selected_take -or $j.row.narration.sha256 -ne $s.narration.sha256 -or $j.validation.narration_sha256 -ne $s.narration.sha256 -or -not $j.validation.authoritative_audio_verified){throw 'stale avatar or audio binding'}
   if((ConvertTo-LFCanonicalJson $j.row.preparation) -ne (ConvertTo-LFCanonicalJson $s.preparation) -or -not $j.validation.pause_verified -or [double]$j.validation.prepared_pause_seconds -ne [double]$s.preparation.post_speech_silence_seconds){throw 'prepared pause binding mismatch'}
   $path=Resolve-LFAvatarPath $Dir $j.output_path
   if(-not (Test-Path $path) -or (Get-FileHash $path).Hash -ne $j.output_sha256 -or $j.validation.output_sha256 -ne $j.output_sha256){throw 'avatar missing or hash mismatch'}
   $override=@($placement.overrides|Where-Object slide -eq $s.number)|Select-Object -First 1
   $pos=if($override){$override.placement}elseif($s.placement_override){$s.placement_override}else{$p.preset.placement};Assert-LFPlacement $pos $p
   $rows+=@{engine=$recordedEngine;engine_label=if($recordedEngine){Get-LFAvatarEngineLabel $recordedEngine}else{'Unknown (legacy)'};media_use='historical verified reuse';slide=$s.number;take=$s.selected_take;job=$j.id;authorization=$j.authorization;path=$path;sha256=$j.output_sha256;narration=$s.narration;preparation=$s.preparation;placement=$pos;validation=$j.validation}
  }catch{$errors+="Slide $($s.number) - $($_.Exception.Message)"}
 }
 if(-not $selection.snapshot.slides.Count){$errors+='No enabled slides.'}
 $snapshot=@{project=$Id;source_sha256=$p.source.sha256;authorization=$selection.binding_sha256;placement_version=$placement.version;slides=$rows}
 @{ready=($errors.Count -eq 0);errors=$errors;binding=Get-LFTextHash (ConvertTo-LFCanonicalJson $snapshot);snapshot=$snapshot;placement=$placement;default_placement=$p.preset.placement;project_name=$p.name}
}
function Get-LFAssemblyReadiness($Root,$Id,[string]$Mode='avatar'){Invoke-LFNarrationLock $Root $Id {param($dir) $input=Get-LFAssemblyInputs $Root $Id $dir $Mode;$input.default_filename=Get-LFDefaultAssemblyFilename $input.project_name $Mode;$input}}
function Get-LFAssemblyStatus($Root,$Id){Invoke-LFNarrationLock $Root $Id {param($dir) Read-LFAssembly $dir}}
function Test-LFAssemblyOwner($Lease){if(-not $Lease){return $false};$p=Get-Process -Id $Lease.pid -ErrorAction SilentlyContinue;return ($p -and $p.StartTime.ToUniversalTime().Ticks.ToString() -eq $Lease.started)}
function Get-LFDefaultAssemblyFilename([string]$ProjectName,[string]$Mode='avatar'){
 $name=[regex]::Replace($ProjectName,'[^\p{L}\p{N} _-]','_').Trim()
 if(-not $name){$name='Lecture'}
 if($name.Length -gt 55){$name=$name.Substring(0,55)}
 $name+$(if($Mode -eq 'voice'){'_VOICE_ONLY.pptx'}else{'_RECORDING.pptx'})
}
function Resolve-LFAssemblyFilename([string]$Filename,[string]$ProjectName,[string]$Mode='avatar'){
 $name=$Filename.Trim()
 if(!$name){return Get-LFDefaultAssemblyFilename $ProjectName $Mode}
 if($name -match '[\\/:*?"<>|\x00-\x1f]' -or $name.EndsWith('.') -or $name -in '.','..'){throw 'Enter a file name only, without folders or Windows-invalid characters.'}
 if(!$name.EndsWith('.pptx',[StringComparison]::OrdinalIgnoreCase)){$name+='.pptx'}
 $stem=[IO.Path]::GetFileNameWithoutExtension($name)
 if(!$stem.Trim() -or $stem.EndsWith('.') -or $stem.EndsWith(' ') -or $stem -match '^(CON|PRN|AUX|NUL|COM[1-9\u00b9\u00b2\u00b3]|LPT[1-9\u00b9\u00b2\u00b3])(?:\.|$)'){throw 'Choose a valid, non-reserved PowerPoint file name.'}
 if($name.Length -gt 80){throw 'Choose a shorter file name (80 characters including .pptx maximum).'}
 return $name
}
function Resolve-LFAssemblyFolder([string]$Folder){
 $value=$Folder.Trim()
 if($value -notmatch '^(?:[A-Za-z]:[\\/]|\\\\[^\\/?*.][^\\/:*?"<>|]*\\[^\\/:*?"<>|]+)' -or $value -match '["<>|?*\x00-\x1f]' -or ($value.Substring(2) -match ':')){throw 'Choose an absolute Windows output folder.'}
 $full=[IO.Path]::GetFullPath($value)
 $pathRoot=[IO.Path]::GetPathRoot($full)
 if($full.Length -gt $pathRoot.Length){$full=$full.TrimEnd('\','/')}
 if($full.Length -gt 160){throw 'Choose a shorter output folder (160 characters maximum).'}
 if(Test-Path -LiteralPath $full -PathType Leaf){throw 'Choose a folder, not a file.'}
 return $full
}
function Get-LFOutputPreferences($Root){
 $path=Join-Path (Get-LFRoot $Root) 'output-preferences.json'
 if(Test-Path -LiteralPath $path){$state=Read-LFSharedJson $path;if($state.schema -ne 'lectureforge-output-preferences-1'){throw 'Unsupported output preferences.'};return $state}
 @{schema='lectureforge-output-preferences-1';default_folder=''}
}
function Set-LFOutputPreferences($Root,[string]$DefaultFolder){
 $root=Get-LFRoot $Root
 $folder=if(!$DefaultFolder.Trim()){''}else{Resolve-LFAssemblyFolder $DefaultFolder}
 $state=@{schema='lectureforge-output-preferences-1';default_folder=$folder}
 [void][IO.Directory]::CreateDirectory($root)
 Write-LFJson (Join-Path $root 'output-preferences.json') $state
 $state
}
function Request-LFAssembly($Root,$Id,$Expected,$Folder,[string]$Mode='avatar',[string]$Filename=''){
 Invoke-LFNarrationLock $Root $Id {param($dir)
  $a=Read-LFAssembly $dir
  if(-not $Mode){$Mode='avatar'}
  if($Mode -notin 'avatar','voice'){throw 'Unknown assembly mode.'}
  if(-not ([string]$Folder).Trim()){$Folder=(Get-LFOutputPreferences $Root).default_folder}
  if(-not $Folder){$Folder=Join-Path $dir 'output'}
  $folderPath=Resolve-LFAssemblyFolder $Folder
  $projectName=(Read-LFProject $Root $Id).name
  $fileName=Resolve-LFAssemblyFilename $Filename $projectName $Mode
  if($a.current -and $a.current.stage -notin 'Complete','Exception'){
   if($a.current.binding -ne $Expected -or $a.current.folder -ne $folderPath -or $a.current.filename -ne $fileName){throw 'Another assembly is already active. Wait for it to complete before changing the destination.'}
   return $a
  }
  $input=Get-LFAssemblyInputs $Root $Id $dir $Mode
  if(-not $input.ready){throw ($input.errors -join '; ')};if($Expected -ne $input.binding){throw 'Assembly inputs changed. Check readiness again.'}
  if($a.current -and $a.current.stage -eq 'Complete' -and $a.current.binding -eq $Expected -and $a.current.folder -eq $folderPath -and $a.current.filename -eq $fileName -and (Test-Path -LiteralPath $a.current.output) -and (Get-FileHash -LiteralPath $a.current.output).Hash -eq $a.current.output_sha256){return $a}
  $attempt=[guid]::NewGuid().ToString('N').Substring(0,8);$attemptDir=Join-Path $dir "r/$attempt";[void][IO.Directory]::CreateDirectory($attemptDir)
  Write-LFImmutableJson (Join-Path $attemptDir 'input.json') $input.snapshot
  if($a.current){$a.history+=,$a.current}
  $a.current=[pscustomobject]@{id=$attempt;binding=$Expected;stage='Queued';slide=0;total=$input.snapshot.slides.Count;folder=$folderPath;mode=$Mode;filename=$fileName;output=$null;output_sha256=$null;error=$null;lease=$null;events=@();created_utc=[DateTime]::UtcNow.ToString('o')}
  Add-LFAssemblyEvent $a.current 'Readiness validated' 0 ($input.snapshot.slides.Count.ToString()+' slides ready')
  Add-LFAssemblyEvent $a.current 'Assembly request accepted'
  Write-LFJson (Join-Path $dir 'assembly.json') $a;$a
 }
}
function Start-LFAssemblyTask($Root){
 foreach($p in Get-LFProjects $Root){
  $task=Invoke-LFNarrationLock $Root $p.id {param($dir)
   $a=Read-LFAssembly $dir;$c=$a.current;if(-not $c -or $c.stage -in 'Complete','Exception'){return}
   if($c.lease){if(Test-LFAssemblyOwner $c.lease){return};$c.stage='Exception';$c.error='Local assembly interrupted. Retry Assembly creates a fresh derivative; prior outputs are preserved.';$c.lease=$null;Write-LFJson (Join-Path $dir 'assembly.json') $a;return}
   if($c.stage -ne 'Queued'){return};$c.lease=@{pid=$PID;started=(Get-Process -Id $PID).StartTime.ToUniversalTime().Ticks.ToString()};Write-LFJson (Join-Path $dir 'assembly.json') $a
   @{id=$p.id;attempt=$c.id}
  }
  if($task){return $task}
 }
}
function Open-LFRecording($Root,$Id,$Kind){
 $state=Get-LFAssemblyStatus $Root $Id;$s=$state.last_success
 if(-not $s -or -not (Test-Path -LiteralPath $s.output) -or (Get-FileHash -LiteralPath $s.output).Hash -ne $s.output_sha256){throw 'No intact validated Recording PowerPoint is available.'}
 if($Kind -eq 'deck'){Start-Process -FilePath $s.output}elseif($Kind -eq 'folder'){Start-Process explorer.exe -ArgumentList ('"'+(Split-Path $s.output)+'"')}else{throw 'Unknown open action.'}
 @{opened=$true;path=$s.output}
}
Export-ModuleMember -Function *-LF*
