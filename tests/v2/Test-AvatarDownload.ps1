param([string]$ExistingJobFile,[string]$ExistingRawFile)
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'studio/AvatarDownload.ps1')
$root=Join-Path $repo ('work/download-test-'+[guid]::NewGuid().ToString('N').Substring(0,8))
[void][IO.Directory]::CreateDirectory($root)
function Check($Name,[bool]$OK){if(-not $OK){throw "FAIL: $Name"};Write-Output "PASS: $Name"}
$fixture=Join-Path $root 'fixture.webm'
& ffmpeg -v error -f lavfi -i 'color=s=64x64:r=10:d=1' -c:v libvpx-vp9 -y $fixture
if($LASTEXITCODE){throw 'Could not create test fixture.'}
$hash=(Get-FileHash $fixture).Hash
$uri=[uri]'https://example.invalid/media.webm'
$script:attempts=0;$script:seen=@()
$before={$script:attempts++}
$delay={param($Seconds)}
$okTransport={param($u,$p,$m) Copy-Item $fixture $p}
$out=Join-Path $root 'normal.webm'
Receive-LFCompletedAvatar $uri $out $before $okTransport $delay
Check 'Normal transfer publishes verified WebM once' ($script:attempts -eq 1 -and (Get-FileHash $out).Hash -eq $hash -and -not(Test-Path ($out+'.part')))
$script:attempts=0
$resetTransport={param($u,$p,$m) $script:seen+=,$m;if($script:attempts -eq 1){[IO.File]::WriteAllText($p,'incomplete');throw 'simulated connection reset'};Copy-Item $fixture $p}
$out=Join-Path $root 'reset.webm'
Receive-LFCompletedAvatar $uri $out $before $resetTransport $delay
Check 'Connection reset cleans partial and retries using alternate mode' ($script:attempts -eq 2 -and $script:seen[0] -ne $script:seen[1] -and (Get-FileHash $out).Hash -eq $hash -and -not(Test-Path ($out+'.part')))
$script:attempts=0
$invalid={param($u,$p,$m) if($script:attempts -eq 1){[IO.File]::WriteAllText($p,'<html>not a video</html>')}else{Copy-Item $fixture $p}}
$out=Join-Path $root 'invalid.webm'
Receive-LFCompletedAvatar $uri $out $before $invalid $delay
Check 'HTTP success with invalid payload is rejected and retried' ($script:attempts -eq 2 -and (Get-FileHash $out).Hash -eq $hash)
$script:attempts=0;$bad={param($u,$p,$m) [IO.File]::WriteAllText($p,'partial');throw 'simulated persistent failure'}
$out=Join-Path $root 'failed.webm';$caught=$false
try{Receive-LFCompletedAvatar $uri $out $before $bad $delay}catch{$caught=$_.Exception.Message -match 'Existing video is preserved'}
Check 'Persistent failure stops after bounded retries without publishing' ($caught -and $script:attempts -eq 4 -and -not(Test-Path $out) -and -not(Test-Path ($out+'.part')))
$script:attempts=0;$caught=$false
try{Receive-LFCompletedAvatar ([uri]'http://example.invalid/x') $out $before $okTransport $delay}catch{$caught=$true}
Check 'Non-HTTPS URL rejected before transport' ($caught -and $script:attempts -eq 0)
$out=Join-Path $root 'normal.webm';$caught=$false
try{Receive-LFCompletedAvatar $uri $out $before $okTransport $delay}catch{$caught=$true}
Check 'Existing destination is never overwritten' ($caught -and $script:attempts -eq 0 -and (Get-FileHash $out).Hash -eq $hash)
if($ExistingJobFile -and $ExistingRawFile){
 $j=Get-Content $ExistingJobFile -Raw|ConvertFrom-Json
 if($j.provider_status -ne 'completed' -or -not $j.video_id){throw 'Live test requires existing completed asset.'}
 $out=Join-Path $root 'existing-video.webm';$script:attempts=0
 Receive-LFCompletedAvatar ([uri]$j.download_url) $out $before
 Check 'Real existing HeyGen GET download matches original SHA256' ((Get-FileHash $out).Hash -eq (Get-FileHash $ExistingRawFile).Hash)
 Write-Output ('Actual GET attempts: '+$script:attempts)
}
Write-Output ('Test evidence: '+$root)
