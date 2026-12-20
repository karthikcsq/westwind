// Westwind: native launcher for Windows Steam running under Wine + Metal.
// All real work happens in the bundled `westwind` zsh script (Contents/Resources/westwind).
// This file only presents state and spawns that script with separate arguments.

import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Paths

enum Paths {
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let support = home.appendingPathComponent("Library/Application Support/Westwind", isDirectory: true)
    static let prefix = support.appendingPathComponent("Prefix", isDirectory: true)
    static let driveC = prefix.appendingPathComponent("drive_c", isDirectory: true)
    static let steamDir = driveC.appendingPathComponent("Program Files (x86)/Steam", isDirectory: true)
    static let steamExe = steamDir.appendingPathComponent("steam.exe")
    static let steamApps = steamDir.appendingPathComponent("steamapps", isDirectory: true)
    static let benchmarkExe = support.appendingPathComponent("Benchmarks/UE5Benchmark-Windows/Benchmark.exe")
    static let latestResult = support.appendingPathComponent("Logs/latest.txt")

    static let logs = support.appendingPathComponent("Logs", isDirectory: true)
    static var hasLab: Bool {
        FileManager.default.fileExists(atPath: support.appendingPathComponent("Engines/current/optimized/x86_64-windows/d3d12core.dll").path)
    }
    static let artwork = NSCache<NSString, NSImage>()

    static func hero(_ id: String) -> NSImage? {
        if let cached = artwork.object(forKey: id as NSString) { return cached }
        let url = steamDir.appendingPathComponent("appcache/librarycache/\(id)/library_hero.jpg")
        guard let image = NSImage(contentsOf: url) else { return nil }
        artwork.setObject(image, forKey: id as NSString)
        return image
    }

    static var script: URL? {
        Bundle.main.resourceURL?.appendingPathComponent("westwind")
    }

    static func manifest(for appID: String) -> URL {
        steamApps.appendingPathComponent("appmanifest_\(appID).acf")
    }
}

// MARK: - Library

struct SteamTitle: Identifiable, Hashable {
    let id: String
    let name: String
    let detail: String
    let monogram: String
    let tint: [Color]
}

enum LibraryItem: Hashable, Identifiable {
    case steam(SteamTitle)
    case customID
    case localExe
    case benchmark

    var id: String {
        switch self {
        case .steam(let t): return "steam-\(t.id)"
        case .customID: return "custom"
        case .localExe: return "local"
        case .benchmark: return "benchmark"
        }
    }

    static let featured: [SteamTitle] = [
        SteamTitle(id: "2420110", name: "Horizon Forbidden West", detail: "Complete Edition",
                   monogram: "HF", tint: [Color(red: 0.93, green: 0.48, blue: 0.27), Color(red: 0.55, green: 0.17, blue: 0.29)]),
        SteamTitle(id: "3132990", name: "Black Myth: Wukong", detail: "Benchmark Tool",
                   monogram: "BW", tint: [Color(red: 0.80, green: 0.63, blue: 0.32), Color(red: 0.22, green: 0.18, blue: 0.14)]),
    ]
}

// MARK: - Launcher model

struct StatusLine: Equatable {
    enum Kind { case info, success, error }
    var kind: Kind
    var text: String
}

/// Collects stderr from a child process without letting the pipe fill up.
final class StderrBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    func append(_ chunk: Data) {
        lock.lock(); defer { lock.unlock() }
        data.append(chunk)
        if data.count > 8192 { data = data.suffix(8192) }
    }
    var text: String {
        lock.lock(); defer { lock.unlock() }
        return String(decoding: data, as: UTF8.self)
    }
}

@MainActor
final class Launcher: ObservableObject {
    @Published var renderer: String {
        didSet {
            UserDefaults.standard.set(renderer, forKey: "renderer")
            status = StatusLine(kind: .info, text: "After changing these settings, exit Windows Steam completely, then click Play here.")
        }
    }
    @Published var steamReady = false
    @Published var benchmarkReady = false
    @Published var tunedHeights: Set<Int> = []
    @Published var scriptReady = false
    @Published private var steamStates: [String: SteamState] = [:]

    func steamState(_ id: String) -> SteamState { steamStates[id] ?? .missing }
    @Published var running: [String: String] = [:]      // task key -> label
    @Published var status: StatusLine?
    @Published var gravityResult: String?
    @Published var latestResult: String?
    @Published var latestDate: Date?

