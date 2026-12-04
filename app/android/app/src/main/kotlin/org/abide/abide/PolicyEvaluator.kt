package org.abide.abide

import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Locale

/**
 * Kotlin mirror of `RuleEngine.decide` in packages/abide_core. The Dart app
 * owns the rules; this copy runs inside the accessibility service, which must
 * decide instantly even when the Flutter engine isn't running.
 *
 * Both are checked against packages/abide_core/test/vectors/policy_vectors.json.
 * Same rules: emergency first, fail open on any error, strictest tier wins.
 */
object PolicyEvaluator {

    enum class Category { essential, messaging, social, browser, news, games, video, shopping, other }

    enum class Tier { gentle, firm, withFriend }

    data class Window(
        val id: String,
        val weekdays: Set<Int>, // 1 = Monday … 7 = Sunday, like Dart's DateTime.weekday
        val start: Int,
        val end: Int,
        val blocked: Set<Category>,
        val tier: Tier,
        val enabled: Boolean,
        val allowedApps: Set<String> = emptySet(),
        val blockedApps: Set<String> = emptySet(),
        val allowOnly: Boolean = false,
        val scheduled: Boolean = true,
        val holdNotifications: Boolean = true,
        val peeks: Int = 3,
        val peopleOnlyMessaging: Boolean = true,
    ) {
        /** Same as QuietWindow.holdsNotificationsFrom in Dart. */
        fun holdsNotificationsFrom(appId: String, category: Category): Boolean {
            if (!holdNotifications || category == Category.essential) return false
            if (appId in blockedApps) return true
            if (appId in allowedApps) return false
            if (allowOnly || category in blocked) return true
            return category == Category.messaging && peopleOnlyMessaging
        }

        /** End (epoch ms) of the scheduled occurrence in force, or null. */
        fun scheduledEndMs(now: LocalNow): Long? {
            if (!isActive(now)) return null
            val offset = if (now.weekday in weekdays && now.minuteOfDay - start in 0 until duration) {
                now.minuteOfDay - start
            } else {
                now.minuteOfDay + MINUTES_PER_DAY - start
            }
            // Wall-clock: start of this occurrence + duration, via Calendar so
            // DST days keep the right local end time.
            val c = java.util.Calendar.getInstance().apply {
                timeInMillis = now.epochMs
                set(java.util.Calendar.SECOND, 0)
                set(java.util.Calendar.MILLISECOND, 0)
                add(java.util.Calendar.MINUTE, -offset)
                add(java.util.Calendar.MINUTE, duration)
            }
            return c.timeInMillis
        }

        /** Same order as QuietWindow.blocksApp in Dart. */
        fun blocksApp(appId: String, category: Category): Boolean {
            if (category == Category.essential) return false
            if (appId in blockedApps) return true
            if (appId in allowedApps) return false
            return allowOnly || category in blocked
        }

        val duration: Int
            get() {
                val d = Math.floorMod(end - start, MINUTES_PER_DAY)
                return if (d == 0) MINUTES_PER_DAY else d
            }

        /** Whether the schedule (not a session) is in force. */
        fun isActive(now: LocalNow): Boolean {
            if (!enabled || !scheduled) return false
            val today = now.weekday
            val yesterday = if (today == 1) 7 else today - 1
            if (today in weekdays) {
                val offset = now.minuteOfDay - start
                if (offset in 0 until duration) return true
            }
            if (yesterday in weekdays) {
                val offset = now.minuteOfDay + MINUTES_PER_DAY - start
                if (offset < duration) return true
            }
            return false
        }
    }

    data class Pass(val appId: String, val expiresAtMs: Long)

    /** A window started by hand ("Begin work"). */
    data class Session(val windowId: String, val startedAtMs: Long, val endsAtMs: Long) {
        fun covers(nowMs: Long) = nowMs in startedAtMs until endsAtMs
    }

    data class Policy(
        val windows: List<Window>,
        val alwaysAllowed: Set<String>,
        val categoryOverrides: Map<String, Category>,
        val selfAppId: String,
        val sessions: List<Session> = emptyList(),
    ) {
        fun isActive(w: Window, now: LocalNow): Boolean =
            w.isActive(now) || (w.enabled && sessions.any { it.windowId == w.id && it.covers(now.epochMs) })

        /** Same as RuleEngine.activeUntil: the later of schedule and session. */
        fun activeUntilMs(w: Window, now: LocalNow): Long? {
            val scheduled = w.scheduledEndMs(now)
            val session = if (w.enabled) sessions.filter { it.windowId == w.id && it.covers(now.epochMs) }
                .maxOfOrNull { it.endsAtMs } else null
            return listOfNotNull(scheduled, session).maxOrNull()
        }
    }

