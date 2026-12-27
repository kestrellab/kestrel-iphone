import CryptoKit
import Observation
import UIKit

/// Letting other iPhones and iPads sync with this one: whether it is on, who is paired, and the code for the next one.
/// CloudSync keeps the folder in step with the library, as one more place to sync with.
@MainActor @Observable
final class WifiShare {
    static let shared = WifiShare()
    nonisolated static let codeLasts = 300.0

    private(set) var phones: [WifiSyncServer.Phone] = []
    private(set) var code: String?
    private(set) var codeUntil = Date.distantPast
    /// What a paired device says it is doing.
    private(set) var progress: String?
    private(set) var problem: String?
    private(set) var isOpen = false

    /// A paired device's sync got as far as its list.
    @ObservationIgnored var synced: () -> Void = {}
    /// Whether a sync from this device is running, which keeps the screen on by itself.
    @ObservationIgnored var isSyncing: () -> Bool = { false }
    /// This device's ID in the shared folder: other than the ones it uses with the devices it pairs with itself.
    @ObservationIgnored let writer = SyncDeviceID.id(for: "\nshared from this device")
    @ObservationIgnored private var server: WifiSyncServer?
    @ObservationIgnored private var lastBusy = Date.distantPast
    @ObservationIgnored private var lastHeard = Date.distantPast
    @ObservationIgnored private var rest: Task<Void, Never>?
    @ObservationIgnored private var closing: Task<Void, Never>?
    /// The screen is kept on for a transfer, by this and not by a sync or a game.
    @ObservationIgnored private(set) var keepsAwake = false
    /// The name the paired devices know: they look for it, so it stays while there are any.
    @ObservationIgnored private var sharedName: String?

    private struct Saved: Codable {
        var phones: [WifiSyncServer.Phone]
        var name: String?
    }
    private static var file: URL { URL.applicationSupportDirectory.appendingPathComponent("CloudSync/shared-with.json") }

    private init() {
        if let data = try? Data(contentsOf: Self.file), let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            phones = saved.phones
            sharedName = saved.name
        }
    }

    private func save() {
        try? FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        do { try JSONEncoder().encode(Saved(phones: phones, name: sharedName)).write(to: Self.file, options: .atomic) }
        catch { problem = error.localizedDescription }
    }

    /// What this device shows up as. iOS calls every iPhone "iPhone", so one the player hasn't named gets a few letters.
    var name: String {
        if !phones.isEmpty, let sharedName { return sharedName }
        if !SyncDeviceName.chosen.isEmpty { return SyncDeviceName.chosen }
        return UIDevice.current.name + " " + SyncDeviceID.current.uuidString.suffix(4)
    }

    // MARK: Open and closed

    func open() {
        closing?.cancel()
        closing = nil
        // The name can have changed since: with nobody paired, the new one is shown.
        if server != nil, sharedName == name { return }
        close()
        sharedName = name
        save()
        var keys: [UUID: SymmetricKey] = [:]
        for phone in phones {
            if let text = try? SyncCredentials.read(phone.id), let data = Data(base64Encoded: text) { keys[phone.id] = SymmetricKey(data: data) }
        }
        do {
            let folder = SharedSyncFolder.shared
            server = try WifiSyncServer(name: name, keys: keys, changed: folder.mark(of: writer), folder: folder) { event in
                Task { @MainActor in WifiShare.shared.handle(event) }
            }
            isOpen = true
            problem = nil
            SyncLog.write("sharing: open, \(phones.count) paired")
        } catch {
            SyncLog.write("sharing: couldn't open: \(SyncLog.describe(error))")
            problem = Self.blocked
        }
    }

    private static let blocked = "Other devices can't connect to this one. Check Local Network access for Kestrel Lab in Settings › Privacy & Security, then turn this off and on again."

    /// Closed now, or after a while: a look at Control Center shouldn't cut a transfer off.
    func close(after seconds: Double = 0) {
        guard server != nil else { return }
        if seconds > 0 {
            guard closing == nil else { return }
            var background = UIBackgroundTaskIdentifier.invalid
            func end() {
                if background != .invalid { UIApplication.shared.endBackgroundTask(background); background = .invalid }
            }
            background = UIApplication.shared.beginBackgroundTask(withName: "Wi-Fi sync") { [weak self] in self?.close(); end() }
            closing = Task { [weak self] in
                try? await Task.sleep(for: .seconds(seconds))
                if !Task.isCancelled { self?.close() }
                end()
            }
            return
        }
        closing = nil
        server?.stop()
        server = nil
        isOpen = false
        endCode()
        progress = nil
        letSleep()
        SyncLog.write("sharing: closed")
    }

    /// For good: nobody is paired any more, and the folder goes. Everything in it is also in the libraries it came from.
    func turnOff() {
        close()
        for phone in phones { SyncCredentials.forget(phone.id) }
        phones = []
        sharedName = nil
        problem = nil
        try? FileManager.default.removeItem(at: Self.file)
        SharedSyncFolder.shared.removeAll()
    }

    /// After each of this device's own passes over the folder: the others ask for this now and then, and sync when it is new.
    func noteLists() async {
        let writer = writer
        let mark = await Task.detached { SharedSyncFolder.shared.mark(of: writer) }.value
        server?.note(changed: mark)
    }

    // MARK: Pairing

    func newCode() {
        let letters = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let new = String((0..<8).map { _ in letters.randomElement()! })
        code = new
        codeUntil = Date(timeIntervalSinceNow: Self.codeLasts)
        server?.show(code: new)
        stayAwake()
    }

    func endCode() {
        code = nil
        server?.show(code: nil)
    }

    func forget(_ phone: WifiSyncServer.Phone) {
        phones.removeAll { $0.id == phone.id }
        SyncCredentials.forget(phone.id)
        server?.forget(phone.id)
        save()
    }

    private func handle(_ event: WifiSyncServer.Event) {
        switch event {
        case .paired(let phone):
            phones.removeAll { $0.id == phone.id }
            phones.append(phone)
            code = nil
            save()
            SyncLog.write("sharing: paired with \(phone.name)")
        case .heard(let id, let text):
            lastHeard = Date()
            if let text, !text.isEmpty, let phone = phones.first(where: { $0.id == id }) { progress = phone.name + ": " + text }
            stayAwake()
        case .busy:
            lastBusy = Date()
            stayAwake()
        case .synced(let id):
            if let index = phones.firstIndex(where: { $0.id == id }) { phones[index].lastSync = Date(); save() }
            synced()
        case .codeEnded:
            code = nil
        case .failed:
            close()
            problem = Self.blocked
        }
    }

    // MARK: The screen

    /// iOS stops the app once the screen goes off, and a transfer with it.
    private func stayAwake() {
        if !keepsAwake, !UIApplication.shared.isIdleTimerDisabled {
            keepsAwake = true
            UIApplication.shared.isIdleTimerDisabled = true
        }
        guard rest == nil else { return }
        rest = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self else { return }
                if let _ = self.code, self.codeUntil < Date() { self.endCode() }
                if max(self.lastBusy, self.lastHeard).timeIntervalSinceNow < -15 {
                    self.progress = nil
                    if self.code == nil { break }
                }
            }
            self?.letSleep()
        }
    }

    private func letSleep() {
        rest?.cancel()
        rest = nil
        guard keepsAwake else { return }
        keepsAwake = false
        if !isSyncing() { UIApplication.shared.isIdleTimerDisabled = false }
    }
}
