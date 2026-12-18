# Connect without closing, activating, editing or killing user-owned PowerPoint windows.
$ErrorActionPreference='Stop'
function Get-LFPowerPointFailureCode($Failure){
 $e=if($Failure -is [Management.Automation.ErrorRecord]){$Failure.Exception}else{$Failure}
 while($e){
  $h=('{0:X8}' -f [int]$e.HResult)
  if($h -in @('80080005','8001010A','80010001','800706BA','800401E3','80010108','80040154','80070005')){return $h}
  if($e.Message -match '(?i)\b(80080005|8001010A|80010001|800706BA|800401E3|80010108|80040154|80070005)\b'){return $Matches[1].ToUpperInvariant()}
  $e=$e.InnerException
 }
 return $null
}
function Format-LFPowerPointFailure($Failure){
 $code=Get-LFPowerPointFailureCode $Failure
 if($code -in @('80080005','8001010A','80010001','800706BA','800401E3','80010108')){
  return "PowerPoint is busy or could not start (0x$code). Save your work, close all PowerPoint windows, then select Retry assembly. Your selected media and source deck are preserved; no new provider generation is needed."
 }
 if($code -eq '80040154'){return 'Desktop PowerPoint is not registered. Open PowerPoint once or repair Microsoft Office, then retry assembly. No provider generation is needed.'}
 if($code -eq '80070005'){return 'Windows denied PowerPoint automation. Run PowerPoint and LectureForge under the same Windows account and privilege level, then retry assembly.'}
 return $null
}
function Invoke-LFPowerPointConnection {
 param([scriptblock]$Processes,[scriptblock]$Attach,[scriptblock]$Create,[scriptblock]$Probe,[scriptblock]$Release,[scriptblock]$Delay,[scriptblock]$Progress)
 $last=$null
 for($attempt=1;$attempt -le 2;$attempt++){
  $running=@(& $Processes)
  $existing=$running.Count -gt 0
  if(@($running|Where-Object {$_.MainWindowHandle -ne 0 -and -not $_.Responding}).Count){
   throw 'PowerPoint has an unresponsive window. Save your work if possible, close PowerPoint normally, then select Retry assembly. LectureForge will not close or terminate your documents.'
  }
  $app=$null
  try{
   if($existing){
    $null=& $Progress 'Connecting to open PowerPoint' 0
    # PowerPoint may be visible but not registered in the Running Object Table.
    # Do not invoke the class factory against an already-running, unavailable app.
    $app=& $Attach
   }else{
    $null=& $Progress 'Starting PowerPoint' 0
    $app=& $Create
   }
   if($null -eq $app){throw 'PowerPoint returned no automation connection.'}
   $null=& $Probe $app
   return [pscustomobject]@{application=$app;owned=(-not $existing);mode=if($existing){'attached'}else{'started'};attempts=$attempt}
  }catch{
   $last=$_
   if($null -ne $app){try{$null=& $Release $app}catch{}}
   if($_.Exception.Message -like 'PowerPoint slide show*'){throw}
   $code=Get-LFPowerPointFailureCode $_
   # An open but inaccessible app must not be restarted or replaced. The cold
   # path retries once; re-check process state first (a late launch may register).
   if($existing -or $attempt -eq 2 -or $code -notin @('80080005','8001010A','80010001','800706BA','800401E3','80010108')){
    $friendly=Format-LFPowerPointFailure $_
    if($friendly){throw $friendly}
    if($existing){throw ('PowerPoint is already open but its automation connection is unavailable. Save and close PowerPoint, then select Retry assembly. Original error: '+$_.Exception.Message)}
    throw
   }
   $null=& $Progress 'PowerPoint startup delayed - retrying connection' 0
   $null=& $Delay
  }
 }
 throw $last
}
function Connect-LFPowerPoint([scriptblock]$Progress={param($stage,$slide)}){
 $session=[Diagnostics.Process]::GetCurrentProcess().SessionId
 Invoke-LFPowerPointConnection -Processes {Get-Process POWERPNT -ErrorAction SilentlyContinue|Where-Object SessionId -eq $session} -Attach {
  [Runtime.InteropServices.Marshal]::GetActiveObject('PowerPoint.Application')
 } -Create {New-Object -ComObject PowerPoint.Application} -Probe {
  param($app)
  if($app.SlideShowWindows.Count -gt 0){throw 'PowerPoint slide show is active. Exit the slide show, save your work, then retry assembly. LectureForge will not interrupt the presentation.'}
  $null=$app.Presentations.Count
 } -Release {param($app) if([Runtime.InteropServices.Marshal]::IsComObject($app)){[void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($app)}} -Delay {Start-Sleep -Seconds 2} -Progress $Progress
}
Export-ModuleMember -Function Connect-LFPowerPoint,Format-LFPowerPointFailure
