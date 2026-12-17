param([string]$Output='C:\LF-Version1-QA',[string]$Version='1.0.0-rc5')
$ErrorActionPreference='Stop'
if($Version -notmatch '^\d+\.\d+\.\d+(?:-[a-z0-9-]+)?$'){throw 'Invalid version.'}
$source=Split-Path $PSScriptRoot
$stage=Join-Path $Output ('stage-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($stage)
try{
 $files=@('Launch-Faculty.ps1','Start-Faculty.ps1','Start-LectureForge.ps1','faculty\Profiles.psm1','faculty\Readiness.psm1')
 $files+=@(Get-ChildItem (Join-Path $source 'studio') -File | Where-Object {$_.Extension -in '.ps1','.psm1' -and $_.Name -ne 'Invoke-Phase2A.ps1'} | ForEach-Object {'studio\'+$_.Name})
 $files+=@(Get-ChildItem (Join-Path $source 'studio\web') -File | Where-Object {$_.Extension -in '.js','.html','.css','.ico','.png','.webp'} | ForEach-Object {'studio\web\'+$_.Name})
 $files+=@(Get-ChildItem (Join-Path $source 'studio\presets') -File -Filter *.json | ForEach-Object {'studio\presets\'+$_.Name})
 $payload=Join-Path $stage 'payload'
 $entries=@(foreach($rel in $files){$from=Join-Path $source $rel;$to=Join-Path $payload $rel;[void][IO.Directory]::CreateDirectory((Split-Path $to));Copy-Item -LiteralPath $from -Destination $to
 if([IO.Path]::GetExtension($to) -in '.ps1','.psm1','.js','.json','.html','.css'){
  if(Select-String -LiteralPath $to -Pattern 'f04bc24f9fd7480885c266c4f1d71f98|PqwAVcrzgTuCTbgkDpWl|3425dc336b42484f86f2cd3ff404a14c|SKM-BLUE' -Quiet){throw "Personal preset reference found: $rel"}
 }
 [ordered]@{path=$rel;sha256=(Get-FileHash $to -Algorithm SHA256).Hash}
 })
 [ordered]@{version=$Version}|ConvertTo-Json -Compress|Set-Content (Join-Path $payload 'release-version.json') -Encoding UTF8
 $entries+=@([ordered]@{path='release-version.json';sha256=(Get-FileHash (Join-Path $payload 'release-version.json') -Algorithm SHA256).Hash})
 [ordered]@{schema='lectureforge-faculty-release-1';version=$Version;files=$entries}|ConvertTo-Json -Depth 5|Set-Content (Join-Path $stage 'release.json') -Encoding UTF8
 foreach($f in @('Install-Faculty.ps1','Install-Faculty-Gui.ps1','Install-LectureForge.cmd','FACULTY_QUICK_START.md')){Copy-Item -LiteralPath (Join-Path $PSScriptRoot $f) -Destination $stage}
 $zip=Join-Path $Output ('LectureForge-Faculty-'+$Version+'.zip')
 if(Test-Path $zip){throw 'Package already exists. Choose a new release version or output directory.'}
 Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zip
 Get-Item $zip|Select-Object FullName,Length
 Get-FileHash $zip -Algorithm SHA256
}finally{Remove-Item -LiteralPath $stage -Recurse -Force}



