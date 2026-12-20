// Summarizes flyingllama87 UE5 Benchmark output.
// Build: swiftc metrics.swift -o metrics
// Usage: metrics BenchmarkResults.txt BenchmarkResultsPerFrame.csv 1280x720
// Line 1: GUI summary (<= 95 chars). Line 2: details. Exit 1 on invalid/unexpected data, 2 on usage.
import Foundation

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data("metrics: \(message)\n".utf8))
    exit(code)
}

func readText(_ path: String) -> String {
    guard let data = FileManager.default.contents(atPath: path) else { fail("cannot read \(path)") }
    let b = [UInt8](data.prefix(3))
    var text: String?
    if b.count >= 2 && b[0] == 0xFF && b[1] == 0xFE {
        text = String(data: data, encoding: .utf16LittleEndian)
    } else if b.count >= 2 && b[0] == 0xFE && b[1] == 0xFF {
        text = String(data: data, encoding: .utf16BigEndian)
    } else {
        text = String(data: data, encoding: .utf8)
    }
    guard var s = text else { fail("\(path) is not valid text") }
    if s.hasPrefix("\u{FEFF}") { s.removeFirst() }
    return s
}

func lines(_ text: String) -> [String] {
    text.replacingOccurrences(of: "\r\n", with: "\n")
        .replacingOccurrences(of: "\r", with: "\n")
        .split(separator: "\n", omittingEmptySubsequences: false)
        .map { $0.trimmingCharacters(in: .whitespaces) }
}

func number(_ s: String) -> Double? {
    guard let v = Double(s), v.isFinite else { return nil }
    return v
}

struct Sample {
    let durations: [Double]
    let fps, low, p99, seconds: Double
    let summary: String

    // Count completed frames per full second. A stall can leave empty bins.
    var timeline: [Int] {
        var bins = Array(repeating: 0, count: Int(seconds.rounded(.down)))
        var elapsed = 0.0
        for duration in durations {
            elapsed += duration
            let index = Int(elapsed)
            if index < bins.count { bins[index] += 1 }
        }
        return bins
    }
}

func compare(_ root: String, _ expected: String) throws {
    let runs = ["d3dmetal", "dxmt"].map { backend in
        let dir = root + "/" + backend
        return measure(dir + "/BenchmarkResults.txt", dir + "/BenchmarkResultsPerFrame.csv", expected)
    }
    guard runs.allSatisfy({ (110...125).contains($0.seconds) }) else { fail("Incomplete UE5 comparison") }
    let names = ["D3DMetal", "Mullion"]
    let colors = ["#52dbc3", "#ffa967"]
    let fast = runs[0].fps >= runs[1].fps ? 0 : 1
    let gain = 100 * (runs[fast].fps / runs[1-fast].fps - 1)
    let caveat = runs[fast].low < runs[1-fast].low ? ", worse lows" : ""
    let verdict = gain < 5 ? "Within 5% on average" : "\(names[fast]) \(Int(gain.rounded()))% faster\(caveat)"
    print("UE5 \(expected)   \(verdict)")
    let traces = runs.map(\.timeline)
    let peak = max(60, traces.flatMap { $0 }.max() ?? 0)
    let span = max(traces[0].count, traces[1].count)
    var svg = """
    <svg xmlns="http://www.w3.org/2000/svg" width="800" height="370" viewBox="0 0 800 370">
    <rect width="800" height="370" rx="16" fill="#101820"/>
    <g font-family="system-ui,sans-serif" fill="#e7eef3" font-size="15">
    <text x="32" y="40" font-size="22">UE5 \(expected) · \(verdict)</text>
    """
    for tick in [0, 30, peak] {
        let y = 305 - 160 * Double(tick) / Double(peak)
        svg += "<text x='27' y='\(y+5)'>\(tick)</text><path d='M61 \(y)H767' stroke='#435462'/>"
    }
    for (i, run) in runs.enumerated() {
        let line = names[i] + fmt("   %.1f fps   1%% low %.1f   p99 %.1f ms", run.fps, run.low, run.p99)
        print(line)
        let points = traces[i].enumerated().map { index, fps in
            fmt("%.1f,%.1f", 61 + 706 * Double(index) / Double(span-1), 305 - 160 * Double(fps) / Double(peak))
        }.joined(separator: " ")
        svg += "<text x='32' y='\(75+i*26)' fill='\(colors[i])'>\(line)</text>"
        svg += "<polyline points='\(points)' fill='none' stroke='\(colors[i])' stroke-width='2.5'/>"
    }
    svg += "<text x='61' y='342'>Frames per second, first \(span) seconds</text><text x='767' y='342' text-anchor='end'>Westwind / DX12</text></g></svg>"
    try svg.write(toFile: root + "/comparison.svg", atomically: true, encoding: .utf8)
}

