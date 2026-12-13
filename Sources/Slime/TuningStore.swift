import AppKit
import SlimeCore

/// Saved motion numbers. A missing or broken file uses the built-in defaults.
@MainActor
final class TuningStore {
    private let url: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        url = base.appendingPathComponent("Slime", isDirectory: true).appendingPathComponent("tuning.json")
    }

    func load() -> SoftBodyParams {
        guard let data = try? Data(contentsOf: url) else { return SoftBodyParams() }
        return SoftBodyParams.tuning(fromJSON: data)
    }

    func save(_ params: SoftBodyParams) {
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try params.tuningJSON().write(to: url, options: .atomic)
        } catch {
            fputs("Slime could not save settings: \(error)\n", stderr)
        }
    }
}
