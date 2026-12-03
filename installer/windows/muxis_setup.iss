; MUXIS Windows Installer Script (Inno Setup 6)
; Builds a standard Windows installer (.exe) that registers MUXIS in
; Windows Installed Apps, Start Menu / Windows Search, and optional Desktop shortcut.

#define MyAppName "MUXIS"
#define MyAppPublisher "MUXIS Audio"
#define MyAppURL "https://didaralif.github.io/muxis/"
#define MyAppExeName "muxis.exe"

#ifndef MyAppVersion
  #define MyAppVersion "1.2.25"
#endif

#ifndef ReleaseDir
  #define ReleaseDir "..\..\build\windows\x64\runner\Release"
#endif

#ifndef OutputDir
  #define OutputDir "..\.."
#endif

#ifndef OutputBaseName
  #define OutputBaseName "Muxis-Windows-x64-Setup"
#endif

[Setup]
AppId={{B48C8D26-4E9B-4A6D-94B3-5E1B8E4C7712}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
AppUpdatesURL={#MyAppURL}
DefaultDirName={autopf}\MUXIS
DefaultGroupName={#MyAppName}
AllowNoIcons=yes
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
OutputDir={#OutputDir}
OutputBaseFilename={#OutputBaseName}
SetupIconFile=..\..\assets\brand\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=force
RestartApplications=yes
ChangesAssociations=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#ReleaseDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\{#MyAppExeName}"; Comment: "Cross-Platform High-Fidelity Music Streaming & Local Player"
Name: "{autoprograms}\Uninstall {#MyAppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Registry]
; ProgID & Capabilities for Windows "Open with" and Settings -> Default Apps
Root: HKA; Subkey: "Software\Classes\Muxis.AudioFile"; ValueType: string; ValueName: ""; ValueData: "MUXIS Audio File"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\Muxis.AudioFile"; ValueType: string; ValueName: "FriendlyTypeName"; ValueData: "MUXIS Audio File"
Root: HKA; Subkey: "Software\Classes\Muxis.AudioFile\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: "{app}\{#MyAppExeName},0"
Root: HKA; Subkey: "Software\Classes\Muxis.AudioFile\shell\open"; ValueType: string; ValueName: ""; ValueData: "Play in MUXIS"
Root: HKA; Subkey: "Software\Classes\Muxis.AudioFile\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\{#MyAppExeName}"" ""%1"""
Root: HKA; Subkey: "Software\Classes\Applications\{#MyAppExeName}"; ValueType: string; ValueName: "FriendlyAppName"; ValueData: "{#MyAppName}"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\Applications\{#MyAppExeName}\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\{#MyAppExeName}"" ""%1"""
Root: HKA; Subkey: "Software\Clients\Media\MUXIS\Capabilities"; ValueType: string; ValueName: "ApplicationName"; ValueData: "{#MyAppName}"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Clients\Media\MUXIS\Capabilities"; ValueType: string; ValueName: "ApplicationDescription"; ValueData: "MUXIS High-Fidelity Music Streaming & Local Audio Player"
Root: HKA; Subkey: "Software\RegisteredApplications"; ValueType: string; ValueName: "MUXIS"; ValueData: "Software\Clients\Media\MUXIS\Capabilities"; Flags: uninsdeletevalue

Root: HKA; Subkey: "Software\Classes\.mp3\OpenWithProgids"; ValueType: none; ValueName: "Muxis.AudioFile"; Flags: uninsdeletevalue
Root: HKA; Subkey: "Software\Clients\Media\MUXIS\Capabilities\FileAssociations"; ValueType: string; ValueName: ".mp3"; ValueData: "Muxis.AudioFile"
Root: HKA; Subkey: "Software\Classes\.flac\OpenWithProgids"; ValueType: none; ValueName: "Muxis.AudioFile"; Flags: uninsdeletevalue
Root: HKA; Subkey: "Software\Clients\Media\MUXIS\Capabilities\FileAssociations"; ValueType: string; ValueName: ".flac"; ValueData: "Muxis.AudioFile"
Root: HKA; Subkey: "Software\Classes\.m4a\OpenWithProgids"; ValueType: none; ValueName: "Muxis.AudioFile"; Flags: uninsdeletevalue
Root: HKA; Subkey: "Software\Clients\Media\MUXIS\Capabilities\FileAssociations"; ValueType: string; ValueName: ".m4a"; ValueData: "Muxis.AudioFile"
Root: HKA; Subkey: "Software\Classes\.aac\OpenWithProgids"; ValueType: none; ValueName: "Muxis.AudioFile"; Flags: uninsdeletevalue
Root: HKA; Subkey: "Software\Clients\Media\MUXIS\Capabilities\FileAssociations"; ValueType: string; ValueName: ".aac"; ValueData: "Muxis.AudioFile"
Root: HKA; Subkey: "Software\Classes\.wav\OpenWithProgids"; ValueType: none; ValueName: "Muxis.AudioFile"; Flags: uninsdeletevalue
Root: HKA; Subkey: "Software\Clients\Media\MUXIS\Capabilities\FileAssociations"; ValueType: string; ValueName: ".wav"; ValueData: "Muxis.AudioFile"
Root: HKA; Subkey: "Software\Classes\.ogg\OpenWithProgids"; ValueType: none; ValueName: "Muxis.AudioFile"; Flags: uninsdeletevalue
Root: HKA; Subkey: "Software\Clients\Media\MUXIS\Capabilities\FileAssociations"; ValueType: string; ValueName: ".ogg"; ValueData: "Muxis.AudioFile"
Root: HKA; Subkey: "Software\Classes\.opus\OpenWithProgids"; ValueType: none; ValueName: "Muxis.AudioFile"; Flags: uninsdeletevalue
Root: HKA; Subkey: "Software\Clients\Media\MUXIS\Capabilities\FileAssociations"; ValueType: string; ValueName: ".opus"; ValueData: "Muxis.AudioFile"
Root: HKA; Subkey: "Software\Classes\.wma\OpenWithProgids"; ValueType: none; ValueName: "Muxis.AudioFile"; Flags: uninsdeletevalue
Root: HKA; Subkey: "Software\Clients\Media\MUXIS\Capabilities\FileAssociations"; ValueType: string; ValueName: ".wma"; ValueData: "Muxis.AudioFile"
Root: HKA; Subkey: "Software\Classes\.aiff\OpenWithProgids"; ValueType: none; ValueName: "Muxis.AudioFile"; Flags: uninsdeletevalue
Root: HKA; Subkey: "Software\Clients\Media\MUXIS\Capabilities\FileAssociations"; ValueType: string; ValueName: ".aiff"; ValueData: "Muxis.AudioFile"
Root: HKA; Subkey: "Software\Classes\.aif\OpenWithProgids"; ValueType: none; ValueName: "Muxis.AudioFile"; Flags: uninsdeletevalue
Root: HKA; Subkey: "Software\Clients\Media\MUXIS\Capabilities\FileAssociations"; ValueType: string; ValueName: ".aif"; ValueData: "Muxis.AudioFile"

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall
