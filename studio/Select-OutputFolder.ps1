param([string]$ProjectDirectory)
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'Production.psm1') -Force
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
. (Join-Path $PSScriptRoot 'PickerOwner.ps1')
$file=Join-Path $ProjectDirectory 'folder-choice.json'
$mutex=[Threading.Mutex]::new($false,('Local\LF-Folder-'+[IO.Path]::GetFileName($ProjectDirectory)));$held=$false
$dialog=$null;$owner=$null
try{
 $held=$mutex.WaitOne(0);if(-not $held){exit}
 Write-LFJson $file @{state='choosing'}
 $dialog=New-Object Windows.Forms.FolderBrowserDialog;$dialog.Description='Choose the Recording PowerPoint output folder';$dialog.ShowNewFolderButton=$true
 $owner=New-LFPickerOwner 'LectureForge - Choose output folder'
 $result=$dialog.ShowDialog($owner)
 Write-LFJson $file @{state=if($result -eq 'OK'){'selected'}else{'cancelled'};path=$dialog.SelectedPath;timestamp=[DateTime]::UtcNow.ToString('o')}
}catch{Write-LFJson $file @{state='error';error=$_.Exception.Message;timestamp=[DateTime]::UtcNow.ToString('o')}}
finally{if($dialog){$dialog.Dispose()};if($owner){$owner.Dispose()};if($held){$mutex.ReleaseMutex()};$mutex.Dispose()}