func fmt(_ f: String, _ v: CVarArg...) -> String { String(format: f, arguments: v) }

func measure(_ summaryPath: String, _ csvPath: String, _ expected: String) -> Sample {
    let resParts = expected.split(separator: "x", omittingEmptySubsequences: false)
    guard resParts.count == 2, resParts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }) else {
        fail("expected resolution must look like 1280x720", code: 2)
    }

    // BenchmarkResults.txt: "<mean fps>\n<GPU> - <RHI> - <WxH>"
    var summary = lines(readText(summaryPath))
    while let last = summary.last, last.isEmpty { summary.removeLast() }
    guard summary.count == 2 else { fail("BenchmarkResults.txt must have 2 lines, found \(summary.count)") }
    guard let reportedMean = number(summary[0]), reportedMean > 0 else { fail("bad reported mean fps '\(summary[0])'") }
    let fields = summary[1].components(separatedBy: " - ")
    guard fields.count >= 3 else { fail("bad settings line '\(summary[1])'") }
    let resolution = fields[fields.count - 1].lowercased()
    let api = fields[fields.count - 2]
    let gpu = fields[0..<(fields.count - 2)].joined(separator: " - ")
    guard api.uppercased() == "D3D12" else { fail("unexpected graphics API '\(api)' (want D3D12)") }
    guard resolution == expected else { fail("unexpected resolution '\(resolution)' (want \(expected))") }

    // BenchmarkResultsPerFrame.csv: "Time,FPS" then "<index>,<fps>" per frame
    var rows = lines(readText(csvPath))
    while let last = rows.last, last.isEmpty { rows.removeLast() }
    guard rows.first == "Time,FPS" else { fail("CSV header must be 'Time,FPS'") }
    rows.removeFirst()
    let minFrames = 10
    guard rows.count >= minFrames else { fail("only \(rows.count) frames (need at least \(minFrames))") }

    var durations: [Double] = []   // seconds
    var fpsSum = 0.0
    durations.reserveCapacity(rows.count)
    for (i, row) in rows.enumerated() {
        let cols = row.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        guard cols.count == 2, let idx = Int(cols[0]), idx == i else { fail("bad CSV row \(i + 2): '\(row)'") }
        guard let fps = number(cols[1]), fps > 0 else { fail("bad fps on CSV row \(i + 2): '\(cols[1])'") }
        durations.append(1.0 / fps)
        fpsSum += fps
    }

    let n = durations.count
    let total = durations.reduce(0, +)
    let effectiveFps = Double(n) / total
    let csvMean = fpsSum / Double(n)
    if abs(csvMean - reportedMean) > max(0.05, 0.01 * csvMean) {
        fail(String(format: "reported mean %.2f fps does not match CSV mean %.2f fps", reportedMean, csvMean))
    }

    let sorted = durations.sorted()
    let k = max(1, Int((Double(n) * 0.01).rounded(.up)))
    let slowMean = sorted.suffix(k).reduce(0, +) / Double(k)
    let onePctLow = 1.0 / slowMean
    let p99Ms = sorted[Int((Double(n) * 0.99).rounded(.up)) - 1] * 1000.0

    var line1 = fmt("D3D12 %@ | %.1f fps | 1%% low %.1f fps | p99 %.1f ms", expected, effectiveFps, onePctLow, p99Ms)
    if line1.count > 95 { line1 = String(line1.prefix(95)) }
    let line2 = fmt("frames=%d time=%.2fs reported_mean=%.2f csv_mean=%.2f min=%.2f max=%.2f slowest1pct_frames=%d gpu=%@",
                    n, total, reportedMean, csvMean, 1.0 / sorted[n - 1], 1.0 / sorted[0], k, gpu)
    return Sample(durations: durations, fps: effectiveFps, low: onePctLow, p99: p99Ms,
                  seconds: total, summary: line1 + "\n" + line2)
}

let args = CommandLine.arguments
if args.count != 4 { fail("usage: metrics SUMMARY CSV WIDTHxHEIGHT or metrics --compare DIRECTORY WIDTHxHEIGHT", code: 2) }
if args[1] == "--compare" {
    do { try compare(args[2], args[3].lowercased()) }
    catch { fail("could not save comparison chart") }
} else {
    print(measure(args[1], args[2], args[3].lowercased()).summary)
}
