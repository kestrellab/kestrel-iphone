import AuthenticationServices
import CryptoKit
import Security
import UIKit

enum SyncService: String, Codable, CaseIterable {
    case folder, google, dropbox, icloud, wifi

    var title: String {
        switch self { case .folder: "iCloud Drive / Files".localized; case .icloud: "iCloud"; case .google: "Google Drive"; case .dropbox: "Dropbox"; case .wifi: "Your devices (Wi-Fi)".localized }
    }
    private var registration: String {
        let key = self == .google ? "TexelGoogleClientPrefix" : "TexelDropboxAppKey"
        return Bundle.main.object(forInfoDictionaryKey: key) as? String ?? ""
    }
    var configured: Bool { self != .folder && self != .icloud && self != .wifi && !registration.isEmpty && registration != "unconfigured" && !registration.contains("$") }
    var clientID: String { self == .google ? registration + ".apps.googleusercontent.com" : registration }
    var scheme: String { self == .google ? "com.googleusercontent.apps." + registration : "db-" + registration }
    var redirect: String { self == .google ? scheme + ":/oauthredirect" : scheme + "://2/token" }
    var tokenURL: URL {
        URL(string: self == .google ? "https://oauth2.googleapis.com/token" : "https://api.dropboxapi.com/oauth2/token")!
    }
}

struct SyncConnection: Codable, Identifiable {
    /// This device's name in the sync folder and to a paired PC: the same on every new connection, and kept across
    /// reinstalls (SyncDeviceID), so other devices don't collect stale copies of it. Connections made before keep theirs.
    var id = SyncDeviceID.current
    let service: SyncService
    var bookmark: Data?
    var folderName: String?
    /// Wi-Fi sync: the PC's last address (its name is folderName, for finding it again by Bonjour).
    var host: String?
    /// Google Drive: the folder is an ordinary one in My Drive. Connections from before that use the app's hidden folder.
    var visible: Bool?
    /// Google Drive: the hidden folder this connection moved away from may still hold its copy.
    var hiddenCopy: Bool?

    /// Wi-Fi sync the other way round: the folder this device keeps itself, for the iPhones and iPads that sync with it.
    var hosted: Bool?

    static let visibleScope = "https://www.googleapis.com/auth/drive.file"
    static let hiddenScope = "https://www.googleapis.com/auth/drive.appdata"
}

private extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// One ID for this device in every sync, kept in Keychain, which survives deleting and reinstalling the app (settings don't).
/// What the other devices call this one. iOS tells apps only "iPhone" or "iPad", so the player can name it.
enum SyncDeviceName {
    private static let key = "cloudSync.deviceName"
    @MainActor static var current: String { chosen.isEmpty ? UIDevice.current.name : chosen }
    static var chosen: String {
        get { UserDefaults.standard.string(forKey: key) ?? "" }
        set {
            // It names a folder too.
            let plain = newValue.components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|[]").union(.controlCharacters)).joined(separator: " ")
            UserDefaults.standard.set(String(plain.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).prefix(40)), forKey: key)
        }
    }
}

enum SyncDeviceID {
    /// This device's ID with one of several paired devices: always the same for that one, also after a reinstall.
    static func id(for name: String) -> UUID {
        var bytes = Array(SHA256.hash(data: Data((current.uuidString + "\n" + name).utf8)).prefix(16))
        bytes[6] = bytes[6] & 0x0F | 0x50
        bytes[8] = bytes[8] & 0x3F | 0x80
        return NSUUID(uuidBytes: bytes) as UUID
    }

    private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                               kSecAttrService as String: "com.samgoldsteinm.kestrellab.syncdevice",
                                               kSecAttrAccount as String: "id"]
    static var current: UUID {
        var read = query
        read[kSecReturnData as String] = true
        var result: CFTypeRef?
        if SecItemCopyMatching(read as CFDictionary, &result) == errSecSuccess, let data = result as? Data,
           let text = String(data: data, encoding: .utf8), let id = UUID(uuidString: text) {
            return id
        }
        let id = UUID()
        var values = query
        values[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        values[kSecValueData as String] = Data(id.uuidString.utf8)
        SecItemDelete(query as CFDictionary)
        _ = SecItemAdd(values as CFDictionary, nil)
        return id
    }
}

