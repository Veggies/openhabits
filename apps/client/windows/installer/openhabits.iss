; The Windows installer, built with Inno Setup (https://jrsoftware.org/isinfo.php)
; by the Desktop workflow after `flutter build windows --release`:
;
;   ISCC /DAppVersion=0.3.0 /DOutputName=OpenHabits-v0.3.0-windows-x64-setup openhabits.iss
;
; It installs just for the person running it, into
; %LOCALAPPDATA%\Programs\OpenHabits, so it doesn't need admin rights.
; Installing a newer version over an older one updates it. Uninstalling
; leaves your data (in %APPDATA%) alone.

#ifndef AppVersion
  #define AppVersion "dev"
#endif
#ifndef OutputName
  #define OutputName "OpenHabits-setup"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif

; Must match Reminders.windowsAppUserModelId and Reminders.windowsToastGuid
; in lib/data/reminders.dart, so Windows links reminders to the Start Menu
; shortcut. test/windows_installer_test.dart checks this.
#define AppUserModelId "OpenHabits.App"
#define ToastGuid "6f2b5e8c-3b1d-4c4e-9a7f-2f1c0e9d8b41"

[Setup]
; Never change AppId: Windows uses it to recognise an update to the same app.
AppId={{5E4D5C54-815E-4B8B-9F3B-FF7E57B278FE}
AppName=OpenHabits
AppVersion={#AppVersion}
AppVerName=OpenHabits {#AppVersion}
AppPublisher=OpenHabits
AppPublisherURL=https://github.com/Veggies/openhabits
AppSupportURL=https://github.com/Veggies/openhabits/issues
AppUpdatesURL=https://github.com/Veggies/openhabits/releases
DefaultDirName={autopf}\OpenHabits
DisableProgramGroupPage=yes
DisableDirPage=auto
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\..\build\installer
OutputBaseFilename={#OutputName}
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\openhabits.exe
UninstallDisplayName=OpenHabits
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
; Closes OpenHabits if it's open, so an update can replace its files. "force"
; because the app doesn't answer Windows' polite request to close; its data
; is in SQLite, which copes with being closed suddenly.
CloseApplications=force
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Put a shortcut on the desktop"; Flags: unchecked

[InstallDelete]
; Clear out the old version's bundled assets, so nothing stale is left behind.
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\OpenHabits"; Filename: "{app}\openhabits.exe"; AppUserModelID: "{#AppUserModelId}"; AppUserModelToastActivatorCLSID: "{#ToastGuid}"
Name: "{autodesktop}\OpenHabits"; Filename: "{app}\openhabits.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\openhabits.exe"; Description: "Open OpenHabits now"; Flags: nowait postinstall skipifsilent
; After an update you started from the app's "Update" button, which runs
; this installer quietly with /RELAUNCH=1 (lib/data/updater.dart).
Filename: "{app}\openhabits.exe"; Flags: nowait; Check: Relaunching

[Code]
// True when the app's updater asked for the new version to open once it's
// installed. A quiet install skips the "Open OpenHabits now" box above.
function Relaunching: Boolean;
begin
  Result := ExpandConstant('{param:relaunch|0}') = '1';
end;

// The uninstaller doesn't close the app the way an update does, so without
// this, uninstalling while it's open leaves its files behind. It closes only
// the copy installed here, matched by its exact path, not one run from the zip.
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  Exe: String;
  ResultCode: Integer;
begin
  if CurUninstallStep = usUninstall then
  begin
    // Doubling apostrophes keeps a path like C:\Users\O'Brien inside the
    // quoted PowerShell string.
    Exe := ExpandConstant('{app}\openhabits.exe');
    StringChangeEx(Exe, '''', '''''', True);
    Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
      '-NoProfile -NonInteractive -Command "$p = Get-Process openhabits -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq ''' + Exe + ''' }; $p | Stop-Process -Force; $p | Wait-Process -Timeout 10 -ErrorAction SilentlyContinue"',
      '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  end;
end;
