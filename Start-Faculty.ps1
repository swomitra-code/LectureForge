param([string]$Store,[switch]$Practice,[string]$Screenshot,[string]$ReadinessScreenshot,[string]$ReadinessFixture,[string]$ReadinessEvidence,[string]$StartupEvidence)
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'faculty/Profiles.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'faculty/Readiness.psm1') -Force
$Store=Get-LFFacultyStore $Store
if(($Practice -or $Screenshot -or $ReadinessScreenshot -or $ReadinessFixture -or $ReadinessEvidence -or $StartupEvidence) -and (Split-Path $Store -Leaf) -notmatch '^LectureForgeFaculty-Test-'){throw 'Test controls require a disposable faculty test store.'}
if(($ReadinessFixture -or $ReadinessEvidence -or $StartupEvidence) -and !$Practice){throw 'Simulated readiness requires practice mode.'}
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$color=[Drawing.Color]::FromArgb(243,246,247);$ink=[Drawing.Color]::FromArgb(37,55,70);$teal=[Drawing.Color]::FromArgb(40,109,120)
$form=New-Object Windows.Forms.Form
$releaseVersion='development';$versionFile=Join-Path $PSScriptRoot 'release-version.json';if(Test-Path $versionFile){$releaseVersion=(Get-Content $versionFile -Raw|ConvertFrom-Json).version}
$form.Text=('LectureForge '+$releaseVersion+' - Instructor profiles');$form.StartPosition='CenterScreen';$form.ClientSize=[Drawing.Size]::new(770,720);$form.MinimumSize=[Drawing.Size]::new(786,760);$form.BackColor=$color;$form.ForeColor=$ink;$form.Font=[Drawing.Font]::new('Segoe UI',10);$form.AutoScaleMode='Dpi';$form.FormBorderStyle='FixedDialog';$form.MaximizeBox=$false
try{$form.Icon=[Drawing.Icon]::new((Join-Path $PSScriptRoot 'studio/web/favicon.ico'))}catch{}
function Make-Label($text,$x,$y,$w,$h){$l=New-Object Windows.Forms.Label;$l.Text=$text;$l.Location=[Drawing.Point]::new($x,$y);$l.Size=[Drawing.Size]::new($w,$h);$form.Controls.Add($l);$l}
function Make-Text($x,$y,$w,[bool]$secret=$false){$t=New-Object Windows.Forms.TextBox;$t.Location=[Drawing.Point]::new($x,$y);$t.Size=[Drawing.Size]::new($w,29);$t.MaxLength=512;$t.UseSystemPasswordChar=$secret;$form.Controls.Add($t);$t}
function Make-Button($text,$x,$y,$w,[bool]$primary=$false){$b=New-Object Windows.Forms.Button;$b.Text=$text;$b.Location=[Drawing.Point]::new($x,$y);$b.Size=[Drawing.Size]::new($w,38);$b.FlatStyle='Flat';$b.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(135,176,182);$b.BackColor=if($primary){$teal}else{[Drawing.Color]::White};$b.ForeColor=if($primary){[Drawing.Color]::White}else{$ink};$form.Controls.Add($b);$b}
function Make-Check($text,$x,$y,$w){$b=New-Object Windows.Forms.CheckBox;$b.Text=$text;$b.Location=[Drawing.Point]::new($x,$y);$b.Size=[Drawing.Size]::new($w,26);$form.Controls.Add($b);$b}
$header=Make-Label 'LectureForge Faculty' 24 15 680 40;$header.Font=[Drawing.Font]::new('Segoe UI Semibold',23)
$readinessLabel=Make-Label 'Computer readiness: checking...' 26 58 505 42
$readinessButton=Make-Button 'Check computer' 548 57 190
$null=Make-Label 'Instructor profile' 26 105 200 23
$profiles=New-Object Windows.Forms.ComboBox;$profiles.Location=[Drawing.Point]::new(26,132);$profiles.Size=[Drawing.Size]::new(500,30);$profiles.DropDownStyle='DropDownList';$profiles.DisplayMember='name';$form.Controls.Add($profiles)
$new=Make-Button '+ New profile' 548 127 190
$null=Make-Label '1. Instructor settings' 26 182 710 28
$null=Make-Label 'Profile name' 26 216 340 23;$nameBox=Make-Text 26 243 342
$null=Make-Label 'Default lecture format' 390 216 348 23
$mode=New-Object Windows.Forms.ComboBox;$mode.Location=[Drawing.Point]::new(390,243);$mode.Size=[Drawing.Size]::new(348,29);$mode.DropDownStyle='DropDownList';$null=$mode.Items.Add('Voice-only narration');$null=$mode.Items.Add('Avatar + narration');$mode.SelectedIndex=0;$form.Controls.Add($mode)
$null=Make-Label '2. Provider connections (individual billing)' 26 290 710 28
$null=Make-Label 'ElevenLabs voice ID' 26 322 710 21;$voice=Make-Text 26 347 712
$null=Make-Label 'ElevenLabs API key (paste your key; never shown again)' 26 381 710 23;$eleven=Make-Text 26 406 510 $true
$clearEl=Make-Check 'Remove saved key' 548 405 190
$null=Make-Label 'HeyGen API key (optional; required for avatar generation)' 26 443 710 23;$heygen=Make-Text 26 468 510 $true
$clearHg=Make-Check 'Remove saved key' 548 467 190
$hint=Make-Label 'Keys are protected for this Windows user. Leave key fields blank to keep saved credentials. Only rotate keys belonging to this instructor; make a new profile for a different account.' 26 508 710 53;$hint.ForeColor=[Drawing.Color]::FromArgb(80,101,114)
$status=Make-Label 'Create a profile, add your own credentials, and save. Test connections before opening Studio.' 26 566 710 62;$status.BorderStyle='FixedSingle';$status.BackColor=[Drawing.Color]::White
$save=Make-Button 'Save profile' 26 645 145
$test=Make-Button 'Test connections' 184 645 170
$open=Make-Button 'Open Studio' 366 645 235 $true
$close=Make-Button 'Close' 613 645 125
$script:selectedId='';$script:loading=$false;$script:busy=$false;$script:readiness=$null
function Set-Status($text,[bool]$error=$false){$status.Text=$text;$status.ForeColor=if($error){[Drawing.Color]::FromArgb(161,45,53)}else{$ink};$status.Refresh()}
function Paint-OpenButton{
 $open.BackColor=if($open.Enabled){$teal}else{[Drawing.Color]::FromArgb(226,232,235)}
 $open.ForeColor=if($open.Enabled){[Drawing.Color]::White}else{[Drawing.Color]::FromArgb(80,101,114)}
}
function Busy([bool]$b){$script:busy=$b;foreach($c in @($save,$test,$open,$new,$profiles,$close,$nameBox,$voice,$mode,$eleven,$heygen,$clearEl,$clearHg,$readinessButton)){$c.Enabled=!$b};$open.Enabled=(!$b -and $null -ne $script:readiness -and $script:readiness.blocked -eq 0);Paint-OpenButton;$form.UseWaitCursor=$b;$form.Refresh()}
function Refresh-Readiness {
 $readinessLabel.Text='Computer readiness: checking...';$readinessLabel.ForeColor=$ink;$readinessLabel.Refresh()
 try{
  $script:readiness=if($ReadinessFixture){Get-LFReadinessAssessment (Get-Content -LiteralPath $ReadinessFixture -Raw|ConvertFrom-Json)}else{Get-LFComputerReadiness $Store}
 }catch{
  $script:readiness=[pscustomobject]@{blocked=1;advisories=0;overall='Action needed';rows=@([pscustomobject]@{check='Computer readiness';status='Blocked';detail='The check could not complete. Recheck or contact support before opening Studio.'})}
 }
 $r=$script:readiness
 $readinessLabel.Text=if($r.blocked){'Computer: action needed ('+$r.blocked+'). Check computer for fixes.'}elseif($r.advisories){'Computer: ready with '+$r.advisories+' recommendation(s).'}else{'Computer: ready. Check computer for details.'}
 if($ReadinessFixture){$readinessLabel.Text='QA SIMULATION - '+$readinessLabel.Text}
 $readinessLabel.ForeColor=if($r.blocked){[Drawing.Color]::FromArgb(161,45,53)}elseif($r.advisories){[Drawing.Color]::FromArgb(123,83,18)}else{[Drawing.Color]::FromArgb(24,110,83)}
 $open.Enabled=(!$script:busy -and $r.blocked -eq 0);Paint-OpenButton
}
function Save-WindowImage($window,[string]$file){
 $window.Refresh();$bmp=[Drawing.Bitmap]::new($window.Width,$window.Height)
 try{$window.DrawToBitmap($bmp,[Drawing.Rectangle]::new(0,0,$window.Width,$window.Height));$bmp.Save($file,[Drawing.Imaging.ImageFormat]::Png)}finally{$bmp.Dispose()}
}
function Open-ReadinessDialog([string]$capture=''){
 $dialog=New-Object Windows.Forms.Form
 $dialog.Text='LectureForge - Computer readiness';$dialog.StartPosition='CenterParent';$dialog.ClientSize=[Drawing.Size]::new(750,610);$dialog.FormBorderStyle='FixedDialog';$dialog.MaximizeBox=$false;$dialog.MinimizeBox=$false;$dialog.ShowInTaskbar=$false;$dialog.BackColor=$color;$dialog.ForeColor=$ink;$dialog.Font=$form.Font;$dialog.AutoScaleMode='Dpi'
 $title=New-Object Windows.Forms.Label;$title.Location=[Drawing.Point]::new(22,15);$title.Size=[Drawing.Size]::new(706,35);$title.Font=[Drawing.Font]::new('Segoe UI Semibold',18);$title.Text=if($ReadinessFixture){'Computer readiness (QA simulation)'}else{'Computer readiness'};$dialog.Controls.Add($title)
 $summary=New-Object Windows.Forms.Label;$summary.Location=[Drawing.Point]::new(24,56);$summary.Size=[Drawing.Size]::new(702,48);$dialog.Controls.Add($summary)
 $grid=New-Object Windows.Forms.DataGridView;$grid.Location=[Drawing.Point]::new(24,135);$grid.Size=[Drawing.Size]::new(702,390);$grid.ColumnHeadersVisible=$false;$grid.AllowUserToAddRows=$false;$grid.AllowUserToDeleteRows=$false;$grid.AllowUserToResizeRows=$false;$grid.ReadOnly=$true;$grid.RowHeadersVisible=$false;$grid.MultiSelect=$false;$grid.SelectionMode='FullRowSelect';$grid.BackgroundColor=[Drawing.Color]::White;$grid.BorderStyle='FixedSingle';$grid.GridColor=[Drawing.Color]::FromArgb(220,230,234);$grid.AutoSizeRowsMode='AllCells'
 $grid.DefaultCellStyle.WrapMode='True';$grid.DefaultCellStyle.Padding=[Windows.Forms.Padding]::new(6,3,6,3);$grid.DefaultCellStyle.ForeColor=$ink;$grid.DefaultCellStyle.SelectionBackColor=[Drawing.Color]::FromArgb(220,235,239);$grid.DefaultCellStyle.SelectionForeColor=$ink
 [void]$grid.Columns.Add('check','Check');$grid.Columns[0].Width=145
 [void]$grid.Columns.Add('status','Status');$grid.Columns[1].Width=108
 [void]$grid.Columns.Add('detail','What this means / next step');$grid.Columns[2].AutoSizeMode='Fill'
 foreach($h in @(@{text='Check';x=30;w=140},@{text='Status';x=175;w=105},@{text='What this means / next step';x=283;w=435})){
  $heading=New-Object Windows.Forms.Label;$heading.Text=$h.text;$heading.Location=[Drawing.Point]::new($h.x,110);$heading.Size=[Drawing.Size]::new($h.w,24);$heading.Font=[Drawing.Font]::new('Segoe UI Semibold',10);$dialog.Controls.Add($heading)
 }
 $dialog.Controls.Add($grid)
 $foot=New-Object Windows.Forms.Label;$foot.Text='Local checks only. No media generated; no API keys or internet requests used.';$foot.Location=[Drawing.Point]::new(24,531);$foot.Size=[Drawing.Size]::new(702,25);$foot.ForeColor=[Drawing.Color]::FromArgb(80,101,114);$dialog.Controls.Add($foot)
 $repeat=New-Object Windows.Forms.Button;$repeat.Text='Recheck';$repeat.Location=[Drawing.Point]::new(24,564);$repeat.Size=[Drawing.Size]::new(150,34);$dialog.Controls.Add($repeat)
 $done=New-Object Windows.Forms.Button;$done.Text='Close';$done.Location=[Drawing.Point]::new(576,564);$done.Size=[Drawing.Size]::new(150,34);$done.BackColor=$teal;$done.ForeColor=[Drawing.Color]::White;$done.FlatStyle='Flat';$dialog.Controls.Add($done);$dialog.CancelButton=$done
 function Render-ReadinessRows{
  $grid.Rows.Clear();$result=$script:readiness
  $summary.Text=if($result.blocked){'Action needed: '+$result.blocked+' blocking issue(s). Fix these before opening Studio.'}elseif($result.advisories){'Ready with '+$result.advisories+' recommendation(s). These do not prevent opening Studio.'}else{'Your computer passed the local readiness checks.'}
  $summary.Text+=' Hardware guidance is provisional; provider connections are tested separately.'
  foreach($row in $result.rows){
   $statusText=if($row.status -eq 'Advisory'){'Advice'}elseif($row.status -eq 'Unknown'){'Not verified'}else{$row.status}
   $i=$grid.Rows.Add($row.check,$statusText,$row.detail)
   $grid.Rows[$i].Cells[1].Style.ForeColor=if($row.status -eq 'Blocked'){[Drawing.Color]::FromArgb(161,45,53)}elseif($row.status -in 'Advisory','Unknown'){[Drawing.Color]::FromArgb(123,83,18)}else{[Drawing.Color]::FromArgb(24,110,83)}
  }
  $grid.ClearSelection()
 }
 Render-ReadinessRows
 $repeat.Add_Click({$repeat.Enabled=$false;$done.Enabled=$false;$summary.Text='Checking this computer...';$summary.Refresh();$dialog.UseWaitCursor=$true;try{Refresh-Readiness;Render-ReadinessRows}finally{$repeat.Enabled=$true;$done.Enabled=$true;$dialog.UseWaitCursor=$false}})
 $done.Add_Click({$dialog.Close()})
 if($capture -or $ReadinessEvidence){$dialog.Add_Shown({if($ReadinessEvidence){$repeat.PerformClick();[ordered]@{overall=$script:readiness.overall;blocked=$script:readiness.blocked;advisories=$script:readiness.advisories;open_enabled=$open.Enabled;save_enabled=$save.Enabled;check_enabled=$readinessButton.Enabled;recheck_enabled=$repeat.Enabled;grid_rows=$grid.Rows.Count;recheck_returned=$done.Enabled;simulated=[bool]$ReadinessFixture}|ConvertTo-Json|Set-Content -LiteralPath $ReadinessEvidence -Encoding UTF8};if($capture){Save-WindowImage $dialog $capture};$dialog.Close()})}
 [void]$dialog.ShowDialog($form);$dialog.Dispose()
}
$readinessButton.Add_Click({if(!$script:readiness){Busy $true;try{Refresh-Readiness}finally{Busy $false}};Open-ReadinessDialog})
function Fill-Profile($p){
 $script:loading=$true
 try{$script:selectedId=if($p){$p.id}else{''};$nameBox.Text=if($p){$p.name}else{''};$voice.Text=if($p){$p.voice_id}else{''};$mode.SelectedIndex=if($p -and $p.mode -eq 'avatar'){1}else{0};$eleven.Text='';$heygen.Text='';$clearEl.Checked=$false;$clearHg.Checked=$false
 if($p){try{$running=Get-LFFacultyRunning $Store $p.id;$state=if($running){'Studio is open. Save your lecture and Stop Studio before editing or switching.'}else{'Ready to edit. Save changes, then test the provider connections.'};Set-Status ("ElevenLabs key: "+$(if($p.eleven_configured){'saved'}else{'not set'})+" | HeyGen: "+$(if($p.heygen_configured){'saved'}else{'optional - not set'})+". "+$state)}catch{Set-Status $_.Exception.Message $true}}
 else{Set-Status 'New profile. Enter your instructor name, voice ID, and ElevenLabs key. HeyGen is optional.'}}
 finally{$script:loading=$false}
}
function Reload-List([string]$id){
 $script:loading=$true
 try{$profiles.Items.Clear();$list=@(Get-LFFacultyProfiles $Store|Sort-Object name);foreach($p in $list){$null=$profiles.Items.Add($p)}
 $index=-1;for($i=0;$i -lt $profiles.Items.Count;$i++){if($profiles.Items[$i].id -eq $id){$index=$i;break}}
 if($index -lt 0 -and !$id -and $list.Count){$index=0};$profiles.SelectedIndex=$index;Fill-Profile $(if($index -ge 0){$profiles.SelectedItem}else{$null})}
 finally{$script:loading=$false}
}
$profiles.Add_SelectedIndexChanged({if(!$script:loading){Fill-Profile $profiles.SelectedItem}})
$new.Add_Click({$script:loading=$true;$profiles.SelectedIndex=-1;$script:loading=$false;Fill-Profile $null;$nameBox.Focus()})
function Save-Current{
 if($script:busy){return}
 $old=if($script:selectedId){@(Get-LFFacultyProfiles $Store|Where-Object id -eq $script:selectedId)[0]}else{$null}
 if($old -and (($old.eleven_configured -and ($eleven.Text -or $clearEl.Checked)) -or ($old.heygen_configured -and ($heygen.Text -or $clearHg.Checked)))){
  if([Windows.Forms.MessageBox]::Show('Replace/remove credentials only for this same instructor. Existing paid jobs may belong to the original provider account. For another instructor, create a new profile. Continue?','Confirm credential change','YesNo','Warning') -ne 'Yes'){return}
 }
 Busy $true
 try{
  $e=if($eleven.Text){ConvertTo-SecureString $eleven.Text.Trim() -AsPlainText -Force}else{$null}
  $h=if($heygen.Text){ConvertTo-SecureString $heygen.Text.Trim() -AsPlainText -Force}else{$null}
  $p=Save-LFFacultyProfile -Store $Store -Id $script:selectedId -Name $nameBox.Text -VoiceId $voice.Text -Mode $(if($mode.SelectedIndex -eq 1){'avatar'}else{'voice'}) -ElevenKey $e -HeyGenKey $h -ClearEleven:$clearEl.Checked -ClearHeyGen:$clearHg.Checked
  Reload-List $p.id;Set-Status 'Profile saved. Test connections to confirm access without generating media.'
 }catch{Set-Status $_.Exception.Message $true}
 finally{if($e){$e.Dispose()};if($h){$h.Dispose()};$eleven.Text='';$heygen.Text='';Busy $false}
}
$save.Add_Click({Save-Current})
$test.Add_Click({
 if(!$script:selectedId){Set-Status 'Save the instructor profile first.' $true;return}
 if($Practice){Set-Status 'Practice test: provider requests are disabled.';return}
 Busy $true;Set-Status 'Checking read-only voice and avatar access. No paid generation. Please wait...'
 try{$r=Test-LFFacultyConnections $Store $script:selectedId;Set-Status ("ElevenLabs: "+$r.eleven+"  HeyGen: "+$r.heygen) (!$r.eleven_ok -or ($mode.SelectedIndex -eq 1 -and !$r.heygen_ok))}catch{Set-Status $_.Exception.Message $true}finally{Busy $false}
})
$open.Add_Click({
 if(!$script:selectedId){Set-Status 'Create and save a profile first.' $true;return}
 try{
  $p=@(Get-LFFacultyProfiles $Store|Where-Object id -eq $script:selectedId)[0]
  if($p.name -ne $nameBox.Text.Trim() -or $p.voice_id -ne $voice.Text.Trim() -or $p.mode -ne $(if($mode.SelectedIndex -eq 1){'avatar'}else{'voice'}) -or $eleven.Text -or $heygen.Text -or $clearEl.Checked -or $clearHg.Checked){throw 'You have unsaved profile changes. Save profile first.'}
    Busy $true;Set-Status 'Rechecking computer prerequisites before opening Studio...'
  Refresh-Readiness
  if($script:readiness.blocked){Set-Status 'Computer readiness needs attention. Use Check computer for the required fixes.' $true;return}
  Set-Status ('Opening '+$p.name+' workspace...')
  $null=Start-LFFacultyProfile -Store $Store -Id $script:selectedId -Practice:$Practice -NoBrowser:([bool]$StartupEvidence)
  Set-Status ('Studio ready: '+$p.name+'. Stop Studio before switching instructors.')
 }catch{Set-Status $_.Exception.Message $true}finally{Busy $false}
})
$close.Add_Click({$form.Close()})
$form.Add_FormClosing({param($sender,$event)if($script:busy){$event.Cancel=$true}})
Reload-List ''
$form.Add_Shown({
 Busy $true;try{Refresh-Readiness}finally{Busy $false}
 if($StartupEvidence){
  $result=[ordered]@{success=$false;stage='onboarding';ready=$false;profile_saved=$false;practice_connection=$false;studio_started=$false;instance_reused=$false}
  try{
   Save-WindowImage $form ([IO.Path]::ChangeExtension($StartupEvidence,'onboarding.png'))
   $result.ready=($script:readiness.blocked -eq 0)
   if(!$result.ready){throw 'QA computer not ready.'}
   $new.PerformClick();$nameBox.Text='Launcher QA Instructor';$voice.Text='qa_voice';$mode.SelectedIndex=0
   $save.PerformClick()
   $result.profile_saved=[bool]$script:selectedId
   if(!$result.profile_saved){throw 'QA profile could not be saved.'}
   $test.PerformClick();$result.practice_connection=$status.Text -like 'Practice test:*'
   $open.PerformClick()
   $state=Get-LFFacultyRunning $Store $script:selectedId
   if(!$state -or !$state.ready){throw 'QA Studio not ready.'}
   $result.studio_started=$true;$result.url=$state.url;$result.instance=$state.instance;$result.profile_id=$script:selectedId
   $open.PerformClick();$second=Get-LFFacultyRunning $Store $script:selectedId
   $result.instance_reused=$second.instance -eq $state.instance
   $result.success=($result.ready -and $result.profile_saved -and $result.practice_connection -and $result.studio_started -and $result.instance_reused)
   $result.stage='studio'
   Save-WindowImage $form ([IO.Path]::ChangeExtension($StartupEvidence,'studio.png'))
  }catch{$result.stage='failed';$result.message='QA onboarding or Studio startup failed.'}
  finally{$result|ConvertTo-Json|Set-Content -LiteralPath $StartupEvidence -Encoding UTF8;$form.Close()}
  return
 }
 if($ReadinessScreenshot -or $ReadinessEvidence){Open-ReadinessDialog $ReadinessScreenshot}
 if($Screenshot){Save-WindowImage $form $Screenshot}
 if($Screenshot -or $ReadinessScreenshot -or $ReadinessEvidence){$form.Close()}
})
[void]$form.ShowDialog();$form.Dispose()







