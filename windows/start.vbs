' Omoki launcher (no console window)
Set fso = CreateObject("Scripting.FileSystemObject")
Set sh = CreateObject("WScript.Shell")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
ps = "powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File """ & dir & "\Omoki.ps1"""

build = 0
On Error Resume Next
Set wmi = GetObject("winmgmts:\\.\root\cimv2")
For Each os In wmi.ExecQuery("Select BuildNumber from Win32_OperatingSystem")
  build = CLng(os.BuildNumber)
Next
On Error GoTo 0

' Windows 10 1903+: headless console (no Windows Terminal window)
If build >= 18362 Then
  sh.Run "conhost.exe --headless " & ps, 0, False
Else
  sh.Run ps, 0, False
End If
