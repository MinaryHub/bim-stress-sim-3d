; BIM StressSim 3D — Windows x64 Inno Setup Installer Script
; Compiled via: ISCC.exe /DAppVersion=4.1.2 /DOutputBaseFilename=BIM-StressSim-3D-v4.1.2-windows-x64-setup windows\installer\bim_stress_sim.iss

#ifndef AppVersion
  #define AppVersion "4.1.2"
#endif

#ifndef OutputBaseFilename
  #define OutputBaseFilename "BIM-StressSim-3D-Setup"
#endif

#define AppName "BIM StressSim 3D"
#define AppPublisher "MinaryHub"
#define AppURL "https://github.com/MinaryHub/bim-stress-sim-3d"
#define AppExeName "bim_stress_sim.exe"

[Setup]
AppId={{8E9B7D4C-4F1A-4D53-9A2E-1C6B9F8E4101}}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} v{#AppVersion}
AppPublisher={#AppPublisher}
AppPublisherURL={#AppURL}
AppSupportURL={#AppURL}/issues
AppUpdatesURL={#AppURL}/releases
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExeName}
UninstallDisplayName={#AppName} v{#AppVersion}
OutputDir=..\..\build\windows\installer
OutputBaseFilename={#OutputBaseFilename}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
RestartApplications=no
ChangesAssociations=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "associatebims"; Description: "Associate .bims project files with {#AppName}"; GroupDescription: "File Associations"

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExeName}"; IconFilename: "{app}\{#AppExeName}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; IconFilename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Registry]
Root: HKA; Subkey: "Software\Classes\.bims"; ValueType: string; ValueName: ""; ValueData: "BimStressSimProject"; Flags: uninsdeletevalue; Tasks: associatebims
Root: HKA; Subkey: "Software\Classes\BimStressSimProject"; ValueType: string; ValueName: ""; ValueData: "BIM StressSim 3D Project"; Flags: uninsdeletekey; Tasks: associatebims
Root: HKA; Subkey: "Software\Classes\BimStressSimProject\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: "{app}\{#AppExeName},0"; Tasks: associatebims
Root: HKA; Subkey: "Software\Classes\BimStressSimProject\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\{#AppExeName}"" ""%1"""; Tasks: associatebims

[Run]
Filename: "{app}\{#AppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(AppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent
