// Target: AbideShieldAction (Shield Action Extension).
// Also add ../Shared/AbideShared.swift to this target.

import ManagedSettings
import UserNotifications

/// "Close" closes the app. "Pause with Abide" can't open Abide directly (iOS
/// doesn't allow it from a shield), so it leaves a Pause request in the App
/// Group and posts one notification the person can tap to get there.
final class ShieldActionExtension: ShieldActionDelegate {
    override func handle(action: ShieldAction, for application: ApplicationToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        switch action {
        case .primaryButtonPressed:
            completionHandler(.close)
        case .secondaryButtonPressed:
            requestPause(appId: AbideShared.tokenKey(application))
            completionHandler(.close)
        @unknown default:
            completionHandler(.close)
        }
    }

    override func handle(action: ShieldAction, for webDomain: WebDomainToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        completionHandler(.close)
    }

    override func handle(action: ShieldAction, for category: ActivityCategoryToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        completionHandler(.close)
    }

    private func requestPause(appId: String?) {
        guard let appId else { return }
        // Property-list values only: no Optionals in UserDefaults.
        var request: [String: String] = ["appId": appId, "label": "this app", "category": "other"]
        if let window = ShieldReconciler.strictestActiveWindow() { request["windowId"] = window.id }
        AbideShared.defaults.set(request, forKey: AbideShared.pendingPauseKey)

        let content = UNMutableNotificationContent()
        content.title = "Abide"
        content.body = "Tap to pause for a moment."
        content.interruptionLevel = .active
        let note = UNNotificationRequest(identifier: "abide.pause", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(note)
    }
}
