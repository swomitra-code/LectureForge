$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'Authorization.psm1')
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
   $items+=@{id=[string]$look.id;name=$name;type=[string]$look.avatar_type;status=[string]$look.status;orientation=[string]$look.preferred_orientation;preview=$preview;selectable=($look.status -eq 'completed' -and $look.preferred_orientation -eq 'landscape' -and 'avatar_iv' -in $look.supported_api_engines -and 'avatar_iii' -in $look.supported_api_engines)}
  }
  if(-not $r.has_more){return @($items)}
  if(-not $r.next_token -or $r.next_token -eq $cursor){throw 'HeyGen avatar pagination returned an invalid cursor.'}
  $cursor=[string]$r.next_token
 }
 throw 'HeyGen avatar list exceeded the safe pagination limit.'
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
function Get-LFAvatarPicker($Root,$Id){
 $looks=@(Get-LFPrivateAvatarLooks $Root)
 Invoke-LFProjectLock $Root $Id {param($dir)
  $p=Read-LFProject $Root $Id
  @{looks=$looks;selected_id=$p.preset.avatar.id;selected_name=$p.preset.avatar.name;locked=(Test-LFAvatarChoiceLocked $dir);version=$p.version}
 }
}
function Set-LFProjectAvatar($Root,$Id,[int]$Version,[string]$LookId){
 if($LookId -notmatch '^[a-fA-F0-9]{32}$'){throw 'Invalid HeyGen look ID.'}
 $looks=@(Get-LFPrivateAvatarLooks $Root)
 $look=@($looks|Where-Object id -eq $LookId)|Select-Object -First 1
 if(-not $look -or -not $look.selectable){throw 'Choose a completed landscape avatar supporting Avatar III and IV from your account.'}
 Invoke-LFProjectLock $Root $Id {param($dir)
  $p=Read-LFProject $Root $Id
  if($p.version -ne $Version){throw 'Project changed in another window. Refresh before choosing an avatar.'}
  if($p.preset.avatar.id -eq $LookId -and ($LookId -ne '3425dc336b42484f86f2cd3ff404a14c' -or $p.preset.avatar.crop.x -eq 640 -or (Test-LFAvatarChoiceLocked $dir))){return $p}
  if(Test-LFAvatarChoiceLocked $dir){throw 'Avatar is locked because production has been authorized or media already exists. Choose a new lecture for a different avatar.'}
  $base=Get-LFPreset
  $p.preset.avatar.id=$look.id
  $p.preset.avatar.crop=$base.avatar.crop
  if($look.id -eq '3425dc336b42484f86f2cd3ff404a14c'){$p.preset.avatar.crop.x=640;$p.preset.avatar.crop.y=150}
  if($p.engine_selection){$p.PSObject.Properties.Remove('engine_selection')}
  $p.preset.avatar.name=if($look.id -eq $base.avatar.id){$base.avatar.name}else{$look.name}
  $choice=[pscustomobject]@{id=$look.id;name=$p.preset.avatar.name;status='completed';orientation='landscape';engines=@('avatar_iii','avatar_iv')}
  $p|Add-Member NoteProperty avatar_choice $choice -Force
  Assert-LFSupportedAvatarPreset (Get-LFAvatarPreset $p) $p
  $p.version++;Write-LFJson (Join-Path $dir 'project.json') $p
  $p
 }
}
function Get-LFEngineSettings($Root,$Id){
 Invoke-LFProjectLock $Root $Id {param($dir)
  $p=Read-LFProject $Root $Id
  $cfg=if($p.engine_selection){$p.engine_selection}else{@{intro='avatar_iv';body='avatar_iii';overrides=@()}}
  @{version=$p.version;locked=(Test-LFAvatarChoiceLocked $dir);available=@(Get-LFEngineOptions $p);settings=$cfg;slides=@($p.slides|ForEach-Object {@{number=$_.number;title=$_.title}})}
 }
}
function Set-LFEngineSettings($Root,$Id,[int]$Version,$Settings){
 Invoke-LFProjectLock $Root $Id {param($dir)
  $p=Read-LFProject $Root $Id
  if($p.version -ne $Version){throw 'Project changed. Refresh engine settings.'}
  if(Test-LFAvatarChoiceLocked $dir){throw 'Engines locked after paid authorization or media generation.'}
  $available=@(Get-LFEngineOptions $p)
  if($Settings.intro -notin $available -or $Settings.body -notin $available){throw 'Choose an engine validated for this avatar.'}
  $seen=@{};$overrides=@(foreach($o in $Settings.overrides){if([string]$o.number -notmatch '^[1-9][0-9]*$' -or $o.number -notin $p.slides.number -or $seen.ContainsKey([int]$o.number) -or $o.engine -notin $available){throw 'Invalid slide engine override.'};$seen[[int]$o.number]=$true;@{number=[int]$o.number;engine=[string]$o.engine}})
  $p|Add-Member NoteProperty engine_selection ([pscustomobject]@{intro=[string]$Settings.intro;body=[string]$Settings.body;overrides=$overrides}) -Force
  $p.version++;Write-LFJson (Join-Path $dir 'project.json') $p
  $p
 }
}
Export-ModuleMember -Function Get-LFPrivateAvatarLooks,Get-LFAvatarPicker,Set-LFProjectAvatar,Test-LFAvatarChoiceLocked,Get-LFEngineSettings,Set-LFEngineSettings