    data class Person(val name: String, val phone: String)

    enum class NotificationDecision { deliver, hold, breakThrough }

    data class NotificationVerdict(
        val decision: NotificationDecision,
        val windowId: String? = null,
        val holdUntilMs: Long? = null,
    )

    private fun normName(s: String) = s.trim().lowercase().replace(Regex("\\s+"), " ")
    private fun normPhone(s: String): String {
        val d = s.filter { it.isDigit() }
        return if (d.length > 10) d.takeLast(10) else d
    }

    /** Same as PeopleMatcher in Dart. */
    fun matchesPerson(people: List<Person>, senderName: String, senderPhone: String): Boolean {
        val name = normName(senderName)
        val phone = normPhone(senderPhone)
        return people.any { p ->
            (name.isNotEmpty() && normName(p.name) == name) ||
                (phone.length >= 7 && normPhone(p.phone).let { it.length >= 7 && it == phone })
        }
    }

    /** Same as RuleEngine.notificationDecision in Dart. */
    fun notificationDecision(
        app: App,
        policy: Policy?,
        now: LocalNow,
        passes: List<Pass>,
        people: List<Person>,
        senderName: String = "",
        senderPhone: String = "",
        focusUntilMs: Long? = null,
    ): NotificationVerdict {
        val deliver = NotificationVerdict(NotificationDecision.deliver)
        if (app.isEmergency) return deliver
        return try {
            policy!!
            // Praying or reading in Abide: everything waits except People.
            if (focusUntilMs != null && now.epochMs < focusUntilMs && app.id != policy.selfAppId) {
                if ((senderName.isNotEmpty() || senderPhone.isNotEmpty()) && matchesPerson(people, senderName, senderPhone)) {
                    return NotificationVerdict(NotificationDecision.breakThrough)
                }
                val windowRelease = releaseMs(app, policy, now)
                return NotificationVerdict(
                    NotificationDecision.hold, null,
                    if (windowRelease != null && windowRelease > focusUntilMs) windowRelease else focusUntilMs,
                )
            }
            if (app.category == Category.essential || app.id == policy.selfAppId) return deliver
            val category = policy.categoryOverrides[app.id] ?: app.category
            if (category == Category.essential || app.id in policy.alwaysAllowed) return deliver
            if (passes.any { it.appId == app.id && now.epochMs < it.expiresAtMs }) return deliver
            val holding = policy.windows.filter { policy.isActive(it, now) && it.holdsNotificationsFrom(app.id, category) }
            if (holding.isEmpty()) return deliver
            if ((senderName.isNotEmpty() || senderPhone.isNotEmpty()) && matchesPerson(people, senderName, senderPhone)) {
                return NotificationVerdict(NotificationDecision.breakThrough)
            }
            val w = holding.sortedByDescending { it.tier.ordinal }.first()
            NotificationVerdict(NotificationDecision.hold, w.id, releaseMs(app, policy, now))
        } catch (e: Exception) {
            deliver // fail open
        }
    }

    private fun releaseMs(app: App, policy: Policy, now: LocalNow): Long? {
        val category = policy.categoryOverrides[app.id] ?: app.category
        fun endAt(t: LocalNow): Long? = policy.windows
            .filter { policy.isActive(it, t) && it.holdsNotificationsFrom(app.id, category) }
            .mapNotNull { policy.activeUntilMs(it, t) }
            .maxOrNull()
        var until = endAt(now)
        var i = 0
        while (until != null && i < 14) {
            val next = endAt(localNowAt(until)) ?: break
            if (next <= until) break
            until = next
            i++
        }
        return until
    }

    /** Whether any window holding notifications is in force (Abide's quiet mode). */
    fun anyHolding(policy: Policy?, now: LocalNow): Boolean =
        policy?.windows?.any { it.holdNotifications && policy.isActive(it, now) } ?: false

    /** Local wall-clock fields for an instant. */
    fun localNowAt(epochMs: Long): LocalNow {
        val c = java.util.Calendar.getInstance().apply { timeInMillis = epochMs }
        val dow = c.get(java.util.Calendar.DAY_OF_WEEK)
        return LocalNow(
            weekday = if (dow == java.util.Calendar.SUNDAY) 7 else dow - 1,
            minuteOfDay = c.get(java.util.Calendar.HOUR_OF_DAY) * 60 + c.get(java.util.Calendar.MINUTE),
            epochMs = epochMs,
        )
    }

