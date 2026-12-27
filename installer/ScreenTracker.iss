[Setup]
AppId=ScreenTracker.Windows
AppName=ScreenTracker
AppVersion=1.2.2
VersionInfoVersion=1.2.2.0
VersionInfoDescription=ScreenTracker Setup
DefaultDirName={localappdata}\ScreenTracker\App
DisableDirPage=yes
DisableProgramGroupPage=yes

PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir=..\dist
OutputBaseFilename=Setup
SetupIconFile=..\desktop\app.ico
UninstallDisplayIcon={app}\ScreenTracker.exe
WizardStyle=modern
DisableWelcomePage=no
Compression=lzma2/fast
SolidCompression=yes
CloseApplications=no
RestartApplications=no

[Tasks]
Name: "startmenu"; Description: "Create a Start menu shortcut"
Name: "desktopicon"; Description: "Create a desktop shortcut"
Name: "startup"; Description: "Start tracking in the system tray when I sign in to Windows"

[Files]
Source: "{#Payload}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs

[Icons]
Name: "{userprograms}\ScreenTracker"; Filename: "{app}\ScreenTracker.exe"; Tasks: startmenu
Name: "{userdesktop}\ScreenTracker"; Filename: "{app}\ScreenTracker.exe"; Tasks: desktopicon

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "ScreenTracker"; ValueData: """{app}\ScreenTracker.exe"" --tray"; Tasks: startup

[Run]
Filename: "{app}\ScreenTracker.exe"; Description: "Open ScreenTracker"; Flags: nowait postinstall skipifsilent

[Code]
function TrackerRunning(): Boolean;
begin
  Result := (CompareText(ExpandConstant('{app}'), ExpandConstant('{localappdata}\ScreenTracker\App')) = 0) and
    FileExists(ExpandConstant('{app}\ScreenTracker.exe')) and
    CheckForMutexes('Local\ScreenTracker-Windows-v1');
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  if TrackerRunning() then
    Result := 'Right-click ScreenTracker in the system tray and choose Exit, then try again.';
end;

function InitializeUninstall(): Boolean;
begin
  Result := not TrackerRunning();
  if not Result then
    MsgBox('Right-click ScreenTracker in the system tray and choose Exit before uninstalling.', mbInformation, MB_OK);
end;

procedure RemoveStartup();
var
  Value: String;
  Key: String;
begin
  Key := 'Software\Microsoft\Windows\CurrentVersion\Run';
  if RegQueryStringValue(HKCU, Key, 'ScreenTracker', Value) and
    (CompareText(Value, ExpandConstant('"{app}\ScreenTracker.exe" --tray')) = 0) then
    RegDeleteValue(HKCU, Key, 'ScreenTracker');
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if (CurStep = ssPostInstall) and not WizardIsTaskSelected('startup') then RemoveStartup();
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usUninstall then RemoveStartup();
end;
