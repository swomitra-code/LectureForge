# Graphical setup launched by Install-LectureForge.cmd.
param([string]$InstallRoot=(Join-Path $env:LOCALAPPDATA 'Programs\LectureForgeFaculty'),[switch]$TestShortcuts,[string]$QAEvidence,[string]$StartupEvidence)
$ErrorActionPreference='Stop'
$InstallRoot=[IO.Path]::GetFullPath($InstallRoot).TrimEnd('\')
if(($QAEvidence -or $StartupEvidence -or $TestShortcuts) -and (!$TestShortcuts -or (Split-Path $InstallRoot -Leaf) -notmatch '^LectureForgeFaculty-Test-[a-zA-Z0-9-]{1,20}$' -or (Split-Path $InstallRoot) -ne (Join-Path $env:LOCALAPPDATA 'Programs'))){throw 'QA setup requires a disposable test installation.'}
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$color=[Drawing.Color]::FromArgb(243,246,247);$ink=[Drawing.Color]::FromArgb(37,55,70);$accent=[Drawing.Color]::FromArgb(40,109,120)
$form=New-Object Windows.Forms.Form
$form.Text='LectureForge Faculty - Setup';$form.StartPosition='CenterScreen';$form.ClientSize=[Drawing.Size]::new(530,310);$form.FormBorderStyle='FixedDialog';$form.MaximizeBox=$false;$form.MinimizeBox=$false;$form.BackColor=$color;$form.ForeColor=$ink;$form.Font=[Drawing.Font]::new('Segoe UI',10)
try{$form.Icon=[Drawing.Icon]::new((Join-Path $PSScriptRoot 'payload\studio\web\favicon.ico'))}catch{}
function Label($message,$x,$y,$w,$h){$l=New-Object Windows.Forms.Label;$l.Text=$message;$l.Location=[Drawing.Point]::new($x,$y);$l.Size=[Drawing.Size]::new($w,$h);$form.Controls.Add($l);$l}
function Button($message,$x,$w){$b=New-Object Windows.Forms.Button;$b.Text=$message;$b.Location=[Drawing.Point]::new($x,250);$b.Size=[Drawing.Size]::new($w,38);$b.FlatStyle='Flat';$b.BackColor=[Drawing.Color]::White;$form.Controls.Add($b);$b}
$title=Label 'Install LectureForge Faculty' 22 18 486 42;$title.Font=[Drawing.Font]::new('Segoe UI Semibold',21)
$null=Label 'Install for this Windows user. No administrator access should be needed. Existing LectureForge installations, lectures and profiles are preserved.' 24 73 480 66
$status=Label 'Ready to install. Use only a trusted release package. After setup, open LectureForge from your desktop or Start menu.' 24 145 480 77
$status.BackColor=[Drawing.Color]::White;$status.BorderStyle='FixedSingle'
$install=Button 'Install' 24 160;$install.BackColor=$accent;$install.ForeColor=[Drawing.Color]::White
$open=Button 'Open LectureForge' 24 180;$open.Visible=$false;$open.BackColor=$accent;$open.ForeColor=[Drawing.Color]::White
$close=Button 'Cancel' 386 120
$script:busy=$false;$script:success=$false
$install.Add_Click({
 $script:busy=$true;$install.Enabled=$false;$close.Enabled=$false;$form.UseWaitCursor=$true;$status.Text='Installing and verifying package files...';$form.Refresh()
 try{
  $setup=@{InstallRoot=$InstallRoot;TestShortcuts=$TestShortcuts}
  if($StartupEvidence){$setup.StartupEvidence=$StartupEvidence}
  & (Join-Path $PSScriptRoot 'Install-Faculty.ps1') @setup
  $script:success=$true;$status.Text='Installation complete. LectureForge is ready to open. The onboarding wizard will check computer readiness and guide profile setup.';$status.ForeColor=[Drawing.Color]::FromArgb(24,110,83)
  $install.Visible=$false;$open.Visible=$true;$close.Text='Close'
 }catch{
  $status.Text='Installation could not finish. '+$_.Exception.Message;$status.ForeColor=[Drawing.Color]::FromArgb(161,45,53)
 }finally{$script:busy=$false;$form.UseWaitCursor=$false;$close.Enabled=$true;$install.Enabled=!$script:success;$form.Refresh()}
})
$open.Add_Click({
 $name=if($TestShortcuts){'LectureForge Faculty '+((Split-Path $InstallRoot -Leaf) -replace '^LectureForgeFaculty-Test-','')+' QA.lnk'}else{'LectureForge Faculty.lnk'}
 try{Start-Process (Join-Path ([Environment]::GetFolderPath('Desktop')) $name);$form.Close()}catch{$status.Text='Open LectureForge Faculty from your desktop instead.'}
})
$close.Add_Click({$form.Close()})
$form.Add_FormClosing({param($sender,$event)if($script:busy){$event.Cancel=$true}})
function Save-SetupImage($file){$form.Refresh();$bitmap=[Drawing.Bitmap]::new($form.Width,$form.Height);try{$form.DrawToBitmap($bitmap,[Drawing.Rectangle]::new(0,0,$form.Width,$form.Height));$bitmap.Save($file,[Drawing.Imaging.ImageFormat]::Png)}finally{$bitmap.Dispose()}}
if($QAEvidence){
 $form.Add_Shown({
  Save-SetupImage ([IO.Path]::ChangeExtension($QAEvidence,'initial.png'))
  $install.PerformClick()
  Save-SetupImage ([IO.Path]::ChangeExtension($QAEvidence,'result.png'))
  @{success=$script:success;open_visible=$open.Visible;status=$status.Text}|ConvertTo-Json|Set-Content -LiteralPath $QAEvidence -Encoding UTF8
  $form.Close()
 })
}
[void]$form.ShowDialog();$form.Dispose()
if($QAEvidence -and !$script:success){exit 1}
