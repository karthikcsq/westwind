// Compare two complete UE5 metrics.swift reports. Only the first line is machine-readable.
import Foundation

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data("tune: \(message)\n".utf8))
    exit(code)
}

struct Run {
    let resolution, gpu: String
    let seconds: Double
    // metrics.swift reports tenths. Compare integers so exact threshold ties are stable.
    let fps, low: Int

    init(_ path: String, label: String) {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
            fail("Cannot read \(label) metrics.")
        }
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .newlines).components(separatedBy: "\n")
        let summary = #/D3D12 ([1-9][0-9]{0,4}x[1-9][0-9]{0,4}) \| ([0-9]{1,6}\.[0-9]) fps \| 1% low ([0-9]{1,6}\.[0-9]) fps \| p99 ([0-9]+\.[0-9]) ms/#
        let details = #/frames=([0-9]+) time=([0-9]+\.[0-9]{2})s reported_mean=([0-9]+\.[0-9]{2}) csv_mean=([0-9]+\.[0-9]{2}) min=([0-9]+\.[0-9]{2}) max=([0-9]+\.[0-9]{2}) slowest1pct_frames=([0-9]+) gpu=(.+)/#
        guard lines.count == 2, let s = lines[0].wholeMatch(of: summary),
              let d = lines[1].wholeMatch(of: details),
              let frames = Int(d.1), frames >= 10,
              let time = Double(d.2), (115...117).contains(time),
              let fps = Double(s.2), let low = Double(s.3), low > 0, low <= fps,
              let p99 = Double(s.4), p99.isFinite, p99 > 0,
              let reported = Double(d.3), let mean = Double(d.4),
              let minimum = Double(d.5), let maximum = Double(d.6),
              maximum.isFinite, minimum > 0, minimum <= low + 0.055,
              maximum >= mean, mean >= fps - 0.055, reported > 0,
              abs(mean - reported) <= max(0.05, mean * 0.01) + 0.01,
              Int(d.7) == Int(ceil(Double(frames) * 0.01)),
              !d.8.trimmingCharacters(in: .whitespaces).isEmpty,
              // Allow for rounding of both elapsed seconds and effective FPS.
              abs(Double(frames) - time * fps) <= time * 0.05 + fps * 0.005 + 0.001
        else { fail("Invalid or incomplete \(label) UE5 metrics.") }
        self.resolution = String(s.1)
        self.gpu = String(d.8)
        self.seconds = time
        self.fps = Int((fps * 10).rounded())
        self.low = Int((low * 10).rounded())
    }

    func summary(_ name: String) -> String {
        "\(name)  \(fps / 10).\(fps % 10) fps  1% low \(low / 10).\(low % 10)"
    }
}

let args = CommandLine.arguments
guard args.count == 3 else { fail("Usage: tune BASELINE_METRICS CANDIDATE_METRICS", code: 2) }
let standard = Run(args[1], label: "Standard")
let cache = Run(args[2], label: "Cache")
guard standard.resolution == cache.resolution, standard.gpu == cache.gpu,
      abs(standard.seconds - cache.seconds) <= 1 else {
    fail("Resolution, adapter or duration differs between tests.")
}

let fpsWin = cache.fps * 100 >= standard.fps * 105
let lowWin = cache.low * 100 >= standard.low * 110
let decision: (key: String, reason: String)
if fpsWin && cache.low * 100 >= standard.low * 95 {
    decision = ("candidate", "Cache wins on effective FPS.")
} else if lowWin && cache.fps * 100 >= standard.fps * 98 {
    decision = ("candidate", "Cache wins on 1% lows.")
} else if fpsWin {
    decision = ("baseline", "Keep Standard. Cache hurts 1% lows.")
} else if lowWin {
    decision = ("baseline", "Keep Standard. Cache reduces FPS.")
} else {
    decision = ("baseline", "Keep Standard. No clear gain.")
}
print(decision.key)
print("UE5 \(standard.resolution)")
print(standard.summary("Standard"))
print(cache.summary("Cache   "))
print(decision.reason)