    @Published var launchArgs: [String: String] {
        didSet { UserDefaults.standard.set(launchArgs, forKey: "launchArgs") }
    }
    @Published var cachedTitles: Set<String> {
        didSet { UserDefaults.standard.set(Array(cachedTitles), forKey: "cachedTitles") }
    }
    @Published var rendererOverrides: [String: String] {
        didSet { UserDefaults.standard.set(rendererOverrides, forKey: "rendererOverrides") }
    }
    @Published var customID: String {
        didSet { UserDefaults.standard.set(customID, forKey: "customID") }
    }
    @Published var localExe: String {
        didSet { UserDefaults.standard.set(localExe, forKey: "localExe") }
    }
    @Published var benchmarkHeight: Int {
        didSet { UserDefaults.standard.set(benchmarkHeight, forKey: "benchmarkHeight") }
    }

    init() {
        let d = UserDefaults.standard
        let saved = d.string(forKey: "renderer") ?? "d3dmetal"
        renderer = saved == "lab" ? (Paths.hasLab ? "lab" : "dxmt") : (saved == "dxmt" ? "dxmt" : "d3dmetal")
        cachedTitles = Set(d.stringArray(forKey: "cachedTitles") ?? [])
        rendererOverrides = (d.dictionary(forKey: "rendererOverrides") as? [String: String] ?? [:])
            .filter { $0.value == "dxmt" || $0.value == "d3dmetal" || ($0.value == "lab" && Paths.hasLab) }
        launchArgs = d.dictionary(forKey: "launchArgs") as? [String: String] ?? ["steam:3132990": "-dx12 -windowed -ResX=1440 -ResY=900 -nosound -NoVSync"]
        customID = d.string(forKey: "customID") ?? ""
        localExe = d.string(forKey: "localExe") ?? ""
        let h = d.integer(forKey: "benchmarkHeight")
        benchmarkHeight = (h == 720 || h == 1080) ? h : 720
        refresh()
    }

    func refresh() {
        let fm = FileManager.default
        steamReady = fm.fileExists(atPath: Paths.steamExe.path)
        benchmarkReady = fm.fileExists(atPath: Paths.benchmarkExe.path)
        let available = Set([720, 1080].filter { height in
            let url = Paths.logs.appendingPathComponent("tune-\(height).txt")
            guard let report = try? String(contentsOf: url, encoding: .utf8),
                  let profile = report.split(whereSeparator: \.isNewline).first else { return false }
            return profile == "baseline" || profile == "candidate"
        })
        if available != tunedHeights { tunedHeights = available }
        scriptReady = Paths.script.map { fm.isExecutableFile(atPath: $0.path) } ?? false

        var ids = Set(LibraryItem.featured.map(\.id))
        if !customID.isEmpty { ids.insert(customID) }
        let states = Dictionary(uniqueKeysWithValues: ids.map { id in
            let file = Paths.manifest(for: id)
            let text = try? String(contentsOf: file, encoding: .utf8)
            let state: SteamState = text == nil && fm.fileExists(atPath: file.path)
                ? .attention : SteamState(manifest: text)
            return (id, state)
        })
        if states != steamStates { steamStates = states }

        let score = try? String(contentsOf: Paths.logs.appendingPathComponent("gravity.txt"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if score != gravityResult { gravityResult = score }
        let url = Paths.latestResult
        if let attrs = try? fm.attributesOfItem(atPath: url.path),
           let modified = attrs[.modificationDate] as? Date {
            if modified != latestDate {
                latestDate = modified
                let raw = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                latestResult = trimmed.isEmpty ? nil : String(trimmed.prefix(2000))
            }
        } else {
            latestDate = nil
            latestResult = nil
        }
    }

    func args(for key: String) -> String { launchArgs[key] ?? "" }
    func setArgs(_ value: String, for key: String) {
        if value.trimmingCharacters(in: .whitespaces).isEmpty {
            launchArgs.removeValue(forKey: key)
        } else {
            launchArgs[key] = value
        }
    }

    func isRunning(_ key: String) -> Bool { running[key] != nil }

    /// Spawn the bundled script. Returns immediately; the child may live as long as the game.
    func run(key: String, label: String, _ arguments: [String], profile: String? = nil) {
        guard running[key] == nil else { return }
        guard let script = Paths.script, FileManager.default.isExecutableFile(atPath: script.path) else {
            status = StatusLine(kind: .error, text: "Launcher script is missing from the app bundle.")
            return
        }

        let process = Process()
        process.executableURL = script
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        let title = profile ?? key
        let selected = rendererOverrides[title] ?? renderer
        environment["WESTWIND_RENDERER"] = selected
        environment["METALSHARP_PIPELINE_CACHE"] = selected == "d3dmetal" && cachedTitles.contains(title) ? "1" : "0"
        process.environment = environment
        process.currentDirectoryURL = Paths.home
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice

        let pipe = Pipe()
        let buffer = StderrBuffer()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
            } else {
                buffer.append(chunk)
            }
        }
        process.standardError = pipe

        process.terminationHandler = { [weak self] proc in
            let code = proc.terminationStatus
            let reason = proc.terminationReason
            // Give the readability handler a moment to drain the last bytes.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                pipe.fileHandleForReading.readabilityHandler = nil
                let err = buffer.text
                MainActor.assumeIsolated {
                    self?.finish(key: key, label: label, code: code, signaled: reason == .uncaughtSignal, stderr: err)
                }
            }
        }

