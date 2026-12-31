#define AppName "Downloads Tray"
#ifndef AppVersion
  #define AppVersion "1.0.4"
#endif
#define Program "{app}\app\DownloadsTray.exe"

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
UninstallDisplayIcon={#Program}
OutputDir=..\dist
OutputBaseFilename=DownloadsTray-Setup-{#AppVersion}-x64
Compression=lzma2/max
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
Source: "..\app\DownloadsTray.exe"; DestDir: "{app}\app"; Flags: ignoreversion
Source: "..\app\DocumentPreview.exe"; DestDir: "{app}\app"; Flags: ignoreversion
Source: "..\LICENSE"; DestDir: "{app}"; Flags: ignoreversion
Source: "legacy-1.0.3.txt"; Flags: dontcopy

[Icons]
Name: "{userprograms}\Downloads Tray"; Filename: "{#Program}"; WorkingDir: "{app}\app"
Name: "{userstartup}\Downloads Tray"; Filename: "{#Program}"; Parameters: "-Login"; WorkingDir: "{app}\app"; Tasks: startup

[InstallDelete]
Type: files; Name: "{userstartup}\Downloads Tray.lnk"; Tasks: not startup

[Run]
Filename: "{#Program}"; WorkingDir: "{app}\app"; Description: "{cm:Launch}"; Flags: postinstall nowait skipifsilent

[UninstallRun]
Filename: "{#Program}"; Parameters: "-ExitApp"; WorkingDir: "{app}\app"; Flags: runhidden waituntilterminated skipifdoesntexist; RunOnceId: "ExitDownloadsTray"

[UninstallDelete]
Type: files; Name: "{localappdata}\DownloadsTray\folder.txt"
Type: files; Name: "{localappdata}\DownloadsTray\sort.txt"
Type: files; Name: "{localappdata}\DownloadsTray\browser-progress"
Type: files; Name: "{localappdata}\DownloadsTray\tray-entry.txt"
Type: dirifempty; Name: "{localappdata}\DownloadsTray"
Type: files; Name: "{userstartup}\Downloads Tray.lnk"
Type: files; Name: "{app}\app\bez-podgladu"
Type: files; Name: "{app}\app\blad.txt"
Type: dirifempty; Name: "{app}\app"
Type: dirifempty; Name: "{app}"

[Code]
function OpenEvent(Access: Cardinal; Inherit: Boolean; Name: String): THandle;
  external 'OpenEventW@kernel32.dll stdcall';
function SetEvent(Handle: THandle): Boolean;
  external 'SetEvent@kernel32.dll stdcall';
function CloseHandle(Handle: THandle): Boolean;
  external 'CloseHandle@kernel32.dll stdcall';
function Attributes(Name: String): Cardinal;
  external 'GetFileAttributesW@kernel32.dll stdcall';

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  H: THandle;
  I: Integer;
begin
  Result := '';
  H := OpenEvent(2, False, 'Local\DownloadsTray.PS.1.Stop');
  if H = 0 then exit;
  SetEvent(H);
  CloseHandle(H);
  for I := 1 to 60 do begin
    Sleep(100);
    H := OpenEvent(2, False, 'Local\DownloadsTray.PS.1.Stop');
    if H = 0 then exit;
    CloseHandle(H);
  end;
  if ActiveLanguage = 'polish' then
    Result := 'Zamknij Downloads Tray i spróbuj ponownie.'
  else Result := 'Close Downloads Tray and retry.';
end;

function PlainPath(Base, Name: String): Boolean;
begin
  Result := False;
  while Length(Name) > Length(Base) do begin
    if (Attributes(Name) and $400) <> 0 then exit;
    Name := ExtractFileDir(Name);
  end;
  Result := Name = Base;
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  Lines: TArrayOfString;
  Base, Name, Rel, Dir: String;
  I: Integer;
begin
  if CurStep <> ssPostInstall then exit;
  Base := ExpandConstant('{app}');
  if not FileExists(Base + '\runtime\pwsh.exe') then exit;
  if not FileExists(Base + '\app\DownloadsTray.ps1') then exit;
  { Only retire unmodified files from the legacy package. Keep unrelated files. }
  ExtractTemporaryFile('legacy-1.0.3.txt');
  if not LoadStringsFromFile(ExpandConstant('{tmp}\legacy-1.0.3.txt'), Lines) then exit;
  for I := 0 to GetArrayLength(Lines)-1 do begin
    Rel := Copy(Lines[I], 66, Length(Lines[I]));
    if ((Pos('runtime\', Rel) = 1) or (Pos('app\', Rel) = 1)) and (Pos('..', Rel) = 0) then begin
      Name := Base + '\' + Rel;
      if FileExists(Name) and PlainPath(Base, Name) then begin
        try
          if CompareText(GetSHA256OfFile(Name), Copy(Lines[I], 1, 64)) = 0 then begin
            DeleteFile(Name);
            Dir := ExtractFileDir(Name);
            while (Length(Dir) > Length(Base)) and RemoveDir(Dir) do Dir := ExtractFileDir(Dir);
          end;
        except
          Log('Retaining a legacy file in use.');
        end;
      end;
    end;
  end;
end;
