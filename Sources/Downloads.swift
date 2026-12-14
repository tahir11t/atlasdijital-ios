import AVFoundation
import SwiftUI

struct Found: Decodable, Identifiable {
    let url: String
    let title: String
    let by: String
    let seconds: Double?
    let thumbnail: String
    var id: String { url }
}

struct Download: Codable, Identifiable, Equatable {
    enum State: String, Codable { case waiting, running, done, failed, cancelled }
    var id = UUID()
    var url: String
    var title: String
    var audio: Bool
    var limit: Int
    var state = State.waiting
    var thumbnail: String?
    var file: String?
    var size: Int64?
    var problem: String?
    var added = Date()
}

struct DownloadProblem: Error { let message: String }

/// Calls into the Python engine from Swift.
enum Engine {
    private struct Answer<T: Decodable>: Decodable {
        let value: T?
        let error: String?
        let cancelled: Bool?
        enum Keys: String, CodingKey { case error, cancelled }
        init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy: Keys.self)
            error = try box.decodeIfPresent(String.self, forKey: .error)
            cancelled = try box.decodeIfPresent(Bool.self, forKey: .cancelled)
            value = error == nil && cancelled != true ? try T(from: decoder) : nil
        }
    }

    static func raw(_ name: String, _ arguments: [String: Any]) async -> String {
        let json = (try? JSONSerialization.data(withJSONObject: arguments)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return await withCheckedContinuation { done in
            let thread = Thread { done.resume(returning: PythonEngine.call(name, json: json)) }
            thread.stackSize = 64 << 20 // YouTube's player script is deeply nested
            thread.qualityOfService = .userInitiated
            thread.start()
        }
    }

    static func call<T: Decodable>(_ name: String, _ arguments: [String: Any]) async throws -> T {
        let answer = try JSONDecoder().decode(Answer<T>.self, from: Data(await raw(name, arguments).utf8))
        if answer.cancelled == true { throw CancellationError() }
        guard let value = answer.value else { throw DownloadProblem(message: answer.error ?? "?") }
        return value
    }
}

/// The phone's own downloads. They are made on the phone; no PC is needed.
@MainActor
final class Downloads: ObservableObject {
    struct Progress { var part: Double?; var speed: Double? }

    @Published private(set) var items: [Download] = []
    @Published private(set) var progress: [UUID: Progress] = [:]

    /// Visible in the Files app under "On My iPhone > Atlasdijital".
    let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    private let list = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("downloads.json")
    private let stopped = StopList()
    private var working = false

    init() {
        if let data = try? Data(contentsOf: list), let saved = try? JSONDecoder().decode([Download].self, from: data) {
            items = saved.map { item in
                var item = item
                if item.state == .running || item.state == .waiting { item.state = .cancelled } // the app was closed meanwhile
                if let file = item.file, !FileManager.default.fileExists(atPath: folder.appendingPathComponent(file).path) { item.file = nil }
                return item
            }.filter { $0.state != .done || $0.file != nil }
        }
        let stopped = stopped
        PythonEngine.onProgress = { [weak self] job, json in
            guard let id = UUID(uuidString: job), !stopped.contains(id) else { return false }
            struct Step: Decodable { let part: Double?; let speed: Double?; let title: String? }
            if let step = try? JSONDecoder().decode(Step.self, from: Data(json.utf8)) {
                DispatchQueue.main.async { self?.step(id, Progress(part: step.part, speed: step.speed), step.title) }
            }
            return true
        }
    }

    func address(_ item: Download) -> URL? { item.file.map { folder.appendingPathComponent($0) } }

    @discardableResult
    func add(url: String, title: String? = nil, thumbnail: String? = nil, audio: Bool, limit: Int) -> UUID {
        let item = Download(url: url, title: title ?? url, audio: audio, limit: limit, thumbnail: thumbnail)
        items.insert(item, at: 0)
        save()
        next()
        return item.id
    }

    func retry(_ item: Download) {
        stopped.remove(item.id)
        change(item.id) { $0.state = .waiting; $0.problem = nil }
        next()
    }

    func cancel(_ item: Download) {
        stopped.insert(item.id)
        if item.state == .waiting { change(item.id) { $0.state = .cancelled } }
    }

    func remove(_ item: Download) {
        stopped.insert(item.id)
        if let url = address(item) { try? FileManager.default.removeItem(at: url) }
        items.removeAll { $0.id == item.id }
        save()
    }

