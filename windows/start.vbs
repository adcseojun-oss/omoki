' Omoki launcher (no console window)
Set fso = CreateObject("Scripting.FileSystemObject")
Set sh = CreateObject("WScript.Shell")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
win = sh.ExpandEnvironmentStrings("%SystemRoot%")

' 32-bit launcher (e.g. installer): Sysnative = real 64-bit System32 (only visible to 32-bit processes)
sys = win & "\System32"
If fso.FolderExists(win & "\Sysnative") Then sys = win & "\Sysnative"
args = " -NoProfile -NonInteractive -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File """ & dir & "\Omoki.ps1"""
psDirect = sys & "\WindowsPowerShell\v1.0\powershell.exe"
If Not fso.FileExists(psDirect) Then psDirect = "powershell.exe"

build = 0
On Error Resume Next
Set wmi = GetObject("winmgmts:\\.\root\cimv2")
For Each os In wmi.ExecQuery("Select BuildNumber from Win32_OperatingSystem")
  build = CLng(os.BuildNumber)
Next
On Error GoTo 0

ran = False
' Windows 10 1903+: headless console (no Windows Terminal window)
If build >= 18362 And fso.FileExists(sys & "\conhost.exe") Then
  On Error Resume Next
  ' conhost runs as 64-bit and cannot see Sysnative, so give it plain powershell.exe
  sh.Run """" & sys & "\conhost.exe"" --headless powershell.exe" & args, 0, False
  If Err.Number = 0 Then ran = True
  Err.Clear
  On Error GoTo 0
End If
If Not ran Then sh.Run """" & psDirect & """" & args, 0, False