        do {
            try process.run()
            running[key] = label
            status = StatusLine(kind: .info, text: "\(label)…")
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            status = StatusLine(kind: .error, text: "Could not start launcher: \(error.localizedDescription)")
        }
    }

    private func finish(key: String, label: String, code: Int32, signaled: Bool, stderr: String) {
        running.removeValue(forKey: key)
        if code == 0 && !signaled {
            let message: String
            switch key {
            case "steam-client": message = "Requested the Windows Steam window."
            case "steam-downloads": message = "Check Downloads in Windows Steam."
            case "logs": message = "Opened the log folder."
            case "benchmark": message = "Benchmark complete. Results saved in Logs."
            case "probe": message = "Direct3D 12 pixel check passed."
            case _ where key.hasPrefix("steam:"): message = "Request sent to Windows Steam."
            default: message = "\(label) finished."
            }
            status = StatusLine(kind: .success, text: message)
        } else {
            let lines = stderr
                .split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            let tail = lines.suffix(2).joined(separator: " ")
            let detail = tail.isEmpty ? "exit code \(code)" : String(tail.prefix(240))
            status = StatusLine(kind: .error, text: "\(label) failed: \(detail)")
        }
        refresh()
    }
}

/// Small view-local state holder. Used instead of @State because the
/// Command Line Tools toolchain lacks the SwiftUI macro plugin.
@MainActor
final class Box<Value>: ObservableObject {
    @Published var value: Value
    init(_ value: Value) { self.value = value }
}

// MARK: - Argument parsing

/// Splits a launch-argument string the way a shell would for simple cases:
/// whitespace separates, single and double quotes group, backslash escapes.
func splitArguments(_ input: String) -> [String] {
    var result: [String] = []
    var current = ""
    var inToken = false
    var quote: Character?
    var escaping = false
    for ch in input {
        if escaping {
            current.append(ch); escaping = false; inToken = true; continue
        }
        if ch == "\\" && quote != "'" { escaping = true; inToken = true; continue }
        if let q = quote {
            if ch == q { quote = nil } else { current.append(ch) }
            continue
        }
        if ch == "\"" || ch == "'" { quote = ch; inToken = true; continue }
        if ch.isWhitespace {
            if inToken { result.append(current); current = ""; inToken = false }
            continue
        }
        current.append(ch); inToken = true
    }
    if inToken { result.append(current) }
    return result
}

// MARK: - Theme

enum Theme {
    static let accent = Color(red: 0.42, green: 0.74, blue: 0.92)
    static let canvas = Color(red: 0.075, green: 0.08, blue: 0.09)
    static let sidebar = Color(red: 0.105, green: 0.11, blue: 0.125)
    static let card = Color.white.opacity(0.045)
    static let stroke = Color.white.opacity(0.08)
    static let good = Color(red: 0.39, green: 0.82, blue: 0.55)
    static let warn = Color(red: 0.98, green: 0.72, blue: 0.33)
    static let bad = Color(red: 1.0, green: 0.42, blue: 0.40)
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.stroke))
    }
}

struct Pill: View {
    let text: String
    let color: Color
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(color.opacity(0.12)))
    }
}

struct Monogram: View {
    let text: String
    let colors: [Color]
    var size: CGFloat = 30
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(
                Text(text)
                    .font(.system(size: size * 0.36, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.92))
            )
            .overlay(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).strokeBorder(.white.opacity(0.12)))
            .frame(width: size, height: size)
    }
}

