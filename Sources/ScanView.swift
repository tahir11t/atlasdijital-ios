import AVFoundation
import SwiftUI

struct ScanView: View {
    let found: (String) -> Void
    let cancel: () -> Void
    @State private var allowed: Bool?

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.ignoresSafeArea()
            if allowed == true {
                Scanner(found: found).ignoresSafeArea()
                RoundedRectangle(cornerRadius: 20).stroke(Brand.accent, lineWidth: 3).frame(width: 250, height: 250)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if allowed == false {
                VStack(spacing: 16) {
                    Text(tr("Allow the camera for Atlasdijital in Settings to scan the code.", "اسمح لـ Atlasdijital باستخدام الكاميرا من الإعدادات لمسح الرمز.", "Kodu okutmak için Ayarlar'dan Atlasdijital'e kamera izni verin.")).multilineTextAlignment(.center)
                    Button(tr("Open Settings", "فتح الإعدادات", "Ayarları aç")) { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }
                }
                .padding(30)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Button(tr("Cancel", "إلغاء", "İptal"), action: cancel).buttonStyle(.bordered).padding(.bottom, 30)
        }
        .task { allowed = await AVCaptureDevice.requestAccess(for: .video) }
    }
}

private struct Scanner: UIViewControllerRepresentable {
    let found: (String) -> Void
    func makeUIViewController(context: Context) -> ScannerController { ScannerController(found: found) }
    func updateUIViewController(_ controller: ScannerController, context: Context) {}
}

final class ScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    private let found: (String) -> Void
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "atlasdijital.camera")
    private var preview: AVCaptureVideoPreviewLayer?
    private var finished = false

    init(found: @escaping (String) -> Void) { self.found = found; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        guard let camera = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) else { return }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        view.layer.addSublayer(layer)
        preview = layer
        let session = session
        queue.async { session.startRunning() }
    }

    override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); preview?.frame = view.bounds }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        let session = session
        queue.async { session.stopRunning() }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard !finished, let text = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue else { return }
        finished = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        found(text)
    }
}
