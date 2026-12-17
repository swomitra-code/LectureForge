Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'Production.psm1')

# Logical catalog only: project IDs, approved assets, and source paths never change.
function Get-LFLibrary([string]$Root){
 $path=Join-Path (Get-LFRoot $Root) 'library-folders.json'
 if(-not (Test-Path -LiteralPath $path)){return [pscustomobject]@{schema='lectureforge-library-1';version=0;folders=@();assignments=@()}}
 $state=Read-LFSharedJson $path
 if($state.schema -ne 'lectureforge-library-1'){throw 'Unsupported lecture folder catalog. No project files were changed.'}
 $state
}
function Get-LFFolderName($Name){
 $label=([string]$Name).Trim()
 if($label.Length -lt 1 -or $label.Length -gt 80 -or $label -match '[\\/\x00-\x1f]' -or $label -in @('All lectures','Unfiled')){throw 'Use a folder name of 1-80 characters without slashes or reserved names.'}
 $label
}
function Update-LFLibrary([string]$Root,$Update){
 $root=Get-LFRoot $Root
 $sha=[Security.Cryptography.SHA256]::Create()
 try{$hash=([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($root.ToLowerInvariant())))).Replace('-','').Substring(0,24)}finally{$sha.Dispose()}
 $mutex=[Threading.Mutex]::new($false,('Local\LF-Library-'+$hash));$held=$false
 try{
  try{$held=$mutex.WaitOne(10000)}catch [Threading.AbandonedMutexException]{$held=$true}
  if(-not $held){throw 'Lecture folders are busy. Try again.'}
  $s=Get-LFLibrary $root
  if($null -eq $Update.version -or $s.version -ne $Update.version){throw 'Folders changed in another window. Refresh lectures and try again.'}
  $folders=@($s.folders);$assignments=@($s.assignments)
  switch([string]$Update.operation){
   'create' {
    $name=Get-LFFolderName $Update.name;$parent=[string]$Update.parent
    if($folders.Count -ge 500){throw 'Folder limit reached.'}
    $depth=0;$ancestor=$parent
    while($ancestor){$node=@($folders|Where-Object id -eq $ancestor);if($node.Count -ne 1){throw 'Parent folder was not found.'};$depth++;if($depth -ge 4){throw 'Folders can be nested up to four levels.'};$ancestor=[string]$node[0].parent}
    if(@($folders|Where-Object {$_.parent -eq $parent -and $_.name -eq $name}).Count){throw 'A folder with that name already exists here.'}
    $folders+= [pscustomobject]@{id=[guid]::NewGuid().ToString('N').Substring(0,12);name=$name;parent=$parent}
   }
   'rename' {
    $folder=@($folders|Where-Object id -eq ([string]$Update.id))
    if($folder.Count -ne 1){throw 'Folder was not found.'}
    $name=Get-LFFolderName $Update.name
    if(@($folders|Where-Object {$_.id -ne $folder[0].id -and $_.parent -eq $folder[0].parent -and $_.name -eq $name}).Count){throw 'A folder with that name already exists here.'}
    $folder[0].name=$name
   }
   'delete' {
    $id=[string]$Update.id
    if(@($folders|Where-Object id -eq $id).Count -ne 1){throw 'Folder was not found.'}
    if(@($folders|Where-Object parent -eq $id).Count -or @($assignments|Where-Object folder_id -eq $id).Count){throw 'Only empty folders can be deleted. Move lectures and remove empty subfolders first.'}
    $folders=@($folders|Where-Object id -ne $id)
   }
   'move' {
    $destination=[string]$Update.folder_id
    if($destination -and @($folders|Where-Object id -eq $destination).Count -ne 1){throw 'Destination folder was not found.'}
    $ids=@($Update.project_ids|ForEach-Object {[string]$_}|Select-Object -Unique)
    if(!$ids.Count -or $ids.Count -gt 1000){throw 'Choose 1-1000 lectures.'}
    $known=@(Get-LFProjects $root|ForEach-Object {$_.id})
    foreach($id in $ids){if($id -notmatch '^[a-f0-9]{12}$' -or $id -notin $known){throw 'A selected lecture was not found. No lectures were moved.'}}
    $assignments=@($assignments|Where-Object {$_.project_id -notin $ids})
    if($destination){foreach($id in $ids){$assignments+=[pscustomobject]@{project_id=$id;folder_id=$destination}}}
   }
   default {throw 'Unknown lecture folder action.'}
  }
  $result=[pscustomobject]@{schema='lectureforge-library-1';version=([int]$s.version+1);folders=@($folders);assignments=@($assignments)}
  [void][IO.Directory]::CreateDirectory($root)
  Write-LFJson (Join-Path $root 'library-folders.json') $result
  $result
 }finally{if($held){$mutex.ReleaseMutex()};$mutex.Dispose()}
}
Export-ModuleMember -Function Get-LFLibrary,Update-LFLibrary