struct SymbolTile: View {
    let symbol: String
    var size: CGFloat = 30
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
            .fill(Color.white.opacity(0.08))
            .overlay(Image(systemName: symbol).font(.system(size: size * 0.42, weight: .medium)).foregroundStyle(.secondary))
            .frame(width: size, height: size)
    }
}

// MARK: - Root view

struct ContentView: View {
    @StateObject private var launcher = Launcher()
    @StateObject private var nav = Box<LibraryItem>(
        FileManager.default.fileExists(atPath: Paths.benchmarkExe.path)
            ? .benchmark : LibraryItem.featured.first.map(LibraryItem.steam) ?? .customID
    )

    private let tick = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(launcher: launcher, selection: $nav.value)
                .frame(width: 263)
                .background(Theme.sidebar)
            Divider().overlay(Color.black.opacity(0.5))
            VStack(spacing: 0) {
                ScrollView {
                    DetailView(launcher: launcher, item: nav.value)
                        .padding(.horizontal, 24)
                        .padding(.top, 30)
                        .padding(.bottom, 20)
                }
                .scrollIndicators(.never)
                StatusBar(launcher: launcher)
            }
            .background(Theme.canvas)
        }
        .frame(minWidth: 720, idealWidth: 760, minHeight: 480, idealHeight: 520)
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
        .onReceive(tick) { _ in launcher.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            launcher.refresh()
        }
    }
}

// MARK: - Sidebar

struct Sidebar: View {
    @ObservedObject var launcher: Launcher
    @Binding var selection: LibraryItem

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    Image(nsImage: NSApplication.shared.applicationIconImage)
                        .resizable().frame(width: 32, height: 32)
                    Text("Westwind").font(.system(size: 19, weight: .semibold))
                }
                HStack(spacing: 6) {
                    Pill(text: launcher.steamReady ? "Steam installed" : "No Steam",
                         color: launcher.steamReady ? Theme.good : Theme.warn)
                    if !launcher.running.isEmpty {
                        Pill(text: "\(launcher.running.count) active", color: Theme.accent)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 44)
            .padding(.bottom, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    SectionLabel("Steam")
                    ForEach(LibraryItem.featured) { title in
                        Row(item: .steam(title), selection: $selection) {
                            Monogram(text: title.monogram, colors: title.tint, size: 26)
                        } label: {
                            Text(title.name)
                        } trailing: {
                            stateDot(state: launcher.steamState(title.id),
                                     running: launcher.isRunning("steam:\(title.id)"))
                        }
                    }
                    Row(item: .customID, selection: $selection) {
                        SymbolTile(symbol: "number", size: 26)
                    } label: {
                        Text(launcher.customID.isEmpty ? "Other App ID" : "App \(launcher.customID)")
                    } trailing: {
                        if !launcher.customID.isEmpty {
                            stateDot(state: launcher.steamState(launcher.customID),
                                     running: launcher.isRunning("steam:\(launcher.customID)"))
                        }
                    }

                    SectionLabel("Local").padding(.top, 10)
                    Row(item: .localExe, selection: $selection) {
                        SymbolTile(symbol: "macwindow", size: 26)
                    } label: {
                        Text(launcher.localExe.isEmpty ? "Windows Program"
                             : URL(fileURLWithPath: launcher.localExe).deletingPathExtension().lastPathComponent)
                    } trailing: {
                        if launcher.isRunning("exe") { ProgressView().controlSize(.mini) }
                    }
                    Row(item: .benchmark, selection: $selection) {
                        SymbolTile(symbol: "gauge.with.dots.needle.67percent", size: 26)
                    } label: {
                        Text("DX12 benchmarks")
                    } trailing: {
                        if launcher.isRunning("benchmark") { ProgressView().controlSize(.mini) }
                    }
                }
                .padding(.horizontal, 8)
            }
            .scrollIndicators(.never)

            Spacer(minLength: 0)

            VStack(spacing: 9) {
                Picker("Renderer", selection: $launcher.renderer) {
                    Text("D3DMetal 4").tag("d3dmetal")
                    Text("Mullion").tag("dxmt")
                    if Paths.hasLab { Text("Mullion Lab").tag("lab") }
                }
                .help("D3DMetal for evaluation or Mullion for open-source Direct3D translation. Exit Steam before switching.")
                .disabled(launcher.isRunning("benchmark") || launcher.isRunning("probe"))
                Button {
                    launcher.run(key: "steam-client", label: "Opening Steam", ["steam"])
                } label: {
                    Label("Show Steam", systemImage: "arrow.up.forward.app")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .help("Show Windows Steam. The client and its web helper can each have a Dock icon.")
                .disabled(!launcher.steamReady || launcher.isRunning("steam-client"))

                Button {
                    launcher.run(key: "logs", label: "Opening logs", ["logs"])
                } label: {
                    Label("Logs", systemImage: "doc.text.magnifyingglass")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.regular)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
            }
            .padding(12)
        }
    }

    @ViewBuilder
    private func stateDot(state: SteamState, running: Bool) -> some View {
        if running {
            ProgressView().controlSize(.mini)
        } else if state.action == .downloads {
            Image(systemName: state == .paused ? "pause.circle" : "arrow.down.circle")
                .foregroundStyle(state == .attention ? Theme.warn : Theme.accent)
                .help(state.rawValue)
        } else {
            Circle()
                .fill(state == .installed ? Theme.good : Color.white.opacity(0.18))
                .frame(width: 6, height: 6)
                .help(state.rawValue)
        }
    }
}

struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 8)
            .padding(.bottom, 4)
    }
}

struct Row<Icon: View, Title: View, Trailing: View>: View {
    let item: LibraryItem
    @Binding var selection: LibraryItem
    @ViewBuilder var icon: Icon
    @ViewBuilder var label: Title
    @ViewBuilder var trailing: Trailing
    @StateObject private var hover = Box(false)

    var body: some View {
        let selected = selection == item
        Button {
            selection = item
        } label: {
            HStack(spacing: 10) {
                icon
                label
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                trailing
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(selected ? Theme.accent.opacity(0.18) : (hover.value ? Color.white.opacity(0.05) : .clear))
            )
        }
        .buttonStyle(.plain)
        .onHover { hover.value = $0 }
    }
}

// MARK: - Detail

struct DetailView: View {
    @ObservedObject var launcher: Launcher
    let item: LibraryItem

    var body: some View {
        switch item {
        case .steam(let title):
            SteamDetail(launcher: launcher, appID: title.id, name: title.name, subtitle: title.detail) {
                Monogram(text: title.monogram, colors: title.tint, size: 52)
            }
            .id(title.id)
        case .customID:
            CustomIDDetail(launcher: launcher)
        case .localExe:
            LocalExeDetail(launcher: launcher)
        case .benchmark:
            BenchmarkDetail(launcher: launcher)
        }
    }
}

struct Header<Icon: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var icon: Icon
    var body: some View {
        HStack(spacing: 14) {
            icon
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 20, weight: .semibold))
                Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}

struct ArgumentsField: View {
    @ObservedObject var launcher: Launcher
    let key: String
    @StateObject private var text = Box("")

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Renderer for this title", selection: Binding(
                get: { launcher.rendererOverrides[key] ?? "" },
                set: { launcher.rendererOverrides[key] = $0.isEmpty ? nil : $0 }
            )) {
                Text("Follow sidebar").tag("")
                Text("Mullion").tag("dxmt")
                if Paths.hasLab { Text("Mullion Lab").tag("lab") }
                Text("D3DMetal 4 (evaluation)").tag("d3dmetal")
            }
            .pickerStyle(.menu)
            if (launcher.rendererOverrides[key] ?? launcher.renderer) == "d3dmetal" {
                Toggle("Save Metal pipelines for later launches", isOn: Binding(
                    get: { launcher.cachedTitles.contains(key) },
                    set: { if $0 { launcher.cachedTitles.insert(key) } else { launcher.cachedTitles.remove(key) } }
                )).font(.callout)
                .help("Experimental. Uses disk space and may slow the first run.")
            }
            if key.hasPrefix("steam:") {
                Text("After changing these settings, exit Windows Steam completely, then click Play here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Launch arguments")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.top, 6)
            TextField("Optional, e.g. -windowed", text: $text.value)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
                .onChange(of: text.value) { _, new in launcher.setArgs(new, for: key) }
            Text("Saved on this Mac. Keep passwords out of launch arguments.")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
        .onAppear { text.value = launcher.args(for: key) }
        .onChange(of: key) { _, k in text.value = launcher.args(for: k) }
    }
}

struct SteamDetail<Icon: View>: View {
    @ObservedObject var launcher: Launcher
    let appID: String
    let name: String
    let subtitle: String
    @ViewBuilder var icon: Icon

    private var key: String { "steam:\(appID)" }
    private var state: SteamState { launcher.steamState(appID) }

