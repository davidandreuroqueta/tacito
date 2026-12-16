!macro NSIS_HOOK_POSTUNINSTALL
  ${If} $UpdateMode <> 1
    DeleteRegValue HKCU "Software\Microsoft\Windows\CurrentVersion\Run" "Tacito"
    DeleteRegValue HKCU "Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run" "Tacito"
    DeleteRegKey HKCU "Software\Classes\AppUserModelId\io.github.davidandreuroqueta.Tacito"
  ${EndIf}
!macroend
