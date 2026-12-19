; Muse for Windows: the installer and its uninstaller (Inno Setup 6).
; Build: ISCC /DAppVersion=1.16.7 /DSrc=<folder with Muse.exe, README.md, muse-pack> /O<out> muse.iss

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef Src
  #define Src "..\..\out\Muse"
#endif

[Setup]
AppId={{6F1B2C4E-7A3D-4E8B-9C51-4D0E2A7B9F13}
AppName=Muse
AppVersion={#AppVersion}
AppVerName=Muse {#AppVersion}
AppPublisher=Comaru | Code
AppPublisherURL=https://github.com/comarucode/muse
AppSupportURL=https://github.com/comarucode/muse/issues
AppUpdatesURL=https://github.com/comarucode/muse/releases
AppCopyright=Comaru | Code
VersionInfoVersion={#AppVersion}
VersionInfoProductName=Muse
VersionInfoDescription=Muse — установка
; For this user by default (no admin rights), or for everyone if asked.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
DefaultDirName={autopf}\Muse
DefaultGroupName=Muse
DisableProgramGroupPage=yes
DisableWelcomePage=no
DisableReadyPage=no
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
#if Ver >= EncodeVer(6,6,0)
WizardStyle=modern dark
#else
WizardStyle=modern
#endif
WizardSizePercent=110
WizardImageFile=wizard-100.bmp,wizard-150.bmp,wizard-200.bmp
WizardSmallImageFile=small-100.bmp,small-150.bmp,small-200.bmp
WizardImageStretch=no
WizardImageBackColor=$000000
SetupIconFile=muse.ico
UninstallDisplayIcon={app}\Muse.exe
UninstallDisplayName=Muse
Compression=lzma2/ultra64
SolidCompression=yes
LZMAUseSeparateProcess=yes
OutputBaseFilename=Muse-{#AppVersion}-setup
ChangesAssociations=yes
CloseApplications=force
RestartApplications=no
UsedUserAreasWarning=no
ShowLanguageDialog=auto

[Languages]
Name: "ru"; MessagesFile: "compiler:Languages\Russian.isl"
Name: "en"; MessagesFile: "compiler:Default.isl"

[CustomMessages]
ru.Desktop=Ярлык на рабочем столе
ru.Shortcuts=Ярлыки:
ru.Files=Файлы:
ru.AssocMuse=Открывать плейлисты .muse в Muse
ru.AssocAudio=Добавить Muse в «Открыть с помощью» для MP3, FLAC, M4A, OGG, WAV
ru.PlaylistType=Плейлист Muse
ru.AudioType=Звук для Muse
ru.Launch=Запустить Muse
ru.KeepData=Удалить и медиатеку Muse — любимое, плейлисты, историю и настройки?%n%nЕсли оставить, они вернутся, когда Muse установят снова.
en.Desktop=Desktop shortcut
en.Shortcuts=Shortcuts:
en.Files=Files:
en.AssocMuse=Open .muse playlists with Muse
en.AssocAudio=Add Muse to "Open with" for MP3, FLAC, M4A, OGG, WAV
en.PlaylistType=Muse playlist
en.AudioType=Sound for Muse
en.Launch=Start Muse
en.KeepData=Also delete the Muse library — liked songs, playlists, history and settings?%n%nKept, they come back when Muse is installed again.

[Tasks]
Name: "desktopicon"; Description: "{cm:Desktop}"; GroupDescription: "{cm:Shortcuts}"
Name: "assocmuse"; Description: "{cm:AssocMuse}"; GroupDescription: "{cm:Files}"
Name: "assocaudio"; Description: "{cm:AssocAudio}"; GroupDescription: "{cm:Files}"

[Files]
Source: "{#Src}\Muse.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Src}\README.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Src}\muse-pack\*"; DestDir: "{app}\muse-pack"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Muse"; Filename: "{app}\Muse.exe"
Name: "{autodesktop}\Muse"; Filename: "{app}\Muse.exe"; Tasks: desktopicon

[Registry]
; Muse as an application Windows knows by name.
Root: HKA; Subkey: "Software\Classes\Applications\Muse.exe"; ValueType: string; ValueName: "FriendlyAppName"; ValueData: "Muse"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\Applications\Muse.exe\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\Muse.exe"" ""%1"""
Root: HKA; Subkey: "Software\Microsoft\Windows\CurrentVersion\App Paths\Muse.exe"; ValueType: string; ValueName: ""; ValueData: "{app}\Muse.exe"; Flags: uninsdeletekey
; .muse playlists.
Root: HKA; Subkey: "Software\Classes\Muse.Playlist"; ValueType: string; ValueName: ""; ValueData: "{cm:PlaylistType}"; Flags: uninsdeletekey; Tasks: assocmuse
Root: HKA; Subkey: "Software\Classes\Muse.Playlist\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: "{app}\Muse.exe,0"; Tasks: assocmuse
Root: HKA; Subkey: "Software\Classes\Muse.Playlist\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\Muse.exe"" ""%1"""; Tasks: assocmuse
Root: HKA; Subkey: "Software\Classes\.muse"; ValueType: string; ValueName: ""; ValueData: "Muse.Playlist"; Flags: uninsdeletevalue; Tasks: assocmuse
Root: HKA; Subkey: "Software\Classes\.muse\OpenWithProgids"; ValueType: string; ValueName: "Muse.Playlist"; ValueData: ""; Flags: uninsdeletevalue; Tasks: assocmuse
Root: HKA; Subkey: "Software\Classes\Applications\Muse.exe\SupportedTypes"; ValueType: string; ValueName: ".muse"; ValueData: ""; Tasks: assocmuse
; Sound files: only offered in «Open with», the player Windows uses stays.
Root: HKA; Subkey: "Software\Classes\Muse.Audio"; ValueType: string; ValueName: ""; ValueData: "{cm:AudioType}"; Flags: uninsdeletekey; Tasks: assocaudio
Root: HKA; Subkey: "Software\Classes\Muse.Audio\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: "{app}\Muse.exe,0"; Tasks: assocaudio
Root: HKA; Subkey: "Software\Classes\Muse.Audio\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\Muse.exe"" ""%1"""; Tasks: assocaudio
#define Audio(Ext) \
  'Root: HKA; Subkey: "Software\Classes\' + Ext + '\OpenWithProgids"; ValueType: string; ValueName: "Muse.Audio"; ValueData: ""; Flags: uninsdeletevalue; Tasks: assocaudio' + NewLine + \
  'Root: HKA; Subkey: "Software\Classes\Applications\Muse.exe\SupportedTypes"; ValueType: string; ValueName: "' + Ext + '"; ValueData: ""; Tasks: assocaudio' + NewLine
#emit Audio(".mp3")
#emit Audio(".flac")
#emit Audio(".m4a")
#emit Audio(".aac")
#emit Audio(".ogg")
#emit Audio(".opus")
#emit Audio(".wav")

[Run]
Filename: "{app}\Muse.exe"; Description: "{cm:Launch}"; Flags: nowait postinstall skipifsilent

[UninstallRun]
; A Muse still playing would hold its own file.
Filename: "{sys}\taskkill.exe"; Parameters: "/f /t /im Muse.exe"; Flags: runhidden; RunOnceId: "StopMuse"

[UninstallDelete]
Type: dirifempty; Name: "{app}"

[Code]
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  Data: String;
begin
  if CurUninstallStep = usPostUninstall then
  begin
    Data := ExpandConstant('{userappdata}\Muse');
    if DirExists(Data) and not UninstallSilent then
      if MsgBox(CustomMessage('KeepData'), mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
        DelTree(Data, True, True, True);
  end;
end;
