import Darwin

public enum PrivateFiles {
    private static let deniedToOthers: mode_t = 0o077

    public static func becomeTheDefault() { umask(deniedToOthers) }
}
