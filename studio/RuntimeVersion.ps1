function Get-LFStudioRevision {
 # Capture once at startup: disk-served UI can change while backend code stays loaded.
 $files=@(Get-ChildItem -LiteralPath $PSScriptRoot -File | Where-Object {$_.Extension -in '.ps1','.psm1','.py'} | Sort-Object Name)
 $identity=($files | ForEach-Object {$_.Name+':'+(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash}) -join "`n"
 $hash=[Security.Cryptography.SHA256]::Create()
 try{([BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($identity)))).Replace('-','')}finally{$hash.Dispose()}
}
function Test-LFStudioRuntime($Health,$Instance,$Revision) {
 $Health.instance -eq $Instance -and $Health.ready -and $Health.milestone -eq 'E' -and $Health.api_version -eq 2 -and $Health.backend_revision -eq $Revision
}