    private func change(_ id: UUID, _ edit: (inout Download) -> Void) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        edit(&items[i])
        save()
    }

    private func step(_ id: UUID, _ now: Progress, _ title: String?) {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].state == .running else { return }
        progress[id] = now
        if let title, items[i].title != title { items[i].title = title }
    }

    private func save() {
        try? FileManager.default.createDirectory(at: list.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(items).write(to: list, options: .atomic)
    }

    private func next() {
        guard !working, let item = items.last(where: { $0.state == .waiting }) else {
            if !working { UIApplication.shared.isIdleTimerDisabled = false }
            return
        }
        working = true
        UIApplication.shared.isIdleTimerDisabled = true // keep the screen on: iOS pauses apps in the background
        change(item.id) { $0.state = .running }
        Task {
            let extra = UIApplication.shared.beginBackgroundTask(withName: "download")
            await run(item)
            UIApplication.shared.endBackgroundTask(extra)
            progress[item.id] = nil
            working = false
            next()
        }
    }

    private struct Got: Decodable {
        struct File: Decodable { let path: String; let picture: Bool }
        let title: String
        let thumbnail: String?
        let files: [File]
        let solver: String?
    }

    private func run(_ item: Download) async {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent(item.id.uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: work) }
        do {
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            let got: Got = try await Engine.call("download", ["job": item.id.uuidString, "url": item.url, "audio": item.audio, "limit": item.limit, "folder": work.path])
            let files = got.files.map { URL(fileURLWithPath: $0.path) }
            let ready = try await Media.finish(files, audio: item.audio, in: work)
            let target = free(got.title, ready.pathExtension)
            try FileManager.default.moveItem(at: ready, to: target)
            let size = try? target.resourceValues(forKeys: [.fileSizeKey]).fileSize
            if items.contains(where: { $0.id == item.id }) {
                change(item.id) {
                    $0.state = .done
                    $0.title = got.title
                    $0.thumbnail = got.thumbnail ?? $0.thumbnail
                    $0.file = target.lastPathComponent
                    $0.size = size.map(Int64.init)
                }
            } else { try? FileManager.default.removeItem(at: target) } // removed while it was running
        } catch is CancellationError {
            change(item.id) { $0.state = .cancelled }
        } catch {
            change(item.id) { $0.state = .failed; $0.problem = (error as? DownloadProblem)?.message ?? error.localizedDescription }
        }
    }

    /// A file name that is allowed and not used yet.
    private func free(_ title: String, _ ending: String) -> URL {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters).union(.newlines)
        var name = title.components(separatedBy: bad).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        while name.utf8.count > 180 { name.removeLast() }
        if name.isEmpty { name = "Video" }
        var url = folder.appendingPathComponent("\(name).\(ending)")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) { url = folder.appendingPathComponent("\(name) (\(n)).\(ending)"); n += 1 }
        return url
    }
}

/// Cancelled jobs, read from Python's thread.
final class StopList: @unchecked Sendable {
    private let lock = NSLock()
    private var ids = Set<UUID>()
    func contains(_ id: UUID) -> Bool { lock.lock(); defer { lock.unlock() }; return ids.contains(id) }
    func insert(_ id: UUID) { lock.lock(); ids.insert(id); lock.unlock() }
    func remove(_ id: UUID) { lock.lock(); ids.remove(id); lock.unlock() }
}

/// Joins picture and sound without losing quality, or takes the sound out of a video.
enum Media {
    static func finish(_ files: [URL], audio: Bool, in folder: URL) async throws -> URL {
        guard let first = files.first else { throw DownloadProblem(message: "NO_IPHONE_FORMAT") }
        let endings = ["mp4", "m4v", "mov"]
        if files.count == 1, first.pathExtension == "mp3" { return first }

        var video: AVAssetTrack?
        var sound: AVAssetTrack?
        var assets: [AVURLAsset] = [] // tracks stop working when their asset is gone
        for file in files {
            let asset = AVURLAsset(url: file)
            assets.append(asset)
            if video == nil { video = try? await asset.loadTracks(withMediaType: .video).first }
            if sound == nil { sound = try? await asset.loadTracks(withMediaType: .audio).first }
        }
        if audio {
            guard sound != nil else { throw DownloadProblem(message: "NO_SOUND") }
            if files.count == 1, video == nil, first.pathExtension == "m4a" { return first }
            video = nil
        } else {
            guard video != nil else { throw DownloadProblem(message: "NO_IPHONE_FORMAT") }
            if files.count == 1, endings.contains(first.pathExtension) { return first }
        }

        let mix = AVMutableComposition()
        for track in [video, sound].compactMap({ $0 }) {
            let range = try await track.load(.timeRange)
            guard let copy = mix.addMutableTrack(withMediaType: track.mediaType, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            try copy.insertTimeRange(range, of: track, at: .zero)
            if track.mediaType == .video { copy.preferredTransform = try await track.load(.preferredTransform) }
        }
        let output = folder.appendingPathComponent(audio ? "joined.m4a" : "joined.mp4")
        guard let export = AVAssetExportSession(asset: mix, presetName: audio ? AVAssetExportPresetAppleM4A : AVAssetExportPresetPassthrough) else {
            throw DownloadProblem(message: "NO_IPHONE_FORMAT")
        }
        export.outputURL = output
        export.outputFileType = audio ? .m4a : .mp4
        export.shouldOptimizeForNetworkUse = true
        await export.export()
        withExtendedLifetime(assets) {}
        guard export.status == .completed else { throw export.error ?? DownloadProblem(message: "NO_IPHONE_FORMAT") }
        return output
    }
}
