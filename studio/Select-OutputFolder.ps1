param([string]$ProjectDirectory,[switch]$ProbeOnly)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
# Windows Vista+ common item dialog in folder-picking mode. No external dependencies.
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace LectureForge {
 [ComImport, Guid("42f85136-db7e-439c-85f1-e4075d135fc8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
 interface IFileDialog {
  [PreserveSig] int Show(IntPtr owner);
  void SetFileTypes(uint count, IntPtr specs);
  void SetFileTypeIndex(uint index);
  void GetFileTypeIndex(out uint index);
  void Advise(IntPtr events, out uint cookie);
  void Unadvise(uint cookie);
  void SetOptions(uint options);
  void GetOptions(out uint options);
  void SetDefaultFolder(IShellItem item);
  void SetFolder(IShellItem item);
  void GetFolder(out IShellItem item);
  void GetCurrentSelection(out IShellItem item);
  void SetFileName([MarshalAs(UnmanagedType.LPWStr)] string name);
  void GetFileName(out IntPtr name);
  void SetTitle([MarshalAs(UnmanagedType.LPWStr)] string title);
  void SetOkButtonLabel([MarshalAs(UnmanagedType.LPWStr)] string label);
  void SetFileNameLabel([MarshalAs(UnmanagedType.LPWStr)] string label);
  void GetResult(out IShellItem result);
  void AddPlace(IShellItem item, uint alignment);
  void SetDefaultExtension([MarshalAs(UnmanagedType.LPWStr)] string extension);
  void Close(int hr);
  void SetClientGuid(ref Guid guid);
  void ClearClientData();
  void SetFilter(IntPtr filter);
 }
 [ComImport, Guid("43826d1e-e718-42ee-bc55-a1e261c37bfe"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
 interface IShellItem {
  void BindToHandler(IntPtr bc, ref Guid bhid, ref Guid riid, out IntPtr value);
  void GetParent(out IShellItem parent);
  void GetDisplayName(uint sigdn, out IntPtr name);
  void GetAttributes(uint mask, out uint attributes);
  void Compare(IShellItem other, uint hint, out int order);
 }
 public static class FolderPicker {
  [DllImport("shell32.dll", CharSet=CharSet.Unicode, PreserveSig=false)]
  static extern void SHCreateItemFromParsingName(string path, IntPtr context, ref Guid riid, [MarshalAs(UnmanagedType.Interface)] out IShellItem item);
  static IFileDialog Create(string initial) {
   var dialog=(IFileDialog)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("dc1c5a9c-e88a-4dde-a5a1-60f82a20aef7")));
   try {
    uint options; dialog.GetOptions(out options);
    // Pick folders, filesystem only, existing path, do not change process CWD.
    dialog.SetOptions(options | 0x20u | 0x40u | 0x800u | 0x8u);
    dialog.SetTitle("Choose PowerPoint output folder");
    dialog.SetOkButtonLabel("Select folder");
    if (!String.IsNullOrEmpty(initial) && System.IO.Directory.Exists(initial)) {
     IShellItem item=null;
     try { Guid iid=typeof(IShellItem).GUID; SHCreateItemFromParsingName(initial,IntPtr.Zero,ref iid,out item); dialog.SetFolder(item); }
     finally { if(item!=null) Marshal.ReleaseComObject(item); }
    }
    return dialog;
   } catch { Marshal.ReleaseComObject(dialog); throw; }
  }
  public static bool Probe(string initial) {
   var dialog=Create(initial);
   try { uint options; dialog.GetOptions(out options); return (options & 0x868u)==0x868u; }
   finally { Marshal.ReleaseComObject(dialog); }
  }
  public static string Choose(IntPtr owner,string initial) {
   var dialog=Create(initial);
   IShellItem result=null;IntPtr name=IntPtr.Zero;
   try {
    int hr=dialog.Show(owner);
    if(hr==unchecked((int)0x800704c7)) return null;
    Marshal.ThrowExceptionForHR(hr);
    dialog.GetResult(out result); result.GetDisplayName(0x80058000u,out name);
    return Marshal.PtrToStringUni(name);
   } finally { if(name!=IntPtr.Zero) Marshal.FreeCoTaskMem(name); if(result!=null) Marshal.ReleaseComObject(result); Marshal.ReleaseComObject(dialog); }
  }
 }
}
'@
if($ProbeOnly){if(![LectureForge.FolderPicker]::Probe($ProjectDirectory)){throw 'Modern folder dialog did not initialize.'};'Modern Explorer folder picker prepared successfully.';return}
Import-Module (Join-Path $PSScriptRoot 'Production.psm1') -Force
. (Join-Path $PSScriptRoot 'PickerOwner.ps1')
$file=Join-Path $ProjectDirectory 'folder-choice.json'
$mutex=[Threading.Mutex]::new($false,('Local\LF-Folder-'+[IO.Path]::GetFileName($ProjectDirectory)));$held=$false;$owner=$null
try{
 try{$held=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$held=$true};if(-not $held){return}
 $pending=Read-LFSharedJson $file
 $initial=[string]$pending.initial_folder
 if(-not $initial -or -not [IO.Path]::IsPathRooted($initial) -or !(Test-Path -LiteralPath $initial -PathType Container)){$initial=$ProjectDirectory}
 Write-LFJson $file @{state='choosing'}
 $owner=New-LFPickerOwner 'LectureForge - Choose output folder'
 $selected=[LectureForge.FolderPicker]::Choose($owner.Handle,$initial)
 Write-LFJson $file @{state=if($selected){'selected'}else{'cancelled'};path=$selected;timestamp=[DateTime]::UtcNow.ToString('o')}
}catch{Write-LFJson $file @{state='error';error=$_.Exception.Message;timestamp=[DateTime]::UtcNow.ToString('o')}}
finally{if($owner){$owner.Dispose()};if($held){$mutex.ReleaseMutex()};$mutex.Dispose()}
