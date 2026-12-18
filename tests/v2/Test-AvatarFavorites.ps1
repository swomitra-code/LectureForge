$ErrorActionPreference='Stop'
$repo=Split-Path (Split-Path $PSScriptRoot)
Import-Module (Join-Path $repo 'studio\AvatarPicker.psm1') -Force
$base=Join-Path ([IO.Path]::GetTempPath()) ('lf-avatar-prefs-'+[guid]::NewGuid().ToString('N'))
$a=Join-Path $base 'ProfileA';$b=Join-Path $base 'ProfileB'
$id='a'*32;$id2='b'*32;$script:checks=0
function Check($condition,$label){if(!$condition){throw "FAIL: $label"};$script:checks++;Write-Host "PASS: $label"}
try{
 $s=Get-LFAvatarPreferences $a;Check ($s.filter -eq 'all' -and $s.favorites.Count -eq 0) 'fresh profile shows all'
 $s=Update-LFAvatarPreferences $a @{operation='favorite';look_id=$id.ToUpperInvariant();favorite=$true}
 Check ($s.favorites.Count -eq 1 -and $s.favorites[0] -ceq $id) 'add and normalize look ID'
 $s=Update-LFAvatarPreferences $a @{operation='favorite';look_id=$id;favorite=$true}
 Check ($s.favorites.Count -eq 1) 'repeated star is idempotent'
 $s=Update-LFAvatarPreferences $a @{operation='favorite';look_id=$id2;favorite=$true}
 Check ($s.favorites.Count -eq 2) 'multiple favorites'
 $s=Update-LFAvatarPreferences $a @{operation='filter';filter='favorites'}
 Check ($s.filter -eq 'favorites' -and $s.favorites.Count -eq 2) 'filter saves without replacing favorites'
 Remove-Module AvatarPicker;Import-Module (Join-Path $repo 'studio\AvatarPicker.psm1') -Force
 $s=Get-LFAvatarPreferences $a;Check ($s.filter -eq 'favorites' -and $s.favorites.Count -eq 2) 'saved after reloading module'
 $s=Get-LFAvatarPreferences $b;Check ($s.filter -eq 'all' -and $s.favorites.Count -eq 0) 'new profile isolated'
 $s=Update-LFAvatarPreferences $b @{operation='favorite';look_id=$id2;favorite=$true}
 $s=Update-LFAvatarPreferences $a @{operation='favorite';look_id=$id2;favorite=$false}
 Check ($s.favorites.Count -eq 1 -and $s.favorites[0] -eq $id) 'remove star only'
 Check ((Get-LFAvatarPreferences $b).favorites[0] -eq $id2) 'other profile unchanged'
 $p=Join-Path $a 'avatar-preferences.json';$hash=(Get-FileHash $p).Hash
 foreach($u in @(@{operation='favorite';look_id='bad';favorite=$true},@{operation='favorite';look_id=$id;favorite='false'},@{operation='filter';filter='bad'},@{operation='delete'})){
  $failed=$false;try{Update-LFAvatarPreferences $a $u|Out-Null}catch{$failed=$true}
  Check ($failed -and (Get-FileHash $p).Hash -eq $hash) "invalid $($u.operation) declined without writes"
 }
 Check (@(Get-ChildItem $a -File).Count -eq 1) 'only preference file written'
 $s=Update-LFAvatarPreferences $a @{operation='favorite';look_id=$id;favorite=$false}
 Check ($s.favorites.Count -eq 0 -and $s.filter -eq 'favorites') 'empty favorites valid'
 Write-Host "PASS: $script:checks backend checks"
}finally{if(Test-Path $base){Remove-Item $base -Recurse -Force}}
