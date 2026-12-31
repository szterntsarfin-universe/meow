; Uninstalling takes Meow out of Claude Code's settings first. (Not when a new version replaces this one.)
!macro customUnInstall
  ${ifNot} ${isUpdated}
    ExecWait '"$INSTDIR\Meow.exe" --disconnect'
  ${endIf}
!macroend
