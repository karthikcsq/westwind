import Foundation

/// Steam writes the manifest before the first download finishes. Its byte
/// counters can stay unchanged for minutes, so leave live progress to Steam.
enum SteamState: String {
    case missing = "Not installed"
    case queued = "Queued"
    case installing = "Installing"
    case updating = "Updating"
    case paused = "Paused"
    case verifying = "Verifying"
    case attention = "Check Steam"
    case installed = "Installed"

    enum Action: String {
        case install = "Install"
        case downloads = "Downloads"
        case play = "Play"
    }

    var action: Action {
        switch self {
        case .missing: return .install
        case .installed: return .play
        default: return .downloads
        }
    }

    init(manifest: String?) {
        guard let manifest else { self = .missing; return }
        for line in manifest.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: "\"", omittingEmptySubsequences: false)
            guard fields.count == 5, fields[1] == "StateFlags", let flags = UInt32(fields[3]) else { continue }
            self.init(flags: flags)
            return
        }
        // Never launch from an incomplete or unreadable manifest.
        self = .attention
    }

    private init(flags: UInt32) {
        // AppState is a bit mask. FullyInstalled can remain set during updates.
        let installed = flags & 4 != 0
        let running: UInt32 = 256 | 1024  // UpdateRunning or UpdateStarted
        let writing: UInt32 = 0x7c0000    // AddingFiles through Committing
        if flags & 512 != 0 { self = .paused }
        else if flags & 131072 != 0 { self = .verifying }
        else if flags & (running | writing) != 0 { self = installed ? .updating : .installing }
        else if flags & 8 != 0 { self = .queued }
        else if flags & (32 | 128 | 2048) != 0 { self = .attention }
        else if installed { self = flags & 2 == 0 ? .installed : .attention }
        else { self = .missing }
    }
}
