; Inno Setup script: builds Printivo-Setup.exe from the Flutter Windows release folder.
#define AppName "Printivo"
#define AppVersion "1.0.0"

[Setup]
AppId={{6A0C5E7B-3B71-4C55-9E2A-8B7F0D1C2A11}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher=Printivo
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
OutputDir=..\..
OutputBaseFilename=Printivo-Setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\printivo.exe
Compression=lzma2
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
WizardStyle=modern

[Languages]
Name: "arabic"; MessagesFile: "compiler:Languages\Arabic.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\printivo.exe"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\printivo.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\printivo.exe"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent
