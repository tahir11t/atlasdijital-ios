import SwiftUI

@main
struct AtlasdijitalApp: App {
    @StateObject private var connection = Connection()
    @StateObject private var saver = Saver()
    @StateObject private var downloads = Downloads()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(connection)
                .environmentObject(saver)
                .environmentObject(downloads)
#if targetEnvironment(simulator)
                .task { await SelfTest.runIfAsked(downloads) }
#endif
                .preferredColorScheme(.dark)
                .tint(Brand.accent)
        }
    }
}

enum Brand {
    static let navy = Color(red: 7 / 255, green: 20 / 255, blue: 40 / 255)
    static let panel = Color(red: 12 / 255, green: 30 / 255, blue: 58 / 255)
    static let accent = Color(red: 56 / 255, green: 189 / 255, blue: 248 / 255)
    static let onAccent = Color(red: 6 / 255, green: 32 / 255, blue: 51 / 255)
}

/// Text in the phone's language: English, Arabic or Turkish.
func tr(_ en: String, _ ar: String, _ tr: String) -> String {
    let language = Locale.preferredLanguages.first ?? "en"
    if language.hasPrefix("ar") { return ar }
    if language.hasPrefix("tr") { return tr }
    return en
}

struct RootView: View {
    @EnvironmentObject private var connection: Connection
    @EnvironmentObject private var saver: Saver

    var body: some View {
        ZStack {
            Brand.navy.ignoresSafeArea()
            TabView {
                HomeView()
                    .tabItem { Label(tr("This phone", "هذا الهاتف", "Bu telefon"), systemImage: "iphone") }
                Group {
                    if let home = connection.home { ConnectedView(home: home) } else { PairView() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Brand.navy)
                .tabItem { Label(tr("My PC", "حاسوبي", "Bilgisayarım"), systemImage: "desktopcomputer") }
            }
            if let progress = saver.progress {
                SavingView(progress: progress) { saver.cancel() }
            }
        }
        .sheet(item: $saver.share) { item in ShareSheet(url: item.url) }
        .alert(saver.message ?? "", isPresented: Binding(get: { saver.message != nil }, set: { if !$0 { saver.message = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }
}

/// First screen: scan the code shown on the PC.
struct PairView: View {
    @EnvironmentObject private var connection: Connection
    @State private var scanning = false

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image("Logo").resizable().scaledToFit().frame(width: 150)
            Text("Atlasdijital").font(.largeTitle.bold())
            Text(tr("On your PC, open Atlasdijital, click Phone, and scan the code. Both must be on the same Wi-Fi.",
                    "على حاسوبك، افتح Atlasdijital وانقر \"الهاتف\" ثم امسح الرمز. يجب أن يكون الجهازان على شبكة Wi-Fi نفسها.",
                    "Bilgisayarınızda Atlasdijital'i açın, Telefon'a tıklayın ve kodu okutun. İki cihaz aynı Wi-Fi ağında olmalıdır."))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            if let error = connection.error {
                Text(error).multilineTextAlignment(.center).foregroundStyle(.red)
            }
            Spacer()
            Button { connection.error = nil; scanning = true } label: {
                Group {
                    if connection.busy { ProgressView() } else { Text(tr("Scan the code", "مسح الرمز", "Kodu okut")).bold() }
                }
                .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(Brand.onAccent)
            .disabled(connection.busy)
        }
        .padding(24)
        .fullScreenCover(isPresented: $scanning) {
            ScanView { text in
                scanning = false
                Task { await connection.pair(with: text) }
            } cancel: { scanning = false }
        }
    }
}

/// The PC's downloads.
struct ConnectedView: View {
    let home: URL
    @EnvironmentObject private var connection: Connection
    @EnvironmentObject private var saver: Saver
    @State private var problem: PageProblem?
    @State private var reload = 0
    @State private var asking = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                PhonePage(home: home, reload: reload, problem: $problem) { saver.save($0) }
                if let problem { problemView(problem) }
            }
            HStack {
                Button { retry() } label: { Label(tr("Refresh", "تحديث", "Yenile"), systemImage: "arrow.clockwise") }
                Spacer()
                Button { asking = true } label: { Label(tr("Change PC", "تغيير الحاسوب", "Bilgisayar değiştir"), systemImage: "qrcode.viewfinder") }
            }
            .font(.subheadline)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
        }
        .confirmationDialog(tr("Disconnect from this PC?", "قطع الاتصال بهذا الحاسوب؟", "Bu bilgisayarın bağlantısı kesilsin mi?"), isPresented: $asking, titleVisibility: .visible) {
            Button(tr("Disconnect and scan a new code", "قطع الاتصال ومسح رمز جديد", "Bağlantıyı kes ve yeni kod okut"), role: .destructive) { connection.forget() }
            Button(tr("Cancel", "إلغاء", "İptal"), role: .cancel) {}
        }
    }

    private func retry() { problem = nil; reload += 1 }

    @ViewBuilder private func problemView(_ problem: PageProblem) -> some View {
        VStack(spacing: 18) {
            Image(systemName: problem == .offline ? "wifi.exclamationmark" : "qrcode").font(.system(size: 52)).foregroundStyle(Brand.accent)
            switch problem {
            case .offline:
                Text(tr("Your PC is not answering. Check that Atlasdijital is open on it, that both are on the same Wi-Fi, and that Local Network is allowed for this app in Settings. If it still fails, scan a new code.",
                        "حاسوبك لا يستجيب. تأكد من أن Atlasdijital مفتوح عليه، وأن الجهازين على شبكة Wi-Fi نفسها، وأن \"الشبكة المحلية\" مسموحة لهذا التطبيق في الإعدادات. إذا استمرت المشكلة فامسح رمزًا جديدًا.",
                        "Bilgisayarınız yanıt vermiyor. Atlasdijital'in açık olduğundan, iki cihazın aynı Wi-Fi ağında olduğundan ve Ayarlar'da bu uygulama için Yerel Ağ izni verildiğinden emin olun. Sorun sürerse yeni kod okutun."))
                    .multilineTextAlignment(.center)
                Button(tr("Try again", "إعادة المحاولة", "Tekrar dene")) { retry() }.buttonStyle(.bordered)
            case .disconnected:
                Text(tr("This phone was disconnected on the PC.", "تم قطع اتصال هذا الهاتف من الحاسوب.", "Bu telefonun bağlantısı bilgisayardan kesildi.")).multilineTextAlignment(.center)
            }
            Button(tr("Scan a new code", "مسح رمز جديد", "Yeni kod okut")) { connection.forget() }.buttonStyle(.bordered)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Brand.navy)
    }
}

struct SavingView: View {
    let progress: Double
    let cancel: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 14) {
                Text(tr("Saving to your phone", "جارٍ الحفظ على هاتفك", "Telefonunuza kaydediliyor")).bold()
                ProgressView(value: progress)
                Button(tr("Cancel", "إلغاء", "İptal"), action: cancel)
            }
            .padding(22)
            .frame(maxWidth: 300)
            .background(RoundedRectangle(cornerRadius: 16).fill(Brand.navy))
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
