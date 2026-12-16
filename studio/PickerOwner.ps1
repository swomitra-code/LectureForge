# Give the native dialog a real topmost owner because the Studio server launches
# picker scripts from a background PowerShell process. Dispose it with the picker.
function New-LFPickerOwner([string]$Title){
 $owner=[Windows.Forms.Form]::new()
 $owner.Text=$Title
 $owner.StartPosition=[Windows.Forms.FormStartPosition]::CenterScreen
 $owner.FormBorderStyle=[Windows.Forms.FormBorderStyle]::FixedDialog
 $owner.ClientSize=[Drawing.Size]::new(300,70)
 $owner.ShowInTaskbar=$true
 $owner.TopMost=$true
 $owner.MinimizeBox=$false
 $owner.MaximizeBox=$false
 $owner.ControlBox=$false
 $label=[Windows.Forms.Label]::new()
 $label.Text=$Title
 $label.Dock=[Windows.Forms.DockStyle]::Fill
 $label.TextAlign=[Drawing.ContentAlignment]::MiddleCenter
 $owner.Controls.Add($label)
 $owner.Show()
 $owner.BringToFront()
 $owner.Activate()
 # Process initial window creation/activation before starting the modal dialog.
 [Windows.Forms.Application]::DoEvents()
 return $owner
}
