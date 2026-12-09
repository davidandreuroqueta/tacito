import AppKit
import TacitoCore
import TacitoSystem

@MainActor
enum ScreenRegionCapture {
    static let timeout: Double = 600

    static func run(onImage: @escaping @MainActor @Sendable (NSImage) -> Void) {
        let screenshotURL = FileManager.default.temporaryDirectory.appendingPathComponent(
            "tacito-capture-\(UUID().uuidString).png")
        let request = ProcessRequest(
            executable: "/usr/sbin/screencapture", arguments: ["-i", "-x", "-o", screenshotURL.path], timeout: timeout)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = ProcessRunner.run(request)
            DispatchQueue.main.async {
                defer { try? FileManager.default.removeItem(at: screenshotURL) }
                if case .failure(let failure) = result {
                    Log.write("notes: screencapture failed: \(failure.english)")
                    return
                }
                guard let image = NSImage(contentsOf: screenshotURL) else { return }
                onImage(image)
            }
        }
    }
}
