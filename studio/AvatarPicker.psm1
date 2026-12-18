$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'Authorization.psm1')
Import-Module (Join-Path $PSScriptRoot 'AvatarCalibration.psm1')
function Get-LFPrivateAvatarLooks($Root){
 $policy=Join-Path (Get-LFRoot $Root) 'avatar-policy.json'
 if((Test-Path $policy) -and (Get-Content $policy -Raw|ConvertFrom-Json).provider_calls_enabled -eq $false){throw 'HeyGen access disabled for this runtime.'}
 if(-not $env:HEYGEN_API_KEY){throw 'HEYGEN_API_KEY unavailable.'}
 $items=@();$cursor=$null;$seen=@{}
 for($page=0;$page -lt 20;$page++){
  $uri='https://api.heygen.com/v3/avatars/looks?ownership=private&limit=50'
  if($cursor){$uri+='&token='+[uri]::EscapeDataString($cursor)}
  try{$r=Invoke-RestMethod -Method Get -Uri $uri -Headers @{'x-api-key'=$env:HEYGEN_API_KEY} -UseBasicParsing -TimeoutSec 20}catch{throw 'Could not retrieve your HeyGen avatars. Try Refresh again.'}
  foreach($look in @($r.data)){
   if(-not $look -or [string]$look.id -notmatch '^[a-fA-F0-9]{32}$' -or $seen.ContainsKey([string]$look.id)){continue}
   $seen[[string]$look.id]=$true
   $preview=$null;$u=$null
   if([uri]::TryCreate([string]$look.preview_image_url,[UriKind]::Absolute,[ref]$u) -and $u.Scheme -eq 'https' -and $u.Host -in @('resource2.heygen.ai','files2.heygen.ai') -and $u.IsDefaultPort -and -not $u.UserInfo){$preview=$u.AbsoluteUri}
   $name=[string]$look.name
   if([string]::IsNullOrWhiteSpace($name)){$name=[string]$look.id}
   $items+=@{id=[string]$look.id;name=$name;group_id=[string]$look.group_id;type=[string]$look.avatar_type;status=[string]$look.status;orientation=[string]$look.preferred_orientation;preview=$preview;engines=@(@('avatar_iv','avatar_iii','avatar_v','heygen-avatar-6-turbo','heygen-avatar-6')|Where-Object {$_ -in $look.supported_api_engines});selectable=($look.status -eq 'completed' -and $look.preferred_orientation -eq 'landscape' -and 'avatar_iv' -in $look.supported_api_engines -and 'avatar_iii' -in $look.supported_api_engines)}
  }
  if(-not $r.has_more){return @($items)}
  if(-not $r.next_token -or $r.next_token -eq $cursor){throw 'HeyGen avatar pagination returned an invalid cursor.'}
  $cursor=[string]$r.next_token
 }
 throw 'HeyGen avatar list exceeded the safe pagination limit.'
}
# HeyGen's renamed identity/group can differ from its historical look name.
# Keep these presentation-only labels out of immutable authorization bindings.
function Get-LFPrivateAvatarGroupNames(){
 $names=@{};$cursor=$null
 for($page=0;$page -lt 20;$page++){
  $uri='https://api.heygen.com/v3/avatars?ownership=private&limit=50'
  if($cursor){$uri+='&token='+[uri]::EscapeDataString($cursor)}
  $r=Invoke-RestMethod -Method Get -Uri $uri -Headers @{'x-api-key'=$env:HEYGEN_API_KEY} -UseBasicParsing -TimeoutSec 20
  foreach($group in @($r.data)){if($group.id -and $group.name){$names[[string]$group.id]=[string]$group.name}}
  if(-not $r.has_more){return $names}
  if(-not $r.next_token -or $r.next_token -eq $cursor){throw 'Invalid avatar group pagination.'}
  $cursor=[string]$r.next_token
 }
 throw 'Avatar group list exceeded the safe pagination limit.'
}
function Test-LFAvatarChoiceLocked($Dir){
 # Once paid authorization exists, retain the original look for that lecture.
 $approval=Join-Path $Dir 'approvals';$jobs=Join-Path $Dir 'a'
 if((Test-Path $approval) -and @(Get-ChildItem $approval -Filter '*.authorization.json' -File).Count){return $true}
 if((Test-Path $jobs) -and @(Get-ChildItem $jobs -Filter job.json -File -Recurse).Count){return $true}
 if(Test-Path (Join-Path $Dir 'avatars.json')){return $true}
 if(Test-Path (Join-Path $Dir 'assembly.json')){return $true}
 return $false
}
# Favorites belong to this runtime/profile, not to a provider account or a lecture.
function Get-LFAvatarPreferences($Root){
 $path=Join-Path (Get-LFRoot $Root) 'avatar-preferences.json'
 if(!(Test-Path -LiteralPath $path)){return @{schema='lectureforge-avatar-preferences-1';favorites=@();filter='all'}}
 $state=Read-LFSharedJson $path
 if($state.schema -ne 'lectureforge-avatar-preferences-1' -or $state.filter -notin 'all','favorites' -or @($state.favorites).Count -gt 1000 -or @($state.favorites|Where-Object {$_ -notmatch '^[a-fA-F0-9]{32}$'}).Count){throw 'Avatar preferences are invalid. No avatar settings were changed.'}
 @{schema=$state.schema;favorites=@($state.favorites|ForEach-Object {$_.ToLowerInvariant()}|Select-Object -Unique);filter=$state.filter}
}
function Update-LFAvatarPreferences($Root,$Update){
 $root=Get-LFRoot $Root
 $sha=[Security.Cryptography.SHA256]::Create()
 try{$hash=([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($root.ToLowerInvariant())))).Replace('-','').Substring(0,24)}finally{$sha.Dispose()}
 $mutex=[Threading.Mutex]::new($false,('Local\LF-AvatarPrefs-'+$hash));$held=$false
 try{
  try{$held=$mutex.WaitOne(10000)}catch [Threading.AbandonedMutexException]{$held=$true}
  if(!$held){throw 'Avatar favorites are busy. Try again.'}
  $s=Get-LFAvatarPreferences $root
  switch([string]$Update.operation){
   'favorite'{
    $id=[string]$Update.look_id
    if($id -notmatch '^[a-fA-F0-9]{32}$' -or $Update.favorite -isnot [bool]){throw 'Choose a valid avatar look and favorite state.'}
    $id=$id.ToLowerInvariant()
    $s.favorites=@($s.favorites|Where-Object {$_ -ne $id})
    if($Update.favorite){$s.favorites+=,$id}
    if($s.favorites.Count -gt 1000){throw 'Avatar favorites limit reached.'}
   }
   'filter'{if($Update.filter -notin 'all','favorites'){throw 'Choose All avatars or Favorites only.'};$s.filter=[string]$Update.filter}
   default{throw 'Unknown avatar preference action.'}
  }
  [void][IO.Directory]::CreateDirectory($root)
  Write-LFJson (Join-Path $root 'avatar-preferences.json') $s
  $s
 }finally{if($held){$mutex.ReleaseMutex()};$mutex.Dispose()}
}
function Get-LFAvatarPicker($Root,$Id){
 $looks=@(Get-LFPrivateAvatarLooks $Root)
 $groupNamesSynced=$true
 try{$groups=Get-LFPrivateAvatarGroupNames;foreach($look in $looks){$look.group_name=$groups[[string]$look.group_id]}}catch{$groupNamesSynced=$false}
 Invoke-LFProjectLock $Root $Id {param($dir)
  $p=Read-LFProject $Root $Id
  if(Test-LFCalibrationEnabled $Root){foreach($look in $looks){$look.calibration=@(foreach($e in $look.engines){Get-LFCalibration $Root $look.id $e})}}
  @{looks=$looks;preferences=(Get-LFAvatarPreferences $Root);group_names_synced=$groupNamesSynced;selected_id=$p.preset.avatar.id;selected_name=$p.preset.avatar.name;locked=(Test-LFAvatarChoiceLocked $dir);version=$p.version}
 }
}
function Set-LFVerifiedAvatarOnProject($Project,$Look){
 if(-not $Look -or -not $Look.selectable -or [string]$Look.id -notmatch '^[a-fA-F0-9]{32}$'){throw 'Choose a completed landscape avatar supporting Avatar III and IV from your account.'}
 $base=Get-LFPreset
 $Project.preset.avatar.id=$Look.id
 $Project.preset.avatar.crop=$base.avatar.crop
 if($Look.id -eq '3425dc336b42484f86f2cd3ff404a14c'){$Project.preset.avatar.crop.x=640;$Project.preset.avatar.crop.y=150}
 if($Project.engine_selection){$Project.PSObject.Properties.Remove('engine_selection')}
 $Project.preset.avatar.name=if($Look.id -eq $base.avatar.id){$base.avatar.name}else{$Look.name}
 $engines=@(@('avatar_iv','avatar_iii','avatar_v','heygen-avatar-6-turbo','heygen-avatar-6')|Where-Object {$_ -in $Look.engines})
 $verified='avatar_iv' -in $engines -and 'avatar_iii' -in $engines
 if(-not $verified){$engines=@('avatar_iv','avatar_iii')}
 $choice=[pscustomobject]@{id=$Look.id;name=$Project.preset.avatar.name;status='completed';orientation='landscape';engines=@($engines);engines_verified=$verified}
 $Project|Add-Member NoteProperty avatar_choice $choice -Force
 Assert-LFSupportedAvatarPreset (Get-LFAvatarPreset $Project) $Project
}
function Resolve-LFPrivateAvatarLook($Root,[string]$LookId){
 if($LookId -notmatch '^[a-fA-F0-9]{32}$'){throw 'Invalid HeyGen look ID.'}
 $look=@(Get-LFPrivateAvatarLooks $Root|Where-Object id -eq $LookId)|Select-Object -First 1
 if(-not $look -or -not $look.selectable){throw 'Choose a completed landscape avatar supporting Avatar III and IV from your account.'}
 $look
}
function Set-LFProjectAvatar($Root,$Id,[int]$Version,[string]$LookId){
 $look=Resolve-LFPrivateAvatarLook $Root $LookId
 Invoke-LFProjectLock $Root $Id {param($dir)
  $p=Read-LFProject $Root $Id
  if($p.version -ne $Version){throw 'Project changed in another window. Refresh before choosing an avatar.'}
  if($p.preset.avatar.id -eq $LookId -and ($LookId -ne '3425dc336b42484f86f2cd3ff404a14c' -or $p.preset.avatar.crop.x -eq 640 -or (Test-LFAvatarChoiceLocked $dir))){return $p}
  if(Test-LFAvatarChoiceLocked $dir){throw 'Existing production is protected. Create a new avatar version instead.'}
  Set-LFVerifiedAvatarOnProject $p $look
  $p.version++;Write-LFJson (Join-Path $dir 'project.json') $p
  $p
 }
}
# New immutable production identity: preserve verified local narration, never copy
# authorization, avatar jobs, receipts, or assembly state. Publish only after all
# files are verified so the worker cannot see a partially constructed project.
function New-LFAvatarVersionFromLook($Root,$Id,[int]$Version,$Look,[string]$ComparisonEngine=''){
 Invoke-LFProjectLock $Root $Id {param($dir)
  $p=Read-LFProject $Root $Id
  if($p.version -ne $Version){throw 'Project changed in another window. Refresh before creating an avatar version.'}
  if(-not (Test-LFAvatarChoiceLocked $dir)){throw 'This lecture has no prior production. Choose the avatar directly instead.'}
  if($ComparisonEngine){
   if($ComparisonEngine -notin @(Get-LFEngineOptions $p)){throw 'Choose an engine verified for this avatar.'}
   $enabled=@($p.slides|Where-Object enabled)
   if(!$enabled.Count){throw 'Include a slide before creating an engine comparison.'}
   if(!@($enabled|Where-Object {(Get-LFAvatarEngine $_.number $p).type -ne $ComparisonEngine}).Count){throw 'The included slides already use this engine. Choose a different engine.'}
  }elseif($p.preset.avatar.id -eq $Look.id){throw 'Choose a different avatar for the new version.'}
  $originalName=$p.name
  $sourceState=Read-LFNarrationFile $dir
  $newId=[guid]::NewGuid().ToString('N').Substring(0,12)
  $destination=Get-LFProjectPath $Root $newId
  $stage=$destination+'.staging'
  if((Test-Path -LiteralPath $destination) -or (Test-Path -LiteralPath $stage)){throw 'Avatar version destination already exists.'}
  [void][IO.Directory]::CreateDirectory($stage)
  try{
   $source=Join-Path $stage 'source.pptx'
   [IO.File]::Copy((Join-Path $dir 'source.pptx'),$source,$false)
   if((Get-FileHash -LiteralPath $source).Hash -ne $p.source.sha256){throw 'Copied PowerPoint hash mismatch.'}
   $revisions=@()
   foreach($s in $p.slides){
    $r=Get-LFCurrentRevision $sourceState $p $s
    if(-not $r){continue}
    $takes=@()
    foreach($t in @($r.takes)){
     if($t.state -ne 'ready'){continue}
     if(-not (Test-LFTake $dir $t)){if($r.selected_take -eq $t.number){throw "Slide $($s.number) selected narration is missing or changed."};continue}
     $src=Resolve-LFNarrationAsset $dir $t.asset.path
     $dst=Resolve-LFNarrationAsset $stage $t.asset.path
     [void][IO.Directory]::CreateDirectory((Split-Path $dst))
     [IO.File]::Copy($src,$dst,$false)
     if((Get-FileHash -LiteralPath $dst).Hash -ne $t.asset.sha256){throw "Slide $($s.number) narration copy hash mismatch."}
     $aid=($t.asset.path -split '/')[2]
     $rawPath="n/$($r.id)/$aid/raw.mp3"
     $raw=Resolve-LFNarrationAsset $dir $rawPath
     if(Test-Path -LiteralPath $raw){[IO.File]::Copy($raw,(Resolve-LFNarrationAsset $stage $rawPath),$false)}
     # A new version imports audio, not billable request history or queued attempts.
     $attempt=[pscustomobject]@{id=$aid;state='ready';queued_utc=$null;submitted_utc=$null;finished_utc=[DateTime]::UtcNow.ToString('o');owner_pid=0;owner_start=$null;error=$null;raw_path=$rawPath;provider='ElevenLabs';imported_from_project=$Id}
     $takes+= [pscustomobject]@{number=$t.number;state='ready';asset=$t.asset;attempts=@($attempt)}
    }
    if($r.selected_take -and $r.selected_take -notin @($takes.number)){throw "Slide $($s.number) selected narration is not verified and ready."}
    if(-not $takes.Count){continue}
    $r.slide_id="$newId/$($s.number)"
    $r.script_revision=1
    $r.takes=$takes
    if($r.PSObject.Properties.Name -contains 'takes_legacy'){$r.PSObject.Properties.Remove('takes_legacy')}
    $revisions+=$r
   }
   if($ComparisonEngine){
    # Retain the exact avatar preset and visual placement; only vary the engine.
    $p|Add-Member NoteProperty engine_selection ([pscustomobject]@{intro=$ComparisonEngine;body=$ComparisonEngine;overrides=@()}) -Force
    $suffix=' - '+(Get-LFAvatarEngineLabel @{type=$ComparisonEngine})+' comparison'
    $placement=Join-Path $dir 'placement.json'
    if(Test-Path -LiteralPath $placement){
     $placementCopy=Join-Path $stage 'placement.json'
     [IO.File]::Copy($placement,$placementCopy,$false)
     if((Get-FileHash -LiteralPath $placementCopy).Hash -ne (Get-FileHash -LiteralPath $placement).Hash){throw 'Copied avatar placement hash mismatch.'}
    }
   }else{
    Set-LFVerifiedAvatarOnProject $p $Look
    $label=if($Look.display_name){[string]$Look.display_name}else{[string]$Look.name}
    $suffix=' - Avatar '+$label
   }
   if($suffix.Length -gt 75){$suffix=$suffix.Substring(0,75)}
   if($originalName.Length+$suffix.Length -gt 120){$originalName=$originalName.Substring(0,120-$suffix.Length)}
   $p.id=$newId;$p.name=$originalName+$suffix;$p.version=1;$p.created_utc=[DateTime]::UtcNow.ToString('o')
   $p.recording=$null;$p.provider_calls=0;$p.stage='project setup'
   $p|Add-Member NoteProperty output_mode 'avatar' -Force
   $p|Add-Member NoteProperty avatar_version_of $Id -Force
   if($ComparisonEngine){$p|Add-Member NoteProperty engine_comparison_of $Id -Force}
   Write-LFJson (Join-Path $stage 'narration.json') @{schema='lectureforge-narration-1';revisions=@($revisions);intent_revision=0}
   Write-LFJson (Join-Path $stage 'project.json') $p
   [IO.Directory]::Move($stage,$destination)
   $p
  }finally{
   if(Test-Path -LiteralPath $stage){Remove-Item -LiteralPath $stage -Recurse -Force}
  }
 }
}
function New-LFAvatarVersion($Root,$Id,[int]$Version,[string]$LookId){
 $look=Resolve-LFPrivateAvatarLook $Root $LookId
 try{$groups=Get-LFPrivateAvatarGroupNames;$group=$groups[[string]$look.group_id];if($group -and $group -ne $look.name){$look.display_name=$group+' - '+$look.name}}catch{} # display metadata only
 New-LFAvatarVersionFromLook $Root $Id $Version $look
}
function New-LFEngineVersion($Root,$Id,[int]$Version,[string]$Engine){
 if(!$Engine){throw 'Choose a comparison engine.'}
 New-LFAvatarVersionFromLook $Root $Id $Version $null $Engine
}
function Get-LFEngineSettings($Root,$Id){
 $initial=Invoke-LFProjectLock $Root $Id {param($dir)
  $p=Read-LFProject $Root $Id
  @{id=$p.preset.avatar.id;version=$p.version;locked=(Test-LFAvatarChoiceLocked $dir)}
 }
 $look=$null;$sync='locked'
 if(-not $initial.locked){
  try{$look=Resolve-LFPrivateAvatarLook $Root $initial.id;$sync='current'}catch{$sync='unavailable'}
 }
 Invoke-LFProjectLock $Root $Id {param($dir)
  $p=Read-LFProject $Root $Id;$locked=Test-LFAvatarChoiceLocked $dir
  if($locked){$sync='locked'}
  elseif($look -and $initial.version -eq $p.version -and $look.id -eq $p.preset.avatar.id){
   $engines=@($look.engines)
   if('avatar_iv' -in $engines -and 'avatar_iii' -in $engines){
    $choice=[pscustomobject]@{id=$look.id;name=$p.preset.avatar.name;status='completed';orientation='landscape';engines=$engines;engines_verified=$true}
    # Metadata-only refresh: never change source, narration, avatar preset, queued
    # work or authorization. Project version remains unchanged for unsaved UI edits.
    if((ConvertTo-LFCanonicalJson $p.avatar_choice) -ne (ConvertTo-LFCanonicalJson $choice)){
     $p|Add-Member NoteProperty avatar_choice $choice -Force
     Write-LFJson (Join-Path $dir 'project.json') $p
    }
   }else{$sync='unavailable'}
  }elseif($look){$sync='changed'}
  $cfg=if($p.engine_selection){$p.engine_selection}else{@{intro='avatar_iv';body='avatar_iii';overrides=@()}}
  $calibrated=$p.preset.avatar.id -in @((Get-LFPreset).avatar.id,'3425dc336b42484f86f2cd3ff404a14c')
  $available=@(Get-LFEngineOptions $p)
  $comparisonEngines=@(if($locked){foreach($e in $available){if(@($p.slides|Where-Object {$_.enabled -and (Get-LFAvatarEngine $_.number $p).type -ne $e}).Count){$e}}})
  @{version=$p.version;locked=$locked;available=$available;comparison_engines=$comparisonEngines;settings=$cfg;slides=@($p.slides|ForEach-Object {@{number=$_.number;title=$_.title}});catalog_status=$sync;calibration=@(if(Test-LFCalibrationEnabled $Root){foreach($e in Get-LFEngineOptions $p){Get-LFCalibration $Root $p.preset.avatar.id $e}});crop_calibrated=$calibrated;turbo_crop_calibrated=($p.preset.avatar.id -eq 'bc8b2a066d92486389f54c87560104e8')}
 }
}
function Set-LFEngineSettings($Root,$Id,[int]$Version,$Settings){
 Invoke-LFProjectLock $Root $Id {param($dir)
  $p=Read-LFProject $Root $Id
  if($p.version -ne $Version){throw 'Project changed. Refresh engine settings.'}
  if(Test-LFAvatarChoiceLocked $dir){throw 'Engines locked after paid authorization or media generation.'}
  $available=@(Get-LFEngineOptions $p)
  if($Settings.intro -notin $available -or $Settings.body -notin $available){throw 'Choose an engine available for this avatar.'}
  $seen=@{};$overrides=@(foreach($o in $Settings.overrides){if([string]$o.number -notmatch '^[1-9][0-9]*$' -or $o.number -notin $p.slides.number -or $seen.ContainsKey([int]$o.number) -or $o.engine -notin $available){throw 'Invalid slide engine override.'};$seen[[int]$o.number]=$true;@{number=[int]$o.number;engine=[string]$o.engine}})
  $p|Add-Member NoteProperty engine_selection ([pscustomobject]@{intro=[string]$Settings.intro;body=[string]$Settings.body;overrides=$overrides}) -Force
  $p.version++;Write-LFJson (Join-Path $dir 'project.json') $p
  $p
 }
}
Export-ModuleMember -Function Get-LFPrivateAvatarLooks,Get-LFAvatarPreferences,Update-LFAvatarPreferences,Get-LFAvatarPicker,Set-LFProjectAvatar,New-LFAvatarVersion,Test-LFAvatarChoiceLocked,Get-LFEngineSettings,Set-LFEngineSettings,New-LFEngineVersion
