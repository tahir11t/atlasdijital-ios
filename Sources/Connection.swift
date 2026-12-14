import Foundation
import Security

/// Remembers which PC this phone is connected to. The address holds a secret, so it is kept in the Keychain.
@MainActor
final class Connection: ObservableObject {
    @Published private(set) var home: URL?
    @Published private(set) var busy = false
    @Published var error: String?

    init() {
        if let text = Keychain.read(), let url = URL(string: text), Self.isPC(url) { home = url }
    }

    /// Only number addresses inside a home network are accepted, so a wrong code can never open a website.
    static func isPC(_ url: URL) -> Bool {
        guard url.scheme == "http", let host = url.host else { return false }
        let pieces = host.split(separator: ".", omittingEmptySubsequences: false)
        let n = pieces.compactMap { UInt8($0) }
        guard pieces.count == 4, n.count == 4 else { return false }
        return n[0] == 10 || (n[0] == 192 && n[1] == 168) || (n[0] == 172 && (16...31).contains(n[1]))
    }

    func pair(with text: String) async {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), Self.isPC(url), url.path.hasPrefix("/pair/") else {
            error = tr("This is not an Atlasdijital code.", "هذا ليس رمز Atlasdijital.", "Bu bir Atlasdijital kodu değil.")
            return
        }
        busy = true
        defer { busy = false }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("Atlasdijital (iPhone)", forHTTPHeaderField: "User-Agent")
        do {
            // The PC answers by sending this phone to its own secret address.
            let (_, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200, let address = response.url, Self.isPC(address), address.host == url.host, address.path.hasPrefix("/p/") else {
                error = tr("This code was already used or is too old. Click New code on the PC.", "هذا الرمز مستخدم أو قديم. انقر \"رمز جديد\" على الحاسوب.", "Bu kod kullanılmış veya süresi dolmuş. Bilgisayarda Yeni kod'a tıklayın.")
                return
            }
            Keychain.write(address.absoluteString)
            error = nil
            home = address
        } catch {
            self.error = tr("Your PC did not answer. Check that both are on the same Wi-Fi, allow Local Network if your iPhone asks, then scan again.",
                            "لم يستجب حاسوبك. تأكد من أن الجهازين على شبكة Wi-Fi نفسها، واسمح بالشبكة المحلية إذا سألك الآيفون، ثم امسح مرة أخرى.",
                            "Bilgisayarınız yanıt vermedi. İki cihazın aynı Wi-Fi ağında olduğundan emin olun, iPhone sorarsa Yerel Ağ'a izin verin ve yeniden okutun.")
        }
    }

    func forget() {
        Keychain.delete()
        home = nil
        error = nil
    }
}

enum Keychain {
    private static let item: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "atlasdijital", kSecAttrAccount as String: "pc"]

    static func read() -> String? {
        var query = item
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ text: String) {
        delete()
        var query = item
        query[kSecValueData as String] = Data(text.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(query as CFDictionary, nil)
    }

    static func delete() { SecItemDelete(item as CFDictionary) }
}