    private var stateColor: Color {
        switch state {
        case .installed: return Theme.good
        case .missing: return .secondary
        case .paused, .attention: return Theme.warn
        default: return Theme.accent
        }
    }

    private var instructions: String? {
        switch state {
        case .missing:
            return appID == "2420110"
                ? "Requires a Steam copy and 150 GB of free space. Confirm the install in Windows Steam."
                : "Confirm the download in Windows Steam."
        case .installed: return nil
        case .paused: return "Resume the download in Windows Steam."
        case .attention: return "Check Windows Steam for updates or installation errors."
        default: return "See progress in Steam Downloads. Play appears when the install finishes."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let art = Paths.hero(appID) {
                ZStack(alignment: .bottomLeading) {
                    Color.black
                        .overlay(Image(nsImage: art).resizable().scaledToFill())
                        .clipped()
                    LinearGradient(colors: [.black.opacity(0.85), .black.opacity(0.05)],
                                   startPoint: .leading, endPoint: .trailing)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(name).font(.system(size: 23, weight: .bold))
                        Text(subtitle).font(.headline).foregroundStyle(.white.opacity(0.8))
                    }.padding(20)
                }
                .frame(height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            } else {
                Header(title: name, subtitle: subtitle) { icon }
            }

            Card {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Pill(text: state.rawValue, color: stateColor)
                        Text("ID \(appID)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.tertiary)
                        Spacer()
                        PrimaryAction(launcher: launcher, appID: appID, name: name)
                    }
                    if let instructions {
                        Text(instructions)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !launcher.steamReady {
                        Label("Run setup.sh to install Windows Steam.", systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.warn)
                    }
                }
            }

            if appID == "3132990", state == .installed {
                HStack {
                    Label("Choose Benchmark on the title screen.", systemImage: "info.circle")
                    Spacer()
                    let result = Paths.logs.appendingPathComponent("saved/3132990.png")
                    if FileManager.default.fileExists(atPath: result.path) {
                        Button("View saved run") { NSWorkspace.shared.open(result) }
                    }
                }.font(.callout).foregroundStyle(.secondary)
            }
            Card { ArgumentsField(launcher: launcher, key: key) }
        }
    }
}

struct PrimaryAction: View {
    @ObservedObject var launcher: Launcher
    let appID: String
    let name: String

    var body: some View {
        let key = "steam:\(appID)"
        let action = launcher.steamState(appID).action
        let busy = launcher.isRunning(key) || (action == .downloads && launcher.isRunning("steam-downloads"))
        Button {
            switch action {
            case .play:
                let extra = splitArguments(launcher.args(for: key))
                launcher.run(key: key, label: "Launching \(name)", ["play", appID] + extra)
            case .install:
                launcher.run(key: key, label: "Requesting install of \(name)", ["install", appID])
            case .downloads:
                launcher.run(key: "steam-downloads", label: "Opening Steam Downloads", ["downloads"], profile: key)
            }
        } label: {
            HStack(spacing: 6) {
                if busy {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: action == .play ? "play.fill" : "arrow.down.circle")
                }
                Text(busy ? "Opening…" : action.rawValue)
            }
            .frame(minWidth: 84)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .keyboardShortcut(.defaultAction)
        .disabled(busy || appID.isEmpty || !launcher.steamReady)
    }
}

struct CustomIDDetail: View {
    @ObservedObject var launcher: Launcher
    @StateObject private var draft = Box("")

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Header(title: "Other Steam App", subtitle: "Any title in your Steam library, by numeric App ID.") {
                SymbolTile(symbol: "number", size: 52)
            }
            Card {
                VStack(alignment: .leading, spacing: 6) {
                    Text("App ID")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField("e.g. 2420110", text: $draft.value)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 13, design: .monospaced))
                        .frame(maxWidth: 220)
                        .onChange(of: draft.value) { _, new in
                            let digits = String(new.filter(\.isASCII).filter(\.isNumber).prefix(10))
                            if digits != new { draft.value = digits }
                            launcher.customID = digits
                            launcher.refresh()
                        }
                }
            }
            .onAppear { draft.value = launcher.customID }

            if !launcher.customID.isEmpty {
                SteamDetail(launcher: launcher, appID: launcher.customID,
                            name: "App \(launcher.customID)", subtitle: "Steam") { EmptyView() }
                    .id(launcher.customID)
            }
        }
    }
}

