#ifndef AppVersion
  #error AppVersion must be supplied by the build workflow
#endif

[Setup]
AppId={{7A7E9DCE-9860-4EB9-B760-5B70A37B8B36}
AppName=RengarMusic
AppVersion={#AppVersion}
AppPublisher=RengarJS
DefaultDirName={autopf}\RengarMusic
DefaultGroupName=RengarMusic
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\..\build\installPackages
OutputBaseFilename=RengarMusic-{#AppVersion}-windows-x64-setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\RengarMusic.exe
LicenseFile=license.txt
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ChangesAssociations=yes

[Registry]
Root: HKCU; Subkey: "Software\Classes\RengarMusic.Source"; ValueType: string; ValueData: "JavaScript"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\RengarMusic.Source\shell\open\command"; ValueType: string; ValueData: """{app}\RengarMusic.exe"" ""%1"""
Root: HKCU; Subkey: "Software\Classes\.js\OpenWithProgids"; ValueName: "RengarMusic.Source"; ValueType: string; ValueData: ""; Flags: uninsdeletevalue

[Languages]
Name: "chinesesimplified"; MessagesFile: "ChineseSimplified.isl"

[Tasks]
Name: "desktopicon"; Description: "创建桌面快捷方式"; Flags: unchecked

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\RengarMusic"; Filename: "{app}\RengarMusic.exe"
Name: "{autodesktop}\RengarMusic"; Filename: "{app}\RengarMusic.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\RengarMusic.exe"; Description: "启动 RengarMusic"; Flags: nowait postinstall skipifsilent
Filename: "{app}\RengarMusic.exe"; Flags: nowait skipifnotsilent; Check: IsAppUpdate

[Code]
function IsAppUpdate: Boolean;
begin
  Result := WizardSilent and (ExpandConstant('{param:RENGARUPDATE|0}') = '1');
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  I: Integer;
begin
  Result := '';
  if not IsAppUpdate then Exit;
  if not FileExists(ExpandConstant('{app}\RengarMusic.exe')) then
  begin
    Result := '未找到原安装目录，请手动运行安装包。';
    Exit;
  end;
  for I := 1 to 150 do
  begin
    if not CheckForMutexes('Local\RengarMusic.Source') then Exit;
    Sleep(100);
  end;
  Result := 'RengarMusic 仍在运行，已取消更新。请退出所有实例后重试。';
end;
