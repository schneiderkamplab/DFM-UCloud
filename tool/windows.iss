#define Bundle "..\build\windows\x64\runner\Release"
#define Version GetFileVersion(Bundle + "\ucloud_app.exe")
[Setup]
AppId=dk.sdu.ucloud_app
AppName=UCloud
AppVersion={#Version}
DefaultDirName={localappdata}\Programs\UCloud
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\build
OutputBaseFilename=UCloud-Setup
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\ucloud_app.exe
Compression=lzma2
SolidCompression=yes

[Files]
Source: "{#Bundle}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\UCloud"; Filename: "{app}\ucloud_app.exe"
