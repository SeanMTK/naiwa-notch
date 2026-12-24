[Setup]
AppId=Naifrog.Notch
AppName=Naifrog
AppVersion={#AppVersion}
DefaultDirName={localappdata}\Programs\Naifrog
PrivilegesRequired=lowest
DisableProgramGroupPage=yes
DisableFinishedPage=yes
UninstallDisplayIcon={app}\Naifrog.exe
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.19041
Compression=lzma2
SolidCompression=yes
OutputDir=..\build\dist
OutputBaseFilename=Naifrog-Windows-x64
SetupIconFile=Naifrog.ico
WizardStyle=modern
[Files]
Source: "..\build\win\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs
[Icons]
Name: "{userprograms}\Naifrog"; Filename: "{app}\Naifrog.exe"
Name: "{userdesktop}\奶蛙 Naifrog"; Filename: "{app}\Naifrog.exe"
[Run]
Filename: "{app}\Naifrog.exe"; Flags: nowait skipifsilent
