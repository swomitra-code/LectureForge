$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'Narration.psm1')
function Test-LFCalibrationEnabled($Root){
 Test-Path (Join-Path (Get-LFRoot $Root) 'avatar-calibration-enabled.json')
}
function Get-LFCalibrationDirectory($Root,[string]$Look,[string]$Engine){
 if($Look -notmatch '^[a-fA-F0-9]{32}$' -or $Engine -notin @('avatar_iii','avatar_iv','avatar_v','heygen-avatar-6-turbo','heygen-avatar-6')){throw 'Invalid avatar calibration identity.'}
 Join-Path (Get-LFRoot $Root) ('Calibration/'+$Look.ToLowerInvariant()+'/'+$Engine)
}
function Get-LFCalibration($Root,$Look,$Engine){
 $dir=Get-LFCalibrationDirectory $Root $Look $Engine;$file=Join-Path $dir 'calibration.json'
 if(Test-Path -LiteralPath $file){
  $r=Read-LFSharedJson $file
  if($r.look -ne $Look -or $r.engine -ne $Engine -or $r.status -notin @('preview ready','calibrated') -or $r.sha256 -notmatch '^[A-Fa-f0-9]{64}$' -or $r.crop.width -lt 640 -or $r.crop.width -gt 1216 -or $r.crop.height*8 -ne $r.crop.width*7 -or $r.crop.x -lt 0 -or $r.crop.x+$r.crop.width -gt 1920 -or $r.crop.y -lt 0 -or $r.crop.y+$r.crop.height -gt 1080 -or -not(Test-Path -LiteralPath (Join-Path $dir ('preview-'+$r.sha256+'.mp4')))){throw 'Invalid calibration record. Regenerate a local calibration preview.'}
  return $r
 }
 if($Look -eq (Get-LFPreset).avatar.id -and $Engine -in @('avatar_iii','avatar_iv')){return @{look=$Look;engine=$Engine;status='legacy calibrated';crop=(Get-LFPreset).avatar.crop}}
 @{look=$Look;engine=$Engine;status='calibration required'}
}
function Get-LFCalibrationPlan($Root,$Snapshot){
 if(-not(Test-LFCalibrationEnabled $Root)){return @{enabled=$false;blocked=$false;items=@()}}
 $look=$Snapshot.avatar_preset.avatar.id
 $items=@(foreach($group in @($Snapshot.slides|Where-Object {$_.new_jobs -eq 1}|Group-Object {$_.engine.type})){
  $record=Get-LFCalibration $Root $look $group.Name
  @{engine=$group.Name;status=$record.status;count=$group.Count;blocked=($record.status -notin @('calibrated','legacy calibrated') -and $group.Count -gt 1)}
 })
 # Display all engines actually used in this lecture, including already-produced
 # slides. Keep the existing new-job authorization gate unchanged.
 $display=@(foreach($group in @($Snapshot.slides|Where-Object {$_.engine.type -in @('avatar_iii','avatar_iv','avatar_v','heygen-avatar-6-turbo','heygen-avatar-6')}|Group-Object {$_.engine.type})){
  $record=Get-LFCalibration $Root $look $group.Name
  @{look=$look;engine=$group.Name;status=$record.status;sha256=$record.sha256;slide_count=$group.Count;new_count=@($group.Group|Where-Object new_jobs -eq 1).Count}
 })
 @{enabled=$true;items=$items;display=$display;blocked=(@($items|Where-Object blocked).Count -gt 0)}
}
function Assert-LFCalibrationPlan($Root,$Snapshot){
 $plan=Get-LFCalibrationPlan $Root $Snapshot
 if($plan.blocked){throw 'Calibration required before batching: enable only one pilot slide per uncalibrated engine. Preview and approve its calibration before authorizing additional slides.'}
}
function Invoke-LFCalibrationAnalysis($Path,$Preferred){
 $python=Get-Command python.exe -ErrorAction SilentlyContinue
 if(-not $python){throw 'Automatic avatar calibration requires Python 3 (standard library only).'}
 $output=& $python.Source (Join-Path $PSScriptRoot 'AvatarCalibrate.py') $Path ([int]$Preferred.x) ([int]$Preferred.y) ([int]$Preferred.width) ([int]$Preferred.height)
 if($LASTEXITCODE){throw 'Automatic calibration could not verify safe framing. Existing video preserved; inspect the avatar before retrying local conversion.'}
 ($output -join '')|ConvertFrom-Json
}
function Save-LFCalibrationPreview($Root,$Look,$Engine,$Analysis,$Path,[string]$Hash){
 $dir=Get-LFCalibrationDirectory $Root $Look $Engine
 if((Get-FileHash -LiteralPath $Path).Hash -ne $Hash){throw 'Calibration preview hash mismatch.'}
 if($Analysis.method -ne 'alpha-head-silhouette-v1' -or $Analysis.samples.Count -ne 5){throw 'Missing calibration analysis.'}
 [void][IO.Directory]::CreateDirectory($dir)
 $mutex=[Threading.Mutex]::new($false,'Local\LFCal-'+(Get-LFTextHash $dir).Substring(0,24));$held=$false
 try{
  try{$held=$mutex.WaitOne(30000)}catch [Threading.AbandonedMutexException]{$held=$true}
  if(-not $held){throw 'Calibration storage busy.'}
  $old=Get-LFCalibration $Root $Look $Engine
  if($old.status -in @('calibrated','preview ready','legacy calibrated') -and $old.crop.x -eq $Analysis.crop.x -and $old.crop.y -eq $Analysis.crop.y -and $old.crop.width -eq $Analysis.crop.width -and $old.crop.height -eq $Analysis.crop.height){return $old}
  $preview=Join-Path $dir ('preview-'+$Hash+'.mp4')
  if(-not(Test-Path -LiteralPath $preview)){
   $tmp=$preview+'.'+[guid]::NewGuid().ToString('N')+'.tmp';[IO.File]::Copy($Path,$tmp,$false)
   if((Get-FileHash -LiteralPath $tmp).Hash -ne $Hash){Remove-Item -LiteralPath $tmp;throw 'Copied calibration preview failed verification.'}
   [IO.File]::Move($tmp,$preview)
  }
  $r=@{look=$Look;engine=$Engine;status='preview ready';crop=$Analysis.crop;sha256=$Hash;analysis=$Analysis;created_utc=[DateTime]::UtcNow.ToString('o')}
  Write-LFJson (Join-Path $dir 'calibration.json') $r
  $r
 }finally{if($held){$mutex.ReleaseMutex()};$mutex.Dispose()}
}
function Approve-LFCalibration($Root,$Look,$Engine,$Expected,[bool]$Confirm){
 if(-not $Confirm -or $Expected -notmatch '^[a-fA-F0-9]{64}$'){throw 'Confirm the displayed calibration preview.'}
 $dir=Get-LFCalibrationDirectory $Root $Look $Engine
 $mutex=[Threading.Mutex]::new($false,'Local\LFCal-'+(Get-LFTextHash $dir).Substring(0,24));$held=$false
 try{
  try{$held=$mutex.WaitOne(30000)}catch [Threading.AbandonedMutexException]{$held=$true}
  if(-not $held){throw 'Calibration storage busy.'}
  $r=Get-LFCalibration $Root $Look $Engine
  if($r.status -notin @('preview ready','calibrated') -or $r.sha256 -ne $Expected){throw 'Calibration changed. Refresh the preview.'}
  if((Get-FileHash -LiteralPath (Join-Path $dir ('preview-'+$r.sha256+'.mp4'))).Hash -ne $Expected){throw 'Calibration preview changed.'}
  $r.status='calibrated';$r|Add-Member NoteProperty approved_utc ([DateTime]::UtcNow.ToString('o')) -Force
  Write-LFJson (Join-Path $dir 'calibration.json') $r
  $r
 }finally{if($held){$mutex.ReleaseMutex()};$mutex.Dispose()}
}
function Get-LFCalibrationPreviewPath($Root,$Look,$Engine,$Hash){
 $r=Get-LFCalibration $Root $Look $Engine
 if($r.sha256 -ne $Hash -or $Hash -notmatch '^[A-Fa-f0-9]{64}$'){throw 'Preview has changed.'}
 Join-Path (Get-LFCalibrationDirectory $Root $Look $Engine) ('preview-'+$Hash+'.mp4')
}
Export-ModuleMember -Function *-LF*