import Foundation
import HerdrKit

// Local addition (not upstream): the Claude subscription's usage for the Usage card
// (InspectorUsage.swift). The goat-panel mod writes
// `~/Library/Application Support/HerdrM/claude-usage.json` with an atomic rename
// (`GOAT_USAGE_FILE` points a test copy elsewhere); Goat watches the folder, no polling,
// and has nothing to show while there is no file (API-key users, or the mod not installed).

/// Watches the file. One for the app; the inspector's model and the Usage card read it.
@MainActor
final class ClaudeUsageWatcher: ObservableObject {
    static let shared = ClaudeUsageWatcher()

    @Published private(set) var usage: ClaudeUsage?
    private var source: DispatchSourceFileSystemObject?
    private var fixed = false

    static var fileURL: URL {
        if let path = ProcessInfo.processInfo.environment["GOAT_USAGE_FILE"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("HerdrM", isDirectory: true)
            .appendingPathComponent("claude-usage.json")
    }

    /// Starts once. The folder is watched, not the file: an atomic rename replaces the file,
    /// and a watch on the old one would go quiet.
    func start() {
        guard source == nil, !fixed else { return }
        reload()
        let folder = Self.fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let watch = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .rename, .delete], queue: .main
        )
        watch.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.reload() } }
        watch.setCancelHandler { close(descriptor) }
        watch.resume()
        source = watch
    }

    private func reload() {
        let read = (try? Data(contentsOf: Self.fileURL)).flatMap(ClaudeUsage.decode)
        if read != usage { usage = read }
    }

    /// For the offscreen renders: fixed figures, no file.
    func show(_ usage: ClaudeUsage?) {
        fixed = true
        source?.cancel()
        source = nil
        self.usage = usage
    }
}
