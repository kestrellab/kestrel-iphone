import SwiftUI
import UniformTypeIdentifiers

struct CloudSyncView: View {
    @State private var extrasRevision = 0
    @Environment(CloudSync.self) private var sync
    @State private var pickFolder = false
    @State private var confirmDisconnect = false
    @State private var forgetting: SyncDevice?
    @State private var unpairing: SyncConnection?
    @State private var folderError: String?
    @State private var folderService: SyncService?
    @State private var confirmSwitch = false
    @State private var pcs: [WifiSync.Found] = []
    @State private var searchingPCs = false
    @State private var pairing: WifiSync.Found?
    @State private var pairByAddress = false
    @State private var pcAddress = ""
    @State private var pcCode = ""
    @State private var vpn = false
    @State private var deviceName = SyncDeviceName.chosen
    @State private var confirmStopSharing = false
    private var share: WifiShare { .shared }

    var body: some View {
        Form {
            // First, so a sync that failed isn't hidden below the last one that worked.
            if let error = sync.problem ?? folderError {
                Section("Sync needs attention") {
                    Text(error.localized).foregroundStyle(.secondary)
                    if let device = sync.missing { CarryOnButton(device: device) }
                }
            }
            if sync.connection == nil || sync.connection?.service == .icloud {
                Section {
                    Toggle(isOn: Binding(get: { sync.connection?.service == .icloud },
                                         set: { if $0 { sync.connectICloud() } else { confirmDisconnect = true } })) {
                        Label("iCloud (automatic)", systemImage: "icloud.fill")
                    }
                    .disabled(sync.isWorking || sync.checkingICloud)
                } footer: {
                    if sync.connection == nil && sync.icloud == .notSetUp {
                        Text(ICloudContainer.notSetUpMessage.localized)
                    } else if sync.connection == nil && sync.icloud == .unavailable {
                        Text(ICloudContainer.unavailableMessage.localized)
                    } else {
                        Text("Your games, battery saves and save states stay together on iPhone, iPad and Mac with the same Apple Account. Nothing to set up. Uses your iCloud storage. In iCloud Drive they're in the Kestrel folder, which iCloud for Windows shows too.")
                    }
                }
            }
            if sync.connection?.service == .folder && sync.icloud == .available {
                Section {
                    Button { confirmSwitch = true } label: { Label("Switch to iCloud (automatic)", systemImage: "icloud.fill") }
                        .disabled(sync.isWorking || sync.checkingICloud)
                } footer: {
                    Text("Sync through Kestrel Lab's own iCloud folder, with nothing to choose on each device. Switch each of your devices. Your current folder isn't changed or deleted.")
                }
            }
            if vpn, sync.connection?.service == .wifi {
                Section {
                    Label("A VPN is on. It can make Wi-Fi sync many times slower or stop it. Turn it off on both devices while they sync.", systemImage: "exclamationmark.triangle")
                        .font(.callout)
                }
            }
            if sync.waitsToStart {
                Section {
                    Button { sync.syncNow() } label: {
                        Label(sync.chooseGames ? "Start the first sync" : "Sync everything", systemImage: "arrow.triangle.2.circlepath")
                    }
                } header: {
                    if sync.connections.count > 1 {
                        Text(String(format: "Nothing has been sent to %@ yet".localized,
                                    sync.connections.filter { sync.waiting.contains($0.id) }.compactMap(\.folderName).joined(separator: ", ")))
                    } else { Text("Nothing has been sent yet") }
                } footer: {
                    Text(sync.chooseGames
                         ? "Open To your other devices below and turn off what you don't want to share, then start the first sync."
                         : "This sends every game on this device and adds your other devices' games here. To pick them instead, turn on Choose what syncs below first.")
                }
            }
            Section {
                TextField(UIDevice.current.name, text: $deviceName).autocorrectionDisabled()
            } header: {
                Text("This device's name")
            } footer: {
                Text("What your other devices call this one, so you can tell two apart. They see a new name after the next sync.")
            }
            if let connection = sync.connection {
                Section {
                    if connection.service != .icloud { LabeledContent("Service", value: connection.service.title) }
                    if connection.service != .wifi, let folder = connection.folderName { LabeledContent("Folder", value: folder) }
                    Toggle("Sync automatically", isOn: Binding(get: { sync.automatic }, set: { sync.setAutomatic($0) }))
                    if let date = sync.lastSync { LabeledContent("Last sync") { Text(date, format: .dateTime.month().day().hour().minute()) } }
                    if let result = sync.lastResult, !sync.isWorking { Text(result.localized).font(.callout).foregroundStyle(.secondary) }
                    if sync.isWorking {
                        if let fraction = sync.fraction {
                            VStack(alignment: .leading, spacing: 6) {
                                ProgressView(value: fraction)
                                Text(sync.status).font(.callout).foregroundStyle(.secondary)
                            }
                        } else {
                            HStack { ProgressView(); Text(sync.status.localized) }
                        }
                        Button("Stop sync") { sync.stop() }
                    } else if !sync.waitsToStart {
                        Button("Sync now") { sync.syncNow() }
                    }
                    if SyncLog.exists {
                        ShareLink(item: SyncLog.url) { Label("Send sync log", systemImage: "doc.text") }
                    }
                } footer: {
                    if connection.service == .google {
                        Text(connection.visible == true
                             ? "Automatic sync runs when you open Kestrel Lab, import a game, or finish playing. Keep the app open during a long upload. Your files are in the Kestrel Lab Sync folder in My Drive. Files over 32 MB are stored in pieces there, which Kestrel Lab puts back together."
                             : "Automatic sync runs when you open Kestrel Lab, import a game, or finish playing. Keep the app open during a long upload. Your files are in Kestrel Lab's own hidden folder in Google Drive: they use your storage but don't show among your Drive files.")
                    } else {
                        Text("Automatic sync runs when you open Kestrel Lab, import a game, or finish playing.")
                    }
                }
                if connection.service == .wifi { wifiDevices; sharing }
                if connection.service == .google, connection.visible != true || connection.hiddenCopy == true {
                    DriveFolderSection(visible: connection.visible == true)
                }
                Section {
                    Toggle("Choose what syncs", isOn: Binding(get: { sync.chooseGames }, set: { sync.setChooseGames($0) }))
                    if sync.chooseGames {
                        NavigationLink { SyncGetView() } label: {
                            LabeledContent("From your other devices",
                                           value: String(format: "%lld to add".localized, sync.cloudGames.count + sync.cloudFiles.filter { !$0.here }.count))
                        }
                        NavigationLink { SyncSendView() } label: { Text("To your other devices") }
                    }
                } header: {
                    Text("Games and system files")
                } footer: {
                    Text(sync.chooseGames
                         ? "Pick games, BIOS and firmware console by console. Your other devices see what you share, and only what one of you picks is sent or added; saves follow the games you pick. What's already in the cloud stays there."
                         : "Every game on this device is sent, and games from your other devices are downloaded here.")
                }
                Section {
                    // With choosing on, system files are picked one by one above.
                    ForEach(SyncExtraKind.allCases.filter { !(sync.chooseGames && $0 == .bios) }, id: \.self) { kind in
                        Toggle(kind.title.localized, isOn: Binding(get: { kind.isOn }, set: { on in
                            UserDefaults.standard.set(on, forKey: kind.settingKey)
                            extrasRevision += 1
                        }))
                    }
                    .id(extrasRevision)
                } header: {
                    Text("Also sync")
                } footer: {
                    Text(sync.chooseGames
                         ? "Your own texture packs and manuals. A device gets the files it doesn't have; nothing is replaced or removed. Texture packs can be large."
                         : "Your own BIOS and system files, texture packs and manuals, so another device can play straight away. A device gets the files it doesn't have; nothing is replaced or removed. Texture packs can be large.")
                }
                if !sync.conflicts.isEmpty {
                    Section("Choose a save version") {
                        ForEach(sync.conflicts) { conflict in
                            NavigationLink {
                                SaveConflictView(conflict: conflict)
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(conflict.title.localized)
                                    Text(SyncSlot.title(conflict.slot)).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                if sync.devices.count > 1 {
                    Section {
                        ForEach(sync.devices) { device in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(device.name + (device.isThis ? " " + "(this device)".localized : ""))
                                    Text(String(format: "%lld games".localized, device.games))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if sync.isForgetting(device) {
                                    Text("Goes at the next sync").font(.caption).foregroundStyle(.secondary)
                                } else if !device.isThis {
                                    Button("Forget", role: .destructive) { forgetting = device }
                                        .buttonStyle(.borderless)
                                }
                            }
                        }
                    } header: {
                        Text("Devices")
                    } footer: {
                        Text("Every device syncing with this folder. An older copy of this phone can show up here if it was paired again; forget it so its games aren't listed twice.")
                    }
                    .disabled(sync.isWorking)
                }
                Section {
                    Button("Restore games removed from this device") { sync.syncNow(restoreRemoved: true) }
                    if connection.service != .wifi { Button("Disconnect", role: .destructive) { confirmDisconnect = true } }
                } footer: {
                    Text("Removing a game from your library keeps its cloud copy. Disconnecting keeps your games and saves on this device and in the cloud.")
                }
                .disabled(sync.isWorking)
            } else {
                Section {
                    Button { pickFolder = true } label: { Label("Choose a folder in Files", systemImage: "folder") }
                } footer: {
                    Text("Choose the same folder on each device, in iCloud Drive or a provider such as Dropbox, OneDrive or Google Drive. Kestrel Lab creates a Kestrel Lab Sync folder inside it.")
                }
                Section {
                    ForEach([SyncService.google, .dropbox], id: \.self) { service in
                        if service.configured {
                            Button { Task { await sync.connectAccount(service) } } label: {
                                Label(String(format: "Connect %@".localized, service.title), systemImage: "person.crop.circle")
                            }
                        } else {
                            Button { folderService = service } label: {
                                Label(String(format: "Use %@ in Files".localized, service.title), systemImage: "folder")
                            }
                        }
                    }
                    if sync.signingIn { ProgressView("Signing in") }
                } footer: {
                    Text("Connect the same account on each device to sync ROMs, battery saves, and save states with their screenshots.")
                }
                .disabled(sync.signingIn)
                Section {
                    pairingRows
                } header: {
                    Text("Your devices (Wi-Fi)")
                } footer: {
                    Text("Sync with Kestrel Lab on your Windows PC, Android device or another iPhone or iPad over your home Wi-Fi, with no cloud account. You can add more than one. On the other device, open Settings › Cloud Sync, turn on Wi-Fi sync (on an iPhone or iPad: Let other iPhones connect) and show its pairing code, then type the code here.")
                }
                .disabled(sync.signingIn)
                sharing
            }
        }
        .labelStyle(.tealIcon)
        .onChange(of: deviceName) { _, name in SyncDeviceName.chosen = name }
        .navigationTitle("Cloud Sync")
        .fileImporter(isPresented: $pickFolder, allowedContentTypes: [.folder]) { result in
            do { let url = try result.get(); folderError = nil; sync.chooseFolder(url) }
            catch let error as CocoaError where error.code == .userCancelled {}
            catch { folderError = error.localizedDescription }
        }
        .task {
            while !Task.isCancelled {
                vpn = WifiSync.vpnIsOn
                try? await Task.sleep(for: .seconds(3))
            }
        }
        .confirmationDialog(String(format: "Forget %@?".localized, forgetting?.name ?? ""),
                            isPresented: Binding(get: { forgetting != nil }, set: { if !$0 { forgetting = nil } }),
                            titleVisibility: .visible, presenting: forgetting) { device in
            Button("Forget", role: .destructive) { sync.forget(device) }
        } message: { device in
            Text(String(format: "Its list of %lld games leaves the sync folder, so they stop showing under From your other devices. Game files stay, and nothing on this phone changes. If that device syncs again, it comes back.".localized, device.games))
        }
        .confirmationDialog(String(format: "Stop syncing with %@?".localized, unpairing?.folderName ?? ""),
                            isPresented: Binding(get: { unpairing != nil }, set: { if !$0 { unpairing = nil } }),
                            titleVisibility: .visible, presenting: unpairing) { place in
            Button("Disconnect", role: .destructive) { sync.disconnect(place) }
        } message: { _ in
            Text("Your games and saves stay on both devices. To sync with it again, pair it again.")
        }
        .confirmationDialog("Disconnect this device from cloud sync?", isPresented: $confirmDisconnect) {
            Button("Disconnect", role: .destructive) { sync.disconnect() }
        }
        .confirmationDialog("Switch this device to iCloud (automatic)?", isPresented: $confirmSwitch, titleVisibility: .visible) {
            Button("Switch to iCloud") { sync.switchToICloud() }
        } message: {
            Text("This device uploads its games and saves to iCloud. Your current sync folder stays as it is; delete it yourself once all your devices have switched.")
        }
        .task { await sync.refreshICloud() }
        .onAppear { sync.applySending() }
        .alert(String(format: "Pair with %@".localized, pairing?.name ?? "the other device".localized),
               isPresented: Binding(get: { pairing != nil || pairByAddress }, set: { if !$0 { pairing = nil; pairByAddress = false } })) {
            if pairByAddress { TextField("Address, such as 192.168.1.20", text: $pcAddress).keyboardType(.numbersAndPunctuation) }
            TextField("Code", text: $pcCode).textInputAutocapitalization(.characters).autocorrectionDisabled()
            Button("Pair") {
                let pc = pairing, address = pairByAddress ? pcAddress : nil, code = pcCode
                Task { await sync.connectPC(pc, address: address, code: code) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Type the code shown on the other device in Settings › Cloud Sync › Wi-Fi sync.")
        }
        .alert(String(format: "Use %@ in Files".localized, folderService?.title ?? "a provider".localized),
               isPresented: Binding(get: { folderService != nil }, set: { if !$0 { folderService = nil } })) {
            Button("Choose folder") { pickFolder = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Sign in to the provider’s iOS app and enable its location in Files. Choose the same folder on each device if the provider allows folder selection. Direct account sign-in requires a configured Kestrel Lab build.")
        }
    }

    /// The paired devices, and adding another beside them.
    private var wifiDevices: some View {
        Section {
            ForEach(sync.others) { place in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(place.folderName ?? "PC")
                        Text(state(of: place)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Disconnect", role: .destructive) { unpairing = place }
                        .buttonStyle(.borderless)
                        .disabled(sync.isWorking)
                }
            }
            pairingRows.disabled(sync.signingIn)
        } header: {
            Text("Your devices (Wi-Fi)")
        } footer: {
            Text("Each sync goes to every device here in turn, and saves from one are passed on to the others. A device has to be on, on the same Wi-Fi, with Kestrel Lab open. One that isn't catches up at a later sync. With automatic sync on, a save made on one of them also arrives here a few seconds after you close the game there, while Kestrel Lab is open here. That needs the latest Kestrel Lab on it.")
        }
    }

    /// Other iPhones and iPads syncing with this one.
    private var sharing: some View {
        Section {
            Toggle(isOn: Binding(get: { sync.share != nil }, set: { if $0 { sync.setSharing(true) } else { confirmStopSharing = true } })) {
                Label("Let other iPhones connect", systemImage: "iphone.radiowaves.left.and.right")
            }
            .disabled(sync.isWorking || sync.signingIn)
            .confirmationDialog("Stop letting other iPhones connect?", isPresented: $confirmStopSharing, titleVisibility: .visible) {
                Button("Stop", role: .destructive) { sync.setSharing(false) }
            } message: {
                Text("Paired iPhones and iPads stop syncing with this one, and have to be paired again if you turn this back on. Games and saves stay on every device.")
            }
            if sync.share != nil {
                if let problem = share.problem { Text(problem.localized).font(.callout).foregroundStyle(.secondary) }
                if let code = share.code {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(code.prefix(4) + " " + code.suffix(4)).font(.title.monospaced().weight(.semibold))
                            .accessibilityLabel(Text(verbatim: code.map(String.init).joined(separator: " ")))
                        Text(String(format: "On the other iPhone, choose “%@” and type this code within 5 minutes.".localized, share.name))
                            .font(.caption).foregroundStyle(.secondary)
                        if let address = WifiSync.ownAddress {
                            Text(String(format: "If it isn't found: Enter a device's address, %@".localized, address))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Button { share.newCode() } label: { Label("Show a pairing code", systemImage: "number.square") }
                        .disabled(!share.isOpen)
                }
                if let progress = share.progress { Text(verbatim: progress).font(.callout).foregroundStyle(.secondary) }
                ForEach(share.phones) { phone in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: phone.name)
                            Text(phone.lastSync.map { String(format: "Last sync %@".localized, $0.formatted(.dateTime.month().day().hour().minute())) } ?? "Not synced yet".localized)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Remove", role: .destructive) { share.forget(phone) }.buttonStyle(.borderless)
                    }
                }
            }
        } header: {
            Text("Other iPhones and iPads")
        } footer: {
            Text("Turn this on on one of the two. On the other, tap Find my devices, choose this one and type its code. Keep Kestrel Lab open on both, on the same Wi-Fi, with no game running. This is meant for your own devices: saves are shared too, and newer progress replaces older on both. To give a friend one save and keep your own progress apart, use Save files on the game's page.")
        }
    }

    private func state(of place: SyncConnection) -> String {
        if sync.current == place.id { return "Syncing".localized }
        if sync.waiting.contains(place.id) { return "Waiting for its first sync".localized }
        if let note = sync.placeNotes[place.id] { return note.localized }
        guard let date = sync.reports[place.id]?.lastSync else { return "Not synced yet".localized }
        return String(format: "Last sync %@".localized, date.formatted(.dateTime.month().day().hour().minute()))
    }

    @ViewBuilder private var pairingRows: some View {
        ForEach(pcs) { pc in
            Button { pcCode = ""; pairing = pc } label: {
                Label(sync.connections.contains { $0.folderName == pc.name } ? String(format: "Pair again with %@".localized, pc.name) : pc.name,
                      systemImage: "laptopcomputer.and.iphone")
            }
        }
        Button {
            Task {
                searchingPCs = true
                // This one is there too, while others can connect to it.
                pcs = await WifiSync.browse().filter { !share.isOpen || $0.name != share.name }
                searchingPCs = false
            }
        } label: {
            if searchingPCs { ProgressView("Looking for your devices") }
            else { Label(sync.others.isEmpty ? "Find my devices" : "Add another device", systemImage: "wifi") }
        }
        .disabled(searchingPCs)
        Button { pcCode = ""; pairByAddress = true } label: { Label("Enter a device's address", systemImage: "number") }
        if sync.signingIn, sync.connection?.service == .wifi { ProgressView("Pairing") }
    }
}

/// Wi-Fi: forgets a device whose list has gone missing, so syncing goes on without it.
private struct CarryOnButton: View {
    let device: SyncDevice
    @Environment(CloudSync.self) private var sync
    @State private var confirm = false

    var body: some View {
        Button("Carry on without that device") { confirm = true }
            .disabled(sync.isWorking)
            .confirmationDialog("Carry on without that device?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Carry on") { sync.forget(device) }
            } message: {
                Text("Choose this for a device you no longer use, or an earlier pairing of one. Saves only that device had may not arrive here. Your games and saves on this device stay. If it syncs again, it comes back.")
            }
    }
}

/// Google Drive: from the app's hidden folder to one in My Drive, and the hidden copy's removal afterwards.
private struct DriveFolderSection: View {
    let visible: Bool
    @Environment(CloudSync.self) private var sync
    @State private var confirmVisible = false
    @State private var confirmDelete = false

    var body: some View {
        Section {
            if visible {
                Button(role: .destructive) { confirmDelete = true } label: { Label("Delete the old hidden copy", systemImage: "trash") }
                    .confirmationDialog("Delete the old hidden copy?", isPresented: $confirmDelete, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) { sync.deleteHiddenCopy() }
                    } message: {
                        Text("This can't be undone. Games and saves on this device and in the new folder stay. Anything only another device put in the hidden folder is lost.")
                    }
            } else {
                Button { confirmVisible = true } label: { Label("Show the sync folder in Google Drive", systemImage: "folder") }
                    .confirmationDialog("Show the sync folder in Google Drive?", isPresented: $confirmVisible, titleVisibility: .visible) {
                        Button("Continue") { Task { await sync.showDriveFolder() } }
                    } message: {
                        Text("Google asks you to sign in again: tick every box on its page. Then this device sends its games and saves once more, into the new folder. The hidden copy stays until you delete it, so both use your storage until then.")
                    }
                if sync.signingIn { ProgressView("Signing in") }
            }
        } footer: {
            Text(visible ? "The copy in the hidden folder still uses your Google storage. Delete it once every device has switched and synced."
                         : "Moves sync to a Kestrel Lab Sync folder you can open in Google Drive. Switch each of your devices.")
        }
        .disabled(sync.isWorking || sync.signingIn)
    }
}

private struct SaveConflictView: View {
    let conflict: SyncConflict
    @Environment(CloudSync.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @State private var selected: SaveRevision?

    var body: some View {
        List {
            Section {
                ForEach(conflict.versions) { version in
                    Button { selected = version } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(version.deviceName + (sync.connections.contains { $0.id == version.writer } ? " " + "(this device)".localized : ""))
                            Text(version.date.formatted(date: .abbreviated, time: .standard))
                            Text(version.files.isEmpty ? "Deleted".localized : ByteCountFormatter.string(fromByteCount: version.files.values.reduce(0) { $0 + $1.size }, countStyle: .file))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } header: { Text(conflict.title.localized) } footer: {
                Text("These versions were changed independently. Choose the one you want to use across your devices.")
            }
        }
        .labelStyle(.tealIcon)
        .disabled(sync.isWorking)
        .navigationTitle(SyncSlot.title(conflict.slot))
        .confirmationDialog("Use this version across your devices?", isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }), presenting: selected) { version in
            Button(version.files.isEmpty ? "Use deletion" : "Use this save", role: .destructive) {
                sync.choose(conflict, version)
                dismiss()
            }
        }
    }
}
