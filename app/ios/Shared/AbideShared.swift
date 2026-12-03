// Shared by the Runner app and every extension (add this file to each target).
//
// The Dart app owns the rules and writes them to the App Group as JSON on
// every change. The app and the DeviceActivity monitor extension both call
// `ShieldReconciler.reconcile`, which recomputes every window's shield from
// scratch — so a missed callback heals itself at the next one.

import DeviceActivity
import FamilyControls
import Foundation
import ManagedSettings

enum AbideShared {
    static let appGroup = "group.org.abide.abide"
    static var defaults: UserDefaults { UserDefaults(suiteName: appGroup) ?? .standard }

    static let syncKey = "abide.sync"
    static let pendingPauseKey = "abide.pendingPause"
    static func selectionKey(_ windowId: String) -> String { "abide.selection.\(windowId)" }
    /// The window's whitelist ("allowed while working").
    static func allowedKey(_ windowId: String) -> String { "abide.allowed.\(windowId)" }

    // MARK: Sync payload (mirrors ChannelPlatform.sync in Dart)

    struct Payload: Decodable {
        let policy: Policy
        let passes: [Pass]
        let widget: Widget?
    }

    struct Policy: Decodable {
        let windows: [Window]
        let sessions: [Session]?

        /// In force by schedule, or by a session started by hand.
        func isActive(_ w: Window, at date: Date) -> Bool {
            if w.isActive(at: date) { return true }
            guard w.enabled else { return false }
            return (sessions ?? []).contains { $0.windowId == w.id && $0.covers(date) }
        }
    }

    struct Session: Decodable {
        let windowId: String
        let startedAt: String
        let endsAt: String
        var end: Date? { AbideShared.parseLocalIso(endsAt) }
        func covers(_ date: Date) -> Bool {
            guard let s = AbideShared.parseLocalIso(startedAt), let e = end else { return false }
            return date >= s && date < e
        }
    }

    struct Window: Decodable {
        let id: String
        let name: String
        let weekdays: [Int] // 1 = Monday … 7 = Sunday
        let start: Int
        let end: Int
        let kind: String
        let tier: String
        let enabled: Bool
        let allowOnly: Bool?
        let scheduled: Bool?

        var duration: Int {
            let d = ((end - start) % 1440 + 1440) % 1440
            return d == 0 ? 1440 : d
        }

        /// Same rule as QuietWindow.isActiveAt in Dart.
        /// The schedule only; sessions are checked by Policy.isActive.
        func isActive(at date: Date, calendar: Calendar = .current) -> Bool {
            guard enabled, scheduled ?? true else { return false }
            let c = calendar.dateComponents([.weekday, .hour, .minute], from: date)
            let minute = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            // Calendar: Sunday = 1 … Saturday = 7 → Dart: Monday = 1 … Sunday = 7
            let today = c.weekday == 1 ? 7 : (c.weekday ?? 2) - 1
            let yesterday = today == 1 ? 7 : today - 1
            if weekdays.contains(today) {
                let offset = minute - start
                if offset >= 0 && offset < duration { return true }
            }
            if weekdays.contains(yesterday) {
                if minute + 1440 - start < duration { return true }
            }
            return false
        }

        var tierRank: Int { ["gentle": 0, "firm": 1, "withFriend": 2][tier] ?? 0 }
    }

    struct Pass: Decodable {
        let appId: String // a token key (see tokenKey) on iOS
        let expiresAt: String
        var expiry: Date? { AbideShared.parseLocalIso(expiresAt) }
    }

    struct Widget: Decodable {
        let reference: String
        let text: String
        let timeline: [Entry]?

        struct Entry: Decodable {
            let at: String
            let reference: String
            let text: String
        }
    }

    static func payload() -> Payload? {
        guard let raw = defaults.string(forKey: syncKey), let data = raw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(Payload.self, from: data)
    }

    // MARK: Selections (Apple's opaque app/category tokens, per window)

    static func selection(for windowId: String) -> FamilyActivitySelection? {
        guard let data = defaults.data(forKey: selectionKey(windowId)) else { return nil }
        return try? JSONDecoder().decode(FamilyActivitySelection.self, from: data)
    }

    static func save(_ selection: FamilyActivitySelection, for windowId: String) {
        if let data = try? JSONEncoder().encode(selection) {
            defaults.set(data, forKey: selectionKey(windowId))
        }
    }

    static func allowed(for windowId: String) -> FamilyActivitySelection? {
        guard let data = defaults.data(forKey: allowedKey(windowId)) else { return nil }
        return try? JSONDecoder().decode(FamilyActivitySelection.self, from: data)
    }

    static func saveAllowed(_ selection: FamilyActivitySelection, for windowId: String) {
        if let data = try? JSONEncoder().encode(selection) {
            defaults.set(data, forKey: allowedKey(windowId))
        }
    }

    /// A stable string for an ApplicationToken, used as the Pause's appId.
    static func tokenKey(_ token: ApplicationToken) -> String? {
        (try? JSONEncoder().encode(token))?.base64EncodedString()
    }

    static func token(fromKey key: String) -> ApplicationToken? {
        guard let data = Data(base64Encoded: key) else { return nil }
        return try? JSONDecoder().decode(ApplicationToken.self, from: data)
    }

    /// Dart's DateTime.toIso8601String() for a local time.
    static func parseLocalIso(_ s: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f.date(from: String(s.prefix(19)))
    }

    /// The passage to show right now (widget and shield).
    static func currentPassage(at now: Date = Date()) -> (reference: String, text: String)? {
        guard let w = payload()?.widget else { return nil }
        let current = (w.timeline ?? [])
            .compactMap { e in parseLocalIso(e.at).map { ($0, e) } }
            .filter { $0.0 <= now }
            .max { $0.0 < $1.0 }?.1
        if let e = current { return (e.reference, e.text) }
        return (w.reference, w.text)
    }
}

enum ShieldReconciler {
    /// Recompute every window's shield. [lookahead] covers callbacks that fire
    /// a few seconds before a boundary.
    static func reconcile(at date: Date = Date(), lookahead: TimeInterval = 0) {
        guard let payload = AbideShared.payload() else { return }
        let now = date.addingTimeInterval(lookahead)
        let passed: Set<ApplicationToken> = Set(payload.passes.compactMap { p in
            guard let exp = p.expiry, exp > date else { return nil }
            return AbideShared.token(fromKey: p.appId)
        })

        let known = Set(payload.policy.windows.map(\.id))
        for window in payload.policy.windows {
            let store = ManagedSettingsStore(named: .init("w.\(window.id)"))
            guard payload.policy.isActive(window, at: now) else {
                store.clearAllSettings()
                continue
            }
            let sel = AbideShared.selection(for: window.id) ?? FamilyActivitySelection()
            // Whitelist: never shielded by this window, nor are passed apps.
            let allowed = AbideShared.allowed(for: window.id)?.applicationTokens ?? []
            let exempt = allowed.union(passed)

            if window.allowOnly == true {
                // "Only allow the apps I choose": shield everything else.
                // (System apps like Phone are never shielded by iOS.)
                store.shield.applications = sel.applicationTokens.subtracting(exempt).nilIfEmpty
                store.shield.applicationCategories = .all(except: exempt)
                store.shield.webDomainCategories = .all()
                continue
            }
            if sel.applicationTokens.isEmpty && sel.categoryTokens.isEmpty && sel.webDomainTokens.isEmpty {
                store.clearAllSettings()
                continue
            }
            store.shield.applications = sel.applicationTokens.subtracting(exempt).nilIfEmpty
            store.shield.applicationCategories = sel.categoryTokens.isEmpty
                ? nil : .specific(sel.categoryTokens, except: exempt)
            store.shield.webDomains = sel.webDomainTokens.nilIfEmpty
            store.shield.webDomainCategories = sel.categoryTokens.isEmpty
                ? nil : .specific(sel.categoryTokens)
        }
        // Windows deleted in the app: clear their stores.
        for name in (AbideShared.defaults.stringArray(forKey: "abide.knownWindows") ?? []) where !known.contains(name) {
            ManagedSettingsStore(named: .init("w.\(name)")).clearAllSettings()
        }
        AbideShared.defaults.set(Array(known), forKey: "abide.knownWindows")
    }

    /// The strictest window in force now — used when the shield's "Pause"
    /// button needs to tell the app which window to show.
    static func strictestActiveWindow(at date: Date = Date()) -> AbideShared.Window? {
        guard let policy = AbideShared.payload()?.policy else { return nil }
        return policy.windows
            .filter { policy.isActive($0, at: date) }
            .max { $0.tierRank < $1.tierRank }
    }

    /// Schedule DeviceActivity wake-ups at every window boundary and pass
    /// expiry. The schedules are only alarms; `reconcile` decides.
    static func scheduleMonitoring() {
        guard let payload = AbideShared.payload() else { return }
        let center = DeviceActivityCenter()
        center.stopMonitoring()
        func hm(_ m: Int) -> DateComponents { DateComponents(hour: m / 60, minute: m % 60) }
        for w in payload.policy.windows where w.enabled {
            // Daily alarms at the window's edges. Overnight and full-day windows
            // are split at midnight so no interval has to wrap around it.
            // (DeviceActivity needs intervals of 15+ minutes; very short windows
            // still work via reconcile on the next wake, just less promptly.)
            var parts: [(DateComponents, DateComponents)] = []
            if w.duration == 1440 || w.start + w.duration > 1440 {
                parts.append((hm(w.start), hm(1439)))
                if w.duration != 1440 || w.start != 0 { parts.append((hm(0), hm(w.end))) }
            } else {
                parts.append((hm(w.start), hm(w.end)))
            }
            for (i, part) in parts.enumerated() {
                let schedule = DeviceActivitySchedule(intervalStart: part.0, intervalEnd: part.1, repeats: true)
                try? center.startMonitoring(DeviceActivityName("w.\(w.id).\(i)"), during: schedule)
            }
        }
        let cal = Calendar.current
        // Lift a hand-started window's shields when its session ends.
        for (i, session) in (payload.policy.sessions ?? []).enumerated() {
            guard let end = session.end, end > Date() else { continue }
            let schedule = DeviceActivitySchedule(
                intervalStart: cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: end.addingTimeInterval(-15 * 60)),
                intervalEnd: cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: end),
                repeats: false)
            try? center.startMonitoring(DeviceActivityName("s.\(i)"), during: schedule)
        }
        // Re-shield when each pass runs out. DeviceActivity needs intervals of
        // at least 15 minutes, so the interval *ends* at expiry.
        for (i, p) in payload.passes.enumerated() {
            guard let exp = p.expiry, exp > Date() else { continue }
            let startDate = exp.addingTimeInterval(-15 * 60)
            let schedule = DeviceActivitySchedule(
                intervalStart: cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: startDate),
                intervalEnd: cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: exp),
                repeats: false)
            try? center.startMonitoring(DeviceActivityName("p.\(i)"), during: schedule)
        }
    }
}

private extension Set {
    var nilIfEmpty: Set? { isEmpty ? nil : self }
}
