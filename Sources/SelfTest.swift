#if targetEnvironment(simulator)
import AVFoundation

/// Only in test builds: `--selftest <link> <link>...` downloads each link the way the app does and writes the results to selftest.txt.
enum SelfTest {
    @MainActor
    static func runIfAsked(_ downloads: Downloads) async {
        let words = ProcessInfo.processInfo.arguments
        guard let start = words.firstIndex(of: "--selftest") else { return }
        let report = downloads.folder.appendingPathComponent("selftest.txt")
        var lines: [String] = []
        func write(_ line: String) { lines.append(line); try? lines.joined(separator: "\n").write(to: report, atomically: true, encoding: .utf8) }

        write("engine " + (await Engine.raw("version", [:])))
        write("youtube script " + (await Engine.raw("check", [:])).prefix(600))
        write("search " + String((await Engine.raw("search", ["text": "me at the zoo"])).prefix(150)))
        for link in words[(start + 1)...] where link.hasPrefix("http") {
            for audio in [false, true] {
                let began = Date()
                let id = downloads.add(url: link, audio: audio, limit: 2160)
                while let item = downloads.items.first(where: { $0.id == id }), item.state == .waiting || item.state == .running {
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    if Date().timeIntervalSince(began) > 150 { downloads.cancel(item) }
                }
                guard let item = downloads.items.first(where: { $0.id == id }) else { continue }
                var facts = "\(audio ? "audio" : "video") \(item.state.rawValue) \(Int(Date().timeIntervalSince(began)))s \(item.file ?? "-") \(item.size ?? 0) bytes"
                if let file = downloads.address(item) {
                    let asset = AVURLAsset(url: file)
                    let length = (try? await asset.load(.duration).seconds) ?? 0
                    let playable = (try? await asset.load(.isPlayable)) ?? false
                    let picture = try? await asset.loadTracks(withMediaType: .video).first?.load(.naturalSize)
                    let sound = (try? await asset.loadTracks(withMediaType: .audio).count) ?? 0
                    facts += " length \(length) playable \(playable) picture \(picture.map { "\($0.width)x\($0.height)" } ?? "none") sound \(sound)"
                }
                write("\(link) \(facts) \(item.problem ?? "")")
            }
        }
        write("FINISHED")
    }
}
#endif