enum SyncCredentials {
    private static func query(_ id: UUID) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "app.texel.cloudsync",
         kSecAttrAccount as String: id.uuidString]
    }
    static func save(_ token: String, id: UUID) throws {
        var values = query(id)
        values[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        values[kSecValueData as String] = Data(token.utf8)
        // The device ID stays the same from one connection to the next: an old one's item may still be there.
        SecItemDelete(query(id) as CFDictionary)
        guard SecItemAdd(values as CFDictionary, nil) == errSecSuccess else { throw SyncProblem("The account could not be saved in Keychain.") }
    }
    static func read(_ id: UUID) throws -> String {
        var values = query(id)
        values[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(values as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, let token = String(data: data, encoding: .utf8) else {
            throw SyncProblem("Reconnect your cloud account in Settings to continue syncing.")
        }
        return token
    }
    static func forget(_ id: UUID) { SecItemDelete(query(id) as CFDictionary) }
}

struct CloudToken: Decodable {
    let access_token: String
    let refresh_token: String?
    let expires_in: Int?
    let scope: String?

    static func request(_ service: SyncService, fields: [String: String], session: URLSession = .shared) async throws -> Self {
        var parts = URLComponents()
        parts.queryItems = fields.merging(["client_id": service.clientID]) { first, _ in first }.map(URLQueryItem.init)
        var request = URLRequest(url: service.tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data((parts.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw SyncProblem(String(format: "%@ could not authorize Kestrel Lab. Check the connection or reconnect your account.".localized, service.title))
        }
        return try JSONDecoder().decode(Self.self, from: data)
    }
}

@MainActor
final class CloudSignIn: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
    }

    /// `scope` replaces the sync's own (Google Drive games ask to read the Drive); `id` is where the sign-in is kept.
    func connect(_ service: SyncService, scope: String? = nil, id: UUID? = nil) async throws -> SyncConnection {
        guard service.configured else { throw SyncProblem(String(format: "Direct %@ sign-in needs a Kestrel Lab app registration.".localized, service.title)) }
        func nonce() throws -> String {
            var bytes = [UInt8](repeating: 0, count: 32)
            guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw SyncProblem("Sign-in could not start.") }
            return Data(bytes).base64URL
        }
        let verifier = try nonce(), state = try nonce()
        var url = URLComponents(string: service == .google ? "https://accounts.google.com/o/oauth2/v2/auth" : "https://www.dropbox.com/oauth2/authorize")!
        var fields = ["client_id": service.clientID, "redirect_uri": service.redirect, "state": state,
                      "response_type": "code", "code_challenge_method": "S256",
                      "code_challenge": Data(SHA256.hash(data: Data(verifier.utf8))).base64URL]
        if service == .google {
            fields["scope"] = scope ?? SyncConnection.visibleScope
            fields["access_type"] = "offline"
            fields["prompt"] = "consent"
        } else {
            fields["scope"] = "files.metadata.read files.content.read files.content.write"
            fields["token_access_type"] = "offline"
        }
        url.queryItems = fields.map(URLQueryItem.init)
        guard let authorization = url.url else { throw SyncProblem("The sign-in address is invalid.") }
        defer { session = nil }
        let callback: URL = try await withCheckedThrowingContinuation { continuation in
            let auth = ASWebAuthenticationSession(url: authorization, callbackURLScheme: service.scheme) { url, error in
                if let url { continuation.resume(returning: url) }
                else { continuation.resume(throwing: error ?? CancellationError()) }
            }
            auth.presentationContextProvider = self
            session = auth
            if !auth.start() { continuation.resume(throwing: SyncProblem("The sign-in window could not open.")) }
        }
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard callback.absoluteString.components(separatedBy: "?").first == service.redirect,
              items.first(where: { $0.name == "state" })?.value == state,
              let code = items.first(where: { $0.name == "code" })?.value else {
            throw SyncProblem("Sign-in was not completed.")
        }
        let token = try await CloudToken.request(service, fields: ["grant_type": "authorization_code", "code": code,
                                                     "code_verifier": verifier, "redirect_uri": service.redirect])
        // Google lets the player untick what was asked for.
        if service == .google, let granted = token.scope?.split(separator: " ").map(String.init),
           !(fields["scope"] ?? "").split(separator: " ").allSatisfy({ granted.contains(String($0)) }) {
            throw SyncProblem("Kestrel Lab needs the access it asks for. Connect again and tick every box on Google's page.")
        }
        guard let refresh = token.refresh_token else { throw SyncProblem("Allow offline access so Kestrel Lab can sync between sessions.") }
        var connection = SyncConnection(service: service)
        if service == .google { connection.visible = true }
        if let id { connection.id = id; SyncCredentials.forget(id) }
        try SyncCredentials.save(refresh, id: connection.id)
        return connection
    }
}
