param([Parameter(Mandatory=$true)][string]$ResultFile)
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'Production.psm1')
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
. (Join-Path $PSScriptRoot 'PickerOwner.ps1')
$dialog=$null;$owner=$null
try{
 $dialog=[Windows.Forms.OpenFileDialog]::new();$dialog.Filter='PowerPoint presentation (*.pptx)|*.pptx';$dialog.Title='Choose source PowerPoint';$dialog.Multiselect=$false;$dialog.CheckFileExists=$true
 $owner=New-LFPickerOwner 'LectureForge - Choose PowerPoint'
 if($dialog.ShowDialog($owner) -eq [Windows.Forms.DialogResult]::OK){Write-LFJson $ResultFile @{state='selected';path=[IO.Path]::GetFullPath($dialog.FileName)}}else{Write-LFJson $ResultFile @{state='cancelled'}}
}catch{Write-LFJson $ResultFile @{state='error';error=$_.Exception.Message}}
finally{if($dialog){$dialog.Dispose()};if($owner){$owner.Dispose()}}