struct LocalExeDetail: View {
    @ObservedObject var launcher: Launcher

    private var hasExe: Bool {
        !launcher.localExe.isEmpty && FileManager.default.fileExists(atPath: launcher.localExe)
    }
    private var key: String { "exe:\(launcher.localExe)" }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Header(title: "Windows Program", subtitle: "Choose a trusted .exe to run in Westwind.") {
                SymbolTile(symbol: "macwindow", size: 52)
            }
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: hasExe ? "doc.fill" : "doc")
                            .foregroundStyle(hasExe ? Theme.accent : .secondary)
                        Text(launcher.localExe.isEmpty ? "No program selected" : displayPath(launcher.localExe))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(launcher.localExe.isEmpty ? .secondary : .primary)
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                        Spacer()
                        Button("Choose…", action: choose)
                    }
                    if !launcher.localExe.isEmpty && !hasExe {
                        Label("File no longer exists.", systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 12)).foregroundStyle(Theme.warn)
                    }
                    HStack {
                        Spacer()
                        let busy = launcher.isRunning("exe")
                        Button {
                            let extra = splitArguments(launcher.args(for: key))
                            let name = URL(fileURLWithPath: launcher.localExe).lastPathComponent
                            launcher.run(key: "exe", label: "Running \(name)", ["run", launcher.localExe] + extra, profile: key)
                        } label: {
                            HStack(spacing: 6) {
                                if busy { ProgressView().controlSize(.small) } else { Image(systemName: "play.fill") }
                                Text(busy ? "Running" : "Run")
                            }
                            .frame(minWidth: 84)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .keyboardShortcut(.defaultAction)
                        .disabled(!hasExe || busy)
                    }
                }
            }
            if !launcher.localExe.isEmpty {
                Card { ArgumentsField(launcher: launcher, key: key) }
                    .id(key)
            }
        }
    }

    private func displayPath(_ path: String) -> String {
        let home = Paths.home.path
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.message = "Choose a Windows program to run with Wine."
        if let exe = UTType(filenameExtension: "exe") { panel.allowedContentTypes = [exe] }
        if !launcher.localExe.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: launcher.localExe).deletingLastPathComponent()
        } else if FileManager.default.fileExists(atPath: Paths.driveC.path) {
            panel.directoryURL = Paths.driveC
        }
        if panel.runModal() == .OK, let url = panel.url {
            launcher.localExe = url.standardizedFileURL.path
        }
    }
}

struct BenchmarkDetail: View {
    @ObservedObject var launcher: Launcher

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Header(title: "DX12 benchmarks", subtitle: "Compare renderers or test pipeline caching on D3DMetal.") {
                SymbolTile(symbol: "gauge.with.dots.needle.67percent", size: 52)
            }

