#define AppName "Downloads Tray"
#ifndef AppVersion
  #define AppVersion "1.0.3"
#endif
#define Pwsh "{app}\runtime\pwsh.exe"

[Setup]
AppId=antek80.DownloadsTray
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher=antek80
AppPublisherURL=https://github.com/antek80/DownloadsTray
AppSupportURL=https://github.com/antek80/DownloadsTray/issues
AppUpdatesURL=https://github.com/antek80/DownloadsTray/releases
VersionInfoVersion={#AppVersion}.0
VersionInfoDescription=Downloads Tray Setup
DefaultDirName={localappdata}\Programs\DownloadsTray
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.22000
DisableProgramGroupPage=yes
DisableDirPage=yes
WizardStyle=modern
UninstallDisplayIcon={app}\app\DownloadsTray.ico
OutputDir=..\dist
OutputBaseFilename=DownloadsTray-Setup-{#AppVersion}-x64
Compression=lzma2/fast
SolidCompression=yes
CloseApplications=yes
RestartApplications=no
ShowLanguageDialog=auto
UsePreviousTasks=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "polish"; MessagesFile: "compiler:Languages\Polish.isl"

[CustomMessages]
english.StartAtLogin=Start Downloads Tray at sign-in
polish.StartAtLogin=Uruchamiaj Downloads Tray przy logowaniu
english.Launch=Launch Downloads Tray
polish.Launch=Uruchom Downloads Tray

[Tasks]
Name: "startup"; Description: "{cm:StartAtLogin}"; Flags: unchecked

[Files]
Source: "..\app\DownloadsTray.ps1"; DestDir: "{app}\app"; Flags: ignoreversion
Source: "..\app\DocumentPreview.exe"; DestDir: "{app}\app"; Flags: ignoreversion
Source: "..\app\BrowserProgress.dll"; DestDir: "{app}\app"; Flags: ignoreversion
Source: "..\app\DownloadsTray.ico"; DestDir: "{app}\app"; Flags: ignoreversion
Source: "..\app\*.xaml"; DestDir: "{app}\app"; Flags: ignoreversion
Source: "..\LICENSE"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\build\runtime\*"; DestDir: "{app}\runtime"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{userprograms}\Downloads Tray"; Filename: "{#Pwsh}"; Parameters: "-NoLogo -NoProfile -STA -WindowStyle Hidden -File ""{app}\app\DownloadsTray.ps1"""; WorkingDir: "{app}\app"; IconFilename: "{app}\app\DownloadsTray.ico"

[Run]
Filename: "{#Pwsh}"; Parameters: "-NoLogo -NoProfile -STA -WindowStyle Hidden -File ""{app}\app\DownloadsTray.ps1"" -SetStartup"; WorkingDir: "{app}\app"; Tasks: startup; Flags: runhidden waituntilterminated
Filename: "{#Pwsh}"; Parameters: "-NoLogo -NoProfile -STA -WindowStyle Hidden -File ""{app}\app\DownloadsTray.ps1"""; WorkingDir: "{app}\app"; Description: "{cm:Launch}"; Flags: postinstall nowait skipifsilent runhidden

[UninstallRun]
Filename: "{#Pwsh}"; Parameters: "-NoLogo -NoProfile -STA -WindowStyle Hidden -File ""{app}\app\DownloadsTray.ps1"" -ExitApp"; WorkingDir: "{app}\app"; Flags: runhidden waituntilterminated skipifdoesntexist; RunOnceId: "ExitDownloadsTray"

[UninstallDelete]
Type: files; Name: "{localappdata}\DownloadsTray\folder.txt"
Type: files; Name: "{localappdata}\DownloadsTray\sort.txt"
Type: files; Name: "{localappdata}\DownloadsTray\browser-progress"
Type: dirifempty; Name: "{localappdata}\DownloadsTray"
Type: files; Name: "{userstartup}\Downloads Tray.lnk"
Type: files; Name: "{app}\app\bez-podgladu"
Type: files; Name: "{app}\app\blad.txt"
Type: dirifempty; Name: "{app}\app"
Type: dirifempty; Name: "{app}"
