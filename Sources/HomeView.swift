import AVKit
import SwiftUI

/// Paste a link or search, choose a quality, and see everything downloaded on this phone.
struct HomeView: View {
    enum Quality: String, CaseIterable, Identifiable {
        case best, hd, small, sound
        var id: String { rawValue }
        var limit: Int { self == .hd ? 720 : self == .small ? 480 : 2160 }
        var name: String {
            switch self {
            case .best: return tr("Best", "أفضل جودة", "En iyi")
            case .hd: return "720p"
            case .small: return "480p"
            case .sound: return tr("Audio", "صوت", "Ses")
            }
        }
    }

    @EnvironmentObject private var downloads: Downloads
    @EnvironmentObject private var saver: Saver
    @AppStorage("quality") private var quality = Quality.best
    @State private var text = ""
    @State private var results: [Found] = []
    @State private var searching = false
    @State private var searchProblem: String?
    @State private var playing: SharedFile?
    @FocusState private var typing: Bool

    private var link: String? {
        let words = text.components(separatedBy: .whitespacesAndNewlines)
        return words.first { $0.lowercased().hasPrefix("http://") || $0.lowercased().hasPrefix("https://") }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField(tr("Paste a link or search YouTube", "الصق رابطًا أو ابحث في يوتيوب", "Bağlantı yapıştırın veya YouTube'da arayın"), text: $text)
                            .keyboardType(.webSearch).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .focused($typing).submitLabel(.go).onSubmit(go)
                        if !text.isEmpty {
                            Button { text = ""; results = []; searchProblem = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                                .buttonStyle(.plain).accessibilityLabel(tr("Clear", "مسح", "Temizle"))
                        } else {
                            PasteButton(payloadType: String.self) { strings in DispatchQueue.main.async { text = strings.first ?? "" } }
                                .labelStyle(.iconOnly).buttonBorderShape(.capsule)
                        }
                    }
                    Picker(tr("Quality", "الجودة", "Kalite"), selection: $quality) {
                        ForEach(Quality.allCases) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Button(action: go) {
                        Group {
                            if searching { ProgressView() } else {
                                Text(link != nil || text.isEmpty ? tr("Download", "تنزيل", "İndir") : tr("Search", "بحث", "Ara")).bold()
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(.borderedProminent).foregroundStyle(Brand.onAccent)
                    .disabled(searching || text.trimmingCharacters(in: .whitespaces).isEmpty)
                    if let searchProblem { Text(searchProblem).font(.footnote).foregroundStyle(.red) }
                }
                .listRowSeparator(.hidden)
                .listRowBackground(Brand.panel)

                if !results.isEmpty {
                    Section(tr("Results", "النتائج", "Sonuçlar")) { ForEach(results) { resultRow($0) } }.listRowBackground(Brand.panel)
                }

                Section(tr("On this phone", "على هذا الهاتف", "Bu telefonda")) {
                    if downloads.items.isEmpty {
                        Text(tr("Your downloads will appear here. They are also in the Files app, under Atlasdijital.",
                                "ستظهر تنزيلاتك هنا، وتجدها أيضًا في تطبيق الملفات داخل Atlasdijital.",
                                "İndirdikleriniz burada görünür. Dosyalar uygulamasında Atlasdijital altında da bulunurlar."))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(downloads.items) { DownloadRow(item: $0) { playing = SharedFile(url: $0) } }
                }
                .listRowBackground(Brand.panel)
            }
            .scrollContentBackground(.hidden)
            .background(Brand.navy)
            .navigationTitle("Atlasdijital")
        }
        .fullScreenCover(item: $playing) { PlayerView(url: $0.url) }
    }

    private func resultRow(_ found: Found) -> some View {
        HStack(spacing: 12) {
            Thumb(address: found.thumbnail, icon: "play.fill")
            VStack(alignment: .leading, spacing: 3) {
                Text(found.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                Text(found.by).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { start(found.url, found.title, found.thumbnail) } label: { Image(systemName: "arrow.down.circle.fill").font(.title2) }
                .buttonStyle(.borderless).accessibilityLabel(tr("Download", "تنزيل", "İndir"))
        }
    }

    private func start(_ url: String, _ title: String?, _ thumbnail: String?) {
        downloads.add(url: url, title: title, thumbnail: thumbnail, audio: quality == .sound, limit: quality.limit)
        results = []
        text = ""
    }

    private func go() {
        typing = false
        searchProblem = nil
        if let link { start(link, nil, nil); return }
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, !searching else { return }
        searching = true
        Task {
            defer { searching = false }
            struct Results: Decodable { let results: [Found] }
            do {
                let found: Results = try await Engine.call("search", ["text": words])
                results = found.results
                if results.isEmpty { searchProblem = tr("Nothing was found.", "لم يتم العثور على شيء.", "Hiçbir şey bulunamadı.") }
            } catch { searchProblem = Problem.words((error as? DownloadProblem)?.message ?? "") }
        }
    }
}

/// Turns the engine's messages into plain words.
enum Problem {
    static func words(_ message: String) -> String {
        let m = message.lowercased()
        if m.contains("no_iphone_format") || m.contains("requested format is not available") {
            return tr("This video has no format that an iPhone can play.", "لا توجد لهذا الفيديو صيغة يستطيع الآيفون تشغيلها.", "Bu videonun iPhone'da oynatılabilen bir biçimi yok.")
        }
        if m.contains("no_sound") { return tr("This video has no sound.", "هذا الفيديو بلا صوت.", "Bu videoda ses yok.") }
        if m.contains("not a bot") || m.contains("sign in") || m.contains("log in") || m.contains("login") || m.contains("cookies") {
            return tr("The website asks for a sign-in for this video. Try again later, or try another video.", "يطلب الموقع تسجيل الدخول لهذا الفيديو. حاول لاحقًا أو جرّب فيديو آخر.", "Site bu video için giriş istiyor. Daha sonra veya başka bir videoyla deneyin.")
        }
        if m.contains("private") || m.contains("unavailable") || m.contains("removed") {
            return tr("This video is private or no longer available.", "هذا الفيديو خاص أو لم يعد متاحًا.", "Bu video gizli veya artık mevcut değil.")
        }
        if m.contains("unsupported url") || m.contains("not a valid url") {
            return tr("No video was found at this link.", "لم يتم العثور على فيديو في هذا الرابط.", "Bu bağlantıda video bulunamadı.")
        }
        if m.contains("timed out") || m.contains("resolve") || m.contains("network") || m.contains("connection") || m.contains("nodename") {
            return tr("Check your internet connection and try again.", "تحقق من اتصالك بالإنترنت وحاول مرة أخرى.", "İnternet bağlantınızı kontrol edip tekrar deneyin.")
        }
        return tr("The download failed.", "فشل التنزيل.", "İndirme başarısız oldu.") + (message.isEmpty ? "" : "\n" + String(message.prefix(160)))
    }
}

struct Thumb: View {
    let address: String?
    let icon: String
    var body: some View {
        AsyncImage(url: address.flatMap { URL(string: $0.replacingOccurrences(of: "http://", with: "https://")) }) { $0.resizable().scaledToFill() } placeholder: {
            Image(systemName: icon).foregroundStyle(.secondary)
        }
        .frame(width: 84, height: 54)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityHidden(true)
    }
}

struct DownloadRow: View {
    let item: Download
    let play: (URL) -> Void
    @EnvironmentObject private var downloads: Downloads
    @EnvironmentObject private var saver: Saver
    @State private var deleting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Thumb(address: item.thumbnail, icon: item.audio ? "music.note" : "play.fill")
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                    Text(status).font(.caption).foregroundStyle(item.state == .done ? .green : item.state == .failed ? .red : .secondary)
                }
            }
            if item.state == .running {
                if let part = downloads.progress[item.id]?.part { ProgressView(value: part) } else { ProgressView().frame(maxWidth: .infinity) }
            }
            HStack {
                switch item.state {
                case .waiting, .running:
                    button(tr("Cancel", "إلغاء", "İptal"), "xmark") { downloads.cancel(item) }
                case .failed, .cancelled:
                    button(tr("Try again", "إعادة المحاولة", "Tekrar dene"), "arrow.clockwise") { downloads.retry(item) }
                case .done:
                    if let url = downloads.address(item) {
                        button(tr("Play", "تشغيل", "Oynat"), "play.fill") { play(url) }
                        if !item.audio { button(tr("To Photos", "إلى الصور", "Fotoğraflara"), "photo") { saver.keep(url) } }
                        button(tr("Share", "مشاركة", "Paylaş"), "square.and.arrow.up") { saver.share = SharedFile(url: url) }
                    }
                }
                Spacer(minLength: 0)
                if item.state != .running {
                    Button(role: .destructive) { if item.state == .done { deleting = true } else { downloads.remove(item) } } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless).accessibilityLabel(tr("Delete", "حذف", "Sil"))
                }
            }
        }
        .padding(.vertical, 4)
        .confirmationDialog(tr("Delete this file from the phone?", "حذف هذا الملف من الهاتف؟", "Bu dosya telefondan silinsin mi?"), isPresented: $deleting, titleVisibility: .visible) {
            Button(tr("Delete", "حذف", "Sil"), role: .destructive) { downloads.remove(item) }
            Button(tr("Cancel", "إلغاء", "İptal"), role: .cancel) {}
        }
    }

    private func button(_ name: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(name, systemImage: icon).labelStyle(.titleOnly).font(.footnote.weight(.semibold)).lineLimit(1) }
            .buttonStyle(.bordered)
    }

    private var status: String {
        switch item.state {
        case .waiting: return tr("Waiting", "في الانتظار", "Bekliyor")
        case .running:
            let now = downloads.progress[item.id]
            let percent = now?.part.map { " \(Int($0 * 100))%" } ?? ""
            let speed = now?.speed.map { " - " + ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) + "/s" } ?? ""
            return tr("Downloading", "جارٍ التنزيل", "İndiriliyor") + percent + speed
        case .done: return tr("Done", "تم", "Bitti") + (item.size.map { " - " + ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "")
        case .failed: return Problem.words(item.problem ?? "")
        case .cancelled: return tr("Stopped", "متوقف", "Durduruldu")
        }
    }
}

struct PlayerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer
    init(url: URL) { _player = State(initialValue: AVPlayer(url: url)) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button(tr("Close", "إغلاق", "Kapat")) { dismiss() }.buttonStyle(.bordered).padding(10)
            }
            VideoPlayer(player: player)
        }
        .background(Color.black.ignoresSafeArea())
        .onAppear {
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            player.play()
        }
        .onDisappear { player.pause() }
    }
}
