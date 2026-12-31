; Installs DocShot for the current user, with no administrator prompt. Built by build.ps1.
Unicode true
ManifestDPIAware true
!include MUI2.nsh
!include LogicLib.nsh

!define ID "DocShotCs"
!define EXE "DocShotCs.exe"
!define NAME "DocShot (C#)"
!define UNINSTALL "Software\Microsoft\Windows\CurrentVersion\Uninstall\${ID}"

Name "${NAME}"
OutFile "${OUTFILE}"
RequestExecutionLevel user
InstallDir "$LOCALAPPDATA\Programs\${ID}"
InstallDirRegKey HKCU "${UNINSTALL}" "InstallLocation"
SetCompressor /SOLID lzma
VIProductVersion "${VERSION}.0"
VIAddVersionKey "ProductName" "DocShot"
VIAddVersionKey "FileDescription" "DocShot Setup"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "LegalCopyright" ""

!define MUI_ICON "..\DocShot\icon.ico"
!define MUI_UNICON "..\DocShot\icon.ico"
!define MUI_COMPONENTSPAGE_SMALLDESC
!define MUI_FINISHPAGE_RUN "$INSTDIR\${EXE}"
!define MUI_FINISHPAGE_TEXT "DocShot lives by the clock. Press PrtScn, or Ctrl+Shift+Alt+S if another app has that key."
!define MUI_UNCONFIRMPAGE_TEXT_TOP "DocShot will be removed from this PC. Your settings are kept, and so are your screenshots."
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_COMPONENTS
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

; Files in use can't be replaced. Only a copy running from this folder is closed. Setup is a 32-bit program, and the 32-bit
; PowerShell it would get by default can't see where a 64-bit app runs from, so this asks for the 64-bit one.
!macro CloseApp
  System::Call 'kernel32::SetEnvironmentVariable(t "DOCSHOT_EXE", t "$INSTDIR\${EXE}")'
  ${Do}
    nsExec::Exec `"$WINDIR\Sysnative\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -Command "$$mine = { Get-Process ${ID} -ErrorAction SilentlyContinue | Where-Object { $$_.Path -eq $$env:DOCSHOT_EXE } }; & $$mine | ForEach-Object { $$_.Kill(); [void]$$_.WaitForExit(5000) }; exit @(& $$mine).Count"`
    Pop $0
    ${If} $0 == 0
      ${ExitDo}
    ${EndIf}
    MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "DocShot is still running. Quit it from its icon by the clock, then try again." /SD IDCANCEL IDRETRY +2
    Abort
  ${Loop}
!macroend

Section "DocShot" APP
  SectionIn RO
  !insertmacro CloseApp
  SetOutPath "$INSTDIR"
  !include "${FILES}\install.nsh"
  WriteUninstaller "$INSTDIR\uninstall.exe"
  WriteRegStr HKCU "${UNINSTALL}" "DisplayName" "${NAME}"
  WriteRegStr HKCU "${UNINSTALL}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "${UNINSTALL}" "Publisher" "DocShot"
  WriteRegStr HKCU "${UNINSTALL}" "DisplayIcon" "$INSTDIR\${EXE}"
  WriteRegStr HKCU "${UNINSTALL}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNINSTALL}" "UninstallString" '"$INSTDIR\uninstall.exe"'
  WriteRegStr HKCU "${UNINSTALL}" "QuietUninstallString" '"$INSTDIR\uninstall.exe" /S'
  WriteRegDWORD HKCU "${UNINSTALL}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINSTALL}" "NoRepair" 1
  SectionGetSize ${APP} $0
  WriteRegDWORD HKCU "${UNINSTALL}" "EstimatedSize" $0
SectionEnd

Section "Start menu shortcut" START
  CreateShortcut "$SMPROGRAMS\${NAME}.lnk" "$INSTDIR\${EXE}"
SectionEnd

Section "Desktop shortcut" DESK
  CreateShortcut "$DESKTOP\${NAME}.lnk" "$INSTDIR\${EXE}"
SectionEnd

!insertmacro MUI_FUNCTION_DESCRIPTION_BEGIN
  !insertmacro MUI_DESCRIPTION_TEXT ${APP} "The app, with everything it needs to run."
  !insertmacro MUI_DESCRIPTION_TEXT ${START} "Opens DocShot from the Start menu."
  !insertmacro MUI_DESCRIPTION_TEXT ${DESK} "Opens DocShot from the desktop."
!insertmacro MUI_FUNCTION_DESCRIPTION_END

Section "Uninstall"
  !insertmacro CloseApp
  ; File by file, as this could be a folder with someone's own files in it.
  !include "${FILES}\uninstall.nsh"
  Delete "$INSTDIR\uninstall.exe"
  RMDir "$INSTDIR"
  Delete "$SMPROGRAMS\${NAME}.lnk"
  Delete "$DESKTOP\${NAME}.lnk"
  DeleteRegKey HKCU "${UNINSTALL}"
  ; Only DocShot's own line in the list of what starts with Windows.
  DeleteRegValue HKCU "Software\Microsoft\Windows\CurrentVersion\Run" "${ID}"
  DeleteRegValue HKCU "Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run" "${ID}"
SectionEnd
