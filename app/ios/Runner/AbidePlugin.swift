import ContactsUI
import FamilyControls
import Flutter
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import UserNotifications
import WidgetKit

/// iOS side of the `org.abide/platform` channel (see channel_platform.dart).
final class AbidePlugin: NSObject, FlutterPlugin, CNContactPickerDelegate, UIDocumentPickerDelegate {
    private let channel: FlutterMethodChannel
    private var contactResult: FlutterResult?
    private var vaultResult: FlutterResult?

    init(channel: FlutterMethodChannel) {
        self.channel = channel
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(didBecomeActive),
            name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    /// Keep Abide's data out of iCloud and computer backups: the only copy that
    /// leaves the phone is an encrypted export the person makes themselves.
    /// Marks the app's and the App Group's Library folders (where preferences,
    /// saved state and Screen Time selections live) as excluded.
    static func excludeFromBackups() {
        let fm = FileManager.default
        var dirs = fm.urls(for: .libraryDirectory, in: .userDomainMask)
        dirs += fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        if let group = fm.containerURL(forSecurityApplicationGroupIdentifier: AbideShared.appGroup) {
            dirs.append(group.appendingPathComponent("Library", isDirectory: true))
        }
        for var url in dirs {
            try? fm.createDirectory(at: url, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
        }
    }

    static func register(with registrar: FlutterPluginRegistrar) {
        excludeFromBackups()
        let channel = FlutterMethodChannel(name: "org.abide/platform", binaryMessenger: registrar.messenger())
        let instance = AbidePlugin(channel: channel)
        registrar.addMethodCallDelegate(instance, channel: channel)
    }

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any] ?? [:]
        switch call.method {
        case "status":
            let ok = AuthorizationCenter.shared.authorizationStatus == .approved
            result(["authorized": ok, "isDefaultLauncher": false])

        case "privacyCheck":
            // iOS has no internet permission to inspect; report the backup
            // exclusion, which Abide can read back.
            var excluded = false
            if let lib = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first,
               let values = try? lib.resourceValues(forKeys: [.isExcludedFromBackupKey]) {
                excluded = values.isExcludedFromBackup ?? false
            }
            result(["backupsExcluded": excluded])

        case "requestBlocking":
            Task { @MainActor in
                do {
                    try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
                    // The shield's "Pause with Abide" button can only reach the
                    // app through a notification the person taps.
                    _ = try? await UNUserNotificationCenter.current()
                        .requestAuthorization(options: [.alert])
                    result(nil)
                } catch {
                    result(FlutterError(code: "auth", message: error.localizedDescription, details: nil))
                }
            }

        case "chooseAppsForWindow":
            guard let id = args["windowId"] as? String else { return result(nil) }
            presentPicker(windowId: id, allowedList: (args["list"] as? String) == "allowed", result: result)

        case "sync":
            guard let json = args["json"] as? String else { return result(nil) }
            AbideShared.defaults.set(json, forKey: AbideShared.syncKey)
            ShieldReconciler.reconcile()
            ShieldReconciler.scheduleMonitoring()
            WidgetCenter.shared.reloadAllTimelines()
            result(nil)

        case "pickContact":
            contactResult?(nil)
            contactResult = result
            let picker = CNContactPickerViewController()
            picker.delegate = self
            picker.displayedPropertyKeys = [CNContactPhoneNumbersKey]
            picker.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count > 0")
            picker.predicateForSelectionOfContact = NSPredicate(value: false)
            topViewController()?.present(picker, animated: true)

        case "takeInitialPauseRequest":
            result(takePendingPause())

        case "pickVault":
            vaultResult?(nil)
            vaultResult = result
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
            picker.delegate = self
            topViewController()?.present(picker, animated: true)

        case "vaultRead":
            guard let uri = args["uri"] as? String, let path = args["path"] as? String else { return result(nil) }
            result(VaultFiles.read(bookmark: uri, path: path))

        case "vaultWrite":
            guard let uri = args["uri"] as? String, let path = args["path"] as? String,
                  let content = args["content"] as? String else { return result(false) }
            result(VaultFiles.write(bookmark: uri, path: path, content: content))

        case "vaultList":
            guard let uri = args["uri"] as? String, let dir = args["dir"] as? String else { return result(nil) }
            result(VaultFiles.list(bookmark: uri, dir: dir))

        case "releaseVault", "startAppFocus", "setFocus":
            result(nil)

        case "installedApps": result([])
        case "essentialApps": result([:])
        case "launchApp", "goHome", "openLauncherSettings", "openAppInfo": result(nil) // iOS can't open other apps by id
        default: result(FlutterMethodNotImplemented)
        }
    }

    // MARK: Pause requests from the shield

    private func takePendingPause() -> [String: Any]? {
        guard let p = AbideShared.defaults.dictionary(forKey: AbideShared.pendingPauseKey) else { return nil }
        AbideShared.defaults.removeObject(forKey: AbideShared.pendingPauseKey)
        return p
    }

    @objc private func didBecomeActive() {
        ShieldReconciler.reconcile()
        if let p = takePendingPause() { channel.invokeMethod("pauseRequested", arguments: p) }
    }

    // MARK: Obsidian vault folder

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return documentPickerWasCancelled(controller) }
        vaultResult?(VaultFiles.info(pickedFolder: url))
        vaultResult = nil
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        vaultResult?(nil)
        vaultResult = nil
    }

    // MARK: FamilyActivityPicker

    private func presentPicker(windowId: String, allowedList: Bool, result: @escaping FlutterResult) {
        let initial = (allowedList ? AbideShared.allowed(for: windowId) : AbideShared.selection(for: windowId))
            ?? FamilyActivitySelection()
        var host: UIViewController?
        let view = PickerView(selection: initial, title: allowedList ? "Allowed while working" : "What pauses") { chosen in
            host?.dismiss(animated: true)
            guard let chosen else { return result(nil) }
            if allowedList { AbideShared.saveAllowed(chosen, for: windowId) } else { AbideShared.save(chosen, for: windowId) }
            ShieldReconciler.reconcile()
            result(chosen.applicationTokens.count + chosen.categoryTokens.count + chosen.webDomainTokens.count)
        }
        let vc = UIHostingController(rootView: view)
        host = vc
        topViewController()?.present(vc, animated: true)
    }

    // MARK: Contacts

    func contactPicker(_ picker: CNContactPickerViewController, didSelect property: CNContactProperty) {
        let name = CNContactFormatter.string(from: property.contact, style: .fullName) ?? ""
        let phone = (property.value as? CNPhoneNumber)?.stringValue ?? ""
        contactResult?(["name": name.isEmpty ? phone : name, "phone": phone])
        contactResult = nil
    }

    func contactPickerDidCancel(_ picker: CNContactPickerViewController) {
        contactResult?(nil)
        contactResult = nil
    }

    private func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.first { $0.activationState == .foregroundActive } as? UIWindowScene
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

private struct PickerView: View {
    @State var selection: FamilyActivitySelection
    let title: String
    let onDone: (FamilyActivitySelection?) -> Void

    var body: some View {
        NavigationView {
            FamilyActivityPicker(selection: $selection)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { onDone(nil) } }
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { onDone(selection) } }
                }
        }
    }
}
