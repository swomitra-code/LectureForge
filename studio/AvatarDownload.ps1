# Completed-video GET transport only. No API credential or generation endpoint is used.
function Invoke-LFAvatarDownloadTransport([uri]$Uri,[string]$Part,[string]$Mode){
 if($Mode -eq 'powershell'){
  # No downgrade or unexpected redirect on the compatibility transport.
  Invoke-WebRequest -UseBasicParsing -Uri $Uri -OutFile $Part -TimeoutSec 45 -MaximumRedirection 0
  return
 }
 $curl=Get-Command curl.exe -CommandType Application -ErrorAction Stop
 # The signed media URL is passed on stdin, not exposed in process arguments/logs.
 $config='url = "'+$Uri.AbsoluteUri.Replace('\','\\').Replace('"','\"')+'"'
 $args=@('-q','--config','-','--silent','--fail','--location','--max-redirs','5','--proto','=https','--proto-redir','=https','--connect-timeout','10','--max-time','60','--output',$Part)
 if($Mode -eq 'curl-ipv4'){$args+= '--ipv4'}
 $config | & $curl.Source @args 2>$null | Out-Null
 if($LASTEXITCODE -ne 0){throw 'HTTPS media transfer failed.'}
}
function Test-LFAvatarDownloadMedia([string]$Path){
 if(-not (Test-Path -LiteralPath $Path -PathType Leaf)){throw 'Download did not produce a file.'}
 $s=[IO.File]::OpenRead($Path)
 try{
  $b=New-Object byte[] 4
  if($s.Read($b,0,4) -ne 4 -or [BitConverter]::ToString($b) -ne '1A-45-DF-A3'){throw 'Downloaded media is not WebM.'}
 }finally{$s.Dispose()}
 $probe=(& ffprobe -v error -show_entries 'stream=codec_type:format=duration' -of json $Path 2>$null) -join ''
 if($LASTEXITCODE -ne 0 -or -not $probe){throw 'Downloaded media probe failed.'}
 $info=$probe|ConvertFrom-Json
 if(-not @($info.streams|Where-Object codec_type -eq 'video').Count -or [double]$info.format.duration -le 0){throw 'Downloaded media has no valid video.'}
 # Decode every video frame before publishing. A truncated but probeable file is not sufficient.
 & ffmpeg -v error -xerror -i $Path -map 0:v:0 -f null NUL 2>$null | Out-Null
 if($LASTEXITCODE -ne 0){throw 'Downloaded media decode failed.'}
}
function Receive-LFCompletedAvatar([uri]$Uri,[string]$Destination,[scriptblock]$BeforeAttempt={},[scriptblock]$Transport={param($u,$p,$m) Invoke-LFAvatarDownloadTransport $u $p $m},[scriptblock]$Delay={param($Seconds) Start-Sleep -Seconds $Seconds}){
 if(-not $Uri.IsAbsoluteUri -or $Uri.Scheme -ne 'https' -or $Uri.UserInfo -or $Uri.Fragment){throw 'Invalid HTTPS avatar download URL.'}
 if(Test-Path -LiteralPath $Destination){throw 'Avatar destination already exists; refusing overwrite.'}
 $part=$Destination+'.part'
 if(Test-Path -LiteralPath $part){throw 'Avatar partial destination already exists; refusing overwrite.'}
 $modes=@('curl-ipv4','curl-auto','powershell','curl-ipv4')
 if(-not (Get-Command curl.exe -CommandType Application -ErrorAction SilentlyContinue)){$modes=@('powershell','powershell','powershell')}
 for($i=0;$i -lt $modes.Count;$i++){
  if($i -gt 0){& $Delay ([math]::Pow(2,$i-1))}
  & $BeforeAttempt
  try{
   & $Transport $Uri $part $modes[$i] | Out-Null
   Test-LFAvatarDownloadMedia $part
   [IO.File]::Move($part,$Destination)
   return
  }catch{
   # Remove only this attempt's own temporary file. Never publish incomplete media.
   if(Test-Path -LiteralPath $part){Remove-Item -LiteralPath $part -Force -ErrorAction Stop}
   if($i -eq $modes.Count-1){throw 'Completed HeyGen video download failed after bounded HTTPS retries. Existing video is preserved; retry download, not generation.'}
  }
 }
}
