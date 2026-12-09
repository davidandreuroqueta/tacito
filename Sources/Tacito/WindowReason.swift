enum WindowReason: String {
    case menu
    case permissions
    case reopen
    case firstLaunch = "first launch"
    case manualLaunch = "manual launch"
    case missingPermissions = "missing permissions"
}
