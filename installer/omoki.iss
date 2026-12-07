; 오목이 윈도우 설치 파일 (OmokiSetup.exe) - GitHub Actions 가 Inno Setup 으로 만들어요
; 관리자 권한 없이 내 계정에만 설치: %LOCALAPPDATA%\Programs\Omoki

#ifndef AppVer
  #define AppVer "0.0.0"
#endif

[Setup]
AppId={{6F1C2A7E-0B5D-4E2B-9A61-0D7C9E3B5A11}
AppName=오목이
AppVerName=오목이 {#AppVer}
AppVersion={#AppVer}
AppPublisher=Adecco IT Helpdesk
DefaultDirName={localappdata}\Programs\Omoki
UsePreviousAppDir=no
PrivilegesRequired=lowest
DisableWelcomePage=yes
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableReadyPage=yes
CloseApplications=no
SetupIconFile=..\windows\omoki.ico
UninstallDisplayIcon={app}\omoki.ico
UninstallDisplayName=오목이
OutputDir=..\out
OutputBaseFilename=OmokiSetup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
WizardSizePercent=100

[Languages]
Name: "ko"; MessagesFile: "Korean.isl"

[Messages]
ko.FinishedHeadingLabel=오목이 설치가 끝났어요!
ko.FinishedLabel=화면 오른쪽 아래에 오목이가 나타나요.%n처음 켜질 때 사용 방법 안내가 열려요.%n%n관리자에게 받은 아이디로 로그인하면 구글 캘린더·지메일이 연결돼요.
ko.ClickFinish=[마침]을 누르면 오목이가 켜져요.

[Files]
Source: "..\windows\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion

[Run]
Filename: "{sys}\wscript.exe"; Parameters: """{app}\start.vbs"""; Description: "오목이 바로 켜기"; Flags: postinstall nowait skipifsilent

[UninstallDelete]
Type: files; Name: "{userdesktop}\Omoki.lnk"
Type: files; Name: "{userprograms}\Omoki.lnk"
Type: files; Name: "{userstartup}\Omoki.lnk"
Type: filesandordirs; Name: "{app}"

[Code]
procedure StopOmoki();
var
  rc: Integer;
begin
  Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
    '-NoProfile -ExecutionPolicy Bypass -Command "Get-CimInstance Win32_Process -Filter ''Name=''''powershell.exe'''''' | Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -like ''*Omoki.ps1*'' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }"',
    '', SW_HIDE, ewWaitUntilTerminated, rc);
  Sleep(800);
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  StopOmoki();
  Result := '';
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usUninstall then StopOmoki();
end;
