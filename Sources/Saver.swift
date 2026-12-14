import Foundation
import Photos

struct SharedFile: Identifiable {
    let id = UUID()
    let url: URL
}

/// Copies a file from the PC, then puts videos and pictures in Photos. Anything else opens the share sheet (Save to Files).
final class Saver: NSObject, ObservableObject, URLSessionDownloadDelegate {
    @Published var progress: Double?
    @Published var message: String?
    @Published var share: SharedFile?

    private var task: URLSessionDownloadTask?
    // Answers arrive on the main queue, so the screen can be updated directly.
    private lazy var session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: .main)
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("saved", isDirectory: true)

    private var failed: String { tr("The file could not be saved. Check that your PC is on and try again.", "تعذر حفظ الملف. تأكد من أن حاسوبك يعمل وحاول مرة أخرى.", "Dosya kaydedilemedi. Bilgisayarınızın açık olduğundan emin olup tekrar deneyin.") }

    func save(_ url: URL) {
        guard task == nil else { return }
        progress = 0
        let task = session.downloadTask(with: url)
        self.task = task
        task.resume()
    }

    func cancel() { task?.cancel() }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesExpectedToWrite > 0 { progress = min(1, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let response = downloadTask.response as? HTTPURLResponse, response.statusCode == 200 else { message = failed; return }
        // The temporary file disappears when this function ends, so move it first, under its real name.
        let suggested = (response.suggestedFilename ?? "video.mp4") as NSString
        let file = folder.appendingPathComponent(suggested.lastPathComponent)
        do {
            try? FileManager.default.removeItem(at: folder) // only the latest file is kept
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: location, to: file)
        } catch { message = failed; return }
        deliver(file)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        self.task = nil
        progress = nil
        if let error, (error as NSError).code != NSURLErrorCancelled { message = failed }
    }

    /// A file that is already on the phone.
    func keep(_ file: URL) { deliver(file) }

    private func deliver(_ file: URL) {
        let kind: PHAssetResourceType
        switch file.pathExtension.lowercased() {
        case "mp4", "mov", "m4v": kind = .video
        case "jpg", "jpeg", "png", "gif": kind = .photo
        default: share = SharedFile(url: file); return
        }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async { self.share = SharedFile(url: file) }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                PHAssetCreationRequest.forAsset().addResource(with: kind, fileURL: file, options: nil)
            }, completionHandler: { done, _ in
                DispatchQueue.main.async {
                    if done {
                        self.message = tr("Saved to Photos.", "تم الحفظ في الصور.", "Fotoğraflar'a kaydedildi.")
                    } else {
                        self.share = SharedFile(url: file) // a format Photos does not accept
                    }
                }
            })
        }
    }
}