    /** Wall-clock fields in the device's local time zone, plus epoch millis. */
    data class LocalNow(val weekday: Int, val minuteOfDay: Int, val epochMs: Long)

    data class App(val id: String, val category: Category, val isEmergency: Boolean)

    data class Decision(val allowed: Boolean, val reason: String, val windowId: String? = null)

    private const val MINUTES_PER_DAY = 24 * 60

    fun decide(app: App, policy: Policy?, now: LocalNow, passes: List<Pass>): Decision {
        if (app.isEmergency) return Decision(true, "emergency")
        return try {
            policy!!
            if (app.id == policy.selfAppId) return Decision(true, "selfApp")
            if (app.category == Category.essential) return Decision(true, "essential")
            val category = policy.categoryOverrides[app.id] ?: app.category
            if (category == Category.essential) return Decision(true, "essential")
            if (app.id in policy.alwaysAllowed) return Decision(true, "alwaysAllowed")

            val active = policy.windows.filter { policy.isActive(it, now) }
            if (active.isEmpty()) return Decision(true, "noActiveWindow")
            val pausing = active.filter { it.blocksApp(app.id, category) }
            if (pausing.isEmpty()) return Decision(true, "categoryNotBlocked")
            if (passes.any { it.appId == app.id && now.epochMs < it.expiresAtMs }) {
                return Decision(true, "pass")
            }
            // Stable sort: first-listed window wins among equal tiers, as in Dart.
            val strictest = pausing.sortedByDescending { it.tier.ordinal }.first()
            Decision(false, "pausedByWindow", strictest.id)
        } catch (e: Exception) {
            Decision(true, "engineError")
        }
    }

    /** Dart's DateTime.toIso8601String() for local times, with 0–6 fractional digits. */
    fun parseLocalIso(s: String): Long? {
        val m = Regex("""^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})(?:\.(\d{1,6}))?$""").find(s) ?: return null
        val base = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", Locale.US).parse(m.groupValues[1])?.time ?: return null
        val frac = m.groupValues[2].padEnd(3, '0').take(3).toLong()
        return base + frac
    }

    fun parsePolicy(json: JSONObject): Policy {
        val windows = json.getJSONArray("windows").let { arr ->
            (0 until arr.length()).map { i ->
                val w = arr.getJSONObject(i)
                Window(
                    id = w.getString("id"),
                    weekdays = w.getJSONArray("weekdays").let { d -> (0 until d.length()).map { d.getInt(it) }.toSet() },
                    start = w.getInt("start"),
                    end = w.getInt("end"),
                    blocked = w.getJSONArray("blocked").let { b ->
                        (0 until b.length()).map { Category.valueOf(b.getString(it)) }.toSet()
                    },
                    tier = Tier.valueOf(w.optString("tier", "gentle")),
                    enabled = w.optBoolean("enabled", true),
                    allowedApps = strings(w.optJSONArray("allowedApps")),
                    blockedApps = strings(w.optJSONArray("blockedApps")),
                    allowOnly = w.optBoolean("allowOnly", false),
                    scheduled = w.optBoolean("scheduled", true),
                    holdNotifications = w.optBoolean("holdNotifications", true),
                    peeks = w.optInt("peeks", 3),
                    peopleOnlyMessaging = w.optBoolean("peopleOnlyMessaging", true),
                )
            }
        }
        val allowed = json.optJSONArray("alwaysAllowed")?.let { a ->
            (0 until a.length()).map { a.getString(it) }.toSet()
        } ?: emptySet()
        val overrides = mutableMapOf<String, Category>()
        json.optJSONObject("categoryOverrides")?.let { o ->
            o.keys().forEach { k -> overrides[k] = Category.valueOf(o.getString(k)) }
        }
        val sessions = json.optJSONArray("sessions")?.let { a ->
            (0 until a.length()).mapNotNull { i ->
                val o = a.getJSONObject(i)
                val start = parseLocalIso(o.getString("startedAt"))
                val end = parseLocalIso(o.getString("endsAt"))
                if (start == null || end == null) null else Session(o.getString("windowId"), start, end)
            }
        } ?: emptyList()
        return Policy(windows, allowed, overrides, json.optString("selfAppId", "org.abide.abide"), sessions)
    }

    fun parsePeople(a: org.json.JSONArray?): List<Person> =
        if (a == null) emptyList() else (0 until a.length()).map {
            val o = a.getJSONObject(it)
            Person(o.optString("name"), o.optString("phone"))
        }

    private fun strings(a: org.json.JSONArray?): Set<String> =
        if (a == null) emptySet() else (0 until a.length()).map { a.getString(it) }.toSet()
}