            Card {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        Picker("Resolution", selection: Binding(
                            get: { launcher.benchmarkHeight },
                            set: { launcher.benchmarkHeight = $0 })
                        ) {
                            Text("720p").tag(720)
                            Text("1080p").tag(1080)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 150)
                        .disabled(launcher.isRunning("benchmark"))
                        Spacer()

                        let busy = launcher.isRunning("benchmark")
                        let single = launcher.running["benchmark"]?.hasPrefix("Benchmark at") == true
                        Button {
                            launcher.run(key: "benchmark", label: "Benchmark at \(launcher.benchmarkHeight)p",
                                         ["benchmark", String(launcher.benchmarkHeight)])
                        } label: {
                            HStack(spacing: 6) {
                                if single { ProgressView().controlSize(.small) } else { Image(systemName: "play.fill") }
                                Text(single ? "Running" : "Run UE5")
                            }
                            .frame(minWidth: 84)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .keyboardShortcut(.defaultAction)
                        .disabled(!launcher.benchmarkReady || busy || launcher.isRunning("probe"))
                    }
                    HStack {
                        Text("D3DMetal vs stock Mullion, ~5 min").font(.callout)
                        Spacer()
                        Button(launcher.running["benchmark"]?.hasPrefix("Comparing") == true ? "Comparing…" : "Compare") {
                            launcher.run(key: "benchmark", label: "Comparing renderers",
                                         ["compare", String(launcher.benchmarkHeight)])
                        }.disabled(!launcher.benchmarkReady || launcher.isRunning("benchmark") || launcher.isRunning("probe"))
                    }
                    HStack {
                        Text("D3DMetal cache off and on, ~5 min")
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button(launcher.running["benchmark"]?.hasPrefix("Tuning") == true ? "Tuning…" : "Tune UE5") {
                            launcher.run(key: "benchmark", label: "Tuning UE5 at \(launcher.benchmarkHeight)p",
                                         ["tune", String(launcher.benchmarkHeight)])
                        }
                        Button(launcher.running["benchmark"]?.hasPrefix("Tuned") == true ? "Running…" : "Run tuned") {
                            launcher.run(key: "benchmark", label: "Tuned UE5 at \(launcher.benchmarkHeight)p",
                                         ["tuned", String(launcher.benchmarkHeight)])
                        }
                        .disabled(!launcher.tunedHeights.contains(launcher.benchmarkHeight))
                        .help("Run Tune UE5 first to save a profile at \(launcher.benchmarkHeight)p.")
                    }
                    .disabled(!launcher.benchmarkReady || launcher.isRunning("benchmark") || launcher.isRunning("probe"))
                    HStack {
                        Text("200,000 asteroids").font(.callout)
                        Spacer()
                        Button(launcher.running["benchmark"]?.hasPrefix("GravityMark") == true ? "Running…" : "Run GravityMark") {
                            launcher.run(key: "benchmark", label: "GravityMark at \(launcher.benchmarkHeight)p",
                                         ["gravity", String(launcher.benchmarkHeight)])
                        }.disabled(launcher.isRunning("benchmark") || launcher.isRunning("probe"))
                    }
                    if let result = launcher.gravityResult {
                        Text("Latest GravityMark result").font(.caption).foregroundStyle(.secondary)
                        Text(result).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                    } else {
                        Text("GravityMark saves its score image and frame times in Logs.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if !launcher.benchmarkReady {
                        Label("Benchmark.exe not found in Application Support/Westwind/Benchmarks.",
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.warn)
                    }
                }
            }

            Card {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        if launcher.latestResult?.hasPrefix("UE5 ") == true {
                            Button("Show chart in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([Paths.logs.appendingPathComponent("comparison.svg")])
                            }
                        } else {
                            Text("Latest UE5 result")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        if let date = launcher.latestDate {
                            Text(date, format: .relative(presentation: .named))
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                        Button {
                            launcher.refresh()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.borderless)
                        .help("Refresh")
                    }
                    if let result = launcher.latestResult {
                        Text(result)
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("No result yet.")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            HStack {
                Button("Check DX12 rendering") {
                    launcher.run(key: "probe", label: "Checking pixels", ["probe"])
                }.disabled(launcher.isRunning("probe") || launcher.isRunning("benchmark"))
                Spacer()
            }
        }
    }
}

// MARK: - Status bar

struct StatusBar: View {
    @ObservedObject var launcher: Launcher

    var body: some View {
        HStack(spacing: 8) {
            if let status = launcher.status {
                Image(systemName: icon(status.kind))
                    .foregroundStyle(color(status.kind))
                Text(status.text)
                    .foregroundStyle(status.kind == .error ? Theme.bad : .secondary)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .textSelection(.enabled)
            } else {
                Text(launcher.scriptReady ? (launcher.renderer == "lab" ? "Mullion Lab    /    Experimental DX12" : launcher.renderer == "dxmt" ? "Wine 12 RC1    /    Mullion" : "Wine 12 RC1    /    D3DMetal 4 beta 4 for evaluation") : "Launcher script missing from app bundle")
                    .foregroundStyle(launcher.scriptReady ? Color.secondary : Theme.bad)
            }
            Spacer()
            if launcher.running.count > 1 {
                Text(launcher.running.values.sorted().joined(separator: ", "))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 260, alignment: .trailing)
            }
        }
        .font(.system(size: 11))
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity)
        .background(Color.black.opacity(0.25))
        .overlay(alignment: .top) { Rectangle().fill(Theme.stroke).frame(height: 1) }
    }

    private func icon(_ kind: StatusLine.Kind) -> String {
        switch kind {
        case .info: return "arrow.triangle.2.circlepath"
        case .success: return "checkmark.circle.fill"
        case .error: return "exclamationmark.octagon.fill"
        }
    }

    private func color(_ kind: StatusLine.Kind) -> Color {
        switch kind {
        case .info: return Theme.accent
        case .success: return Theme.good
        case .error: return Theme.bad
        }
    }
}

// MARK: - App

@main
struct WestwindApp: App {
    var body: some Scene {
        Window("Westwind", id: "main") {
            ContentView()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 824, height: 540)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}
