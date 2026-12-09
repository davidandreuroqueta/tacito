enum AppState: Equatable {
    case listening
    case asking(String)
    case recording
    case transcribing(Int)
    case paused(String)
}
