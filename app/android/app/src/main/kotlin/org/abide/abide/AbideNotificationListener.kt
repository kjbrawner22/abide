package org.abide.abide

import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.Parcelable
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONObject

/**
 * Holds notifications from paused apps during quiet windows, and everything
 * but People while praying or reading in Abide.
 *
 * - Hold: snoozed until the window (or chain of windows) ends; Android brings
 *   it back by itself. Abide keeps only its key and when it's due back —
 *   never its content.
 * - Deliver / break through: left alone (silent under Abide's quiet mode),
 *   plus one gentle relay alert so allowed apps and People still reach you.
 * - Early end: when a window, work session or prayer screen ends sooner than
 *   planned, [reconcile] re-snoozes each held notification for a second so it
 *   comes straight back (quiet mode stays on briefly, so it returns silently).
 *   Snoozes are also capped at 10 minutes as a backstop.
 *
 * Also keeps [QuietMode] in step with the windows every 30 seconds.
 */
class AbideNotificationListener : NotificationListenerService() {

    private val handler = Handler(Looper.getMainLooper())
    private lateinit var store: PolicyStore
    private lateinit var catalog: AppCatalog
    private val entries = mutableMapOf<String, AppCatalog.Entry?>()
    private val relayedKeys = mutableSetOf<String>()

    private val tick = object : Runnable {
        override fun run() {
            reconcile() // e.g. a prayer screen's focus lapsed because Abide was closed
            QuietMode.apply(this@AbideNotificationListener)
            handler.postDelayed(this, TICK_MS)
        }
    }

    override fun onListenerConnected() {
        instance = this
        store = PolicyStore(this)
        catalog = AppCatalog(this)
        handler.post(tick)
    }

    override fun onListenerDisconnected() {
        handler.removeCallbacks(tick)
        if (instance === this) instance = null
    }

    override fun onNotificationPosted(sbn: StatusBarNotification, rankingMap: RankingMap) {
        try {
            handle(sbn, rankingMap)
        } catch (e: Exception) {
            // Never let a rule error swallow someone's notification.
        }
    }

    /** Notifications Abide never holds. */
    private fun exempt(sbn: StatusBarNotification): Boolean {
        if (sbn.packageName == packageName) return true
        // The phone itself: security, storage, update and setup notices.
        if (sbn.packageName in SYSTEM_PACKAGES) return true
        val n = sbn.notification
        // Music, navigation, calls and downloads.
        if (n.flags and (Notification.FLAG_ONGOING_EVENT or Notification.FLAG_FOREGROUND_SERVICE) != 0) return true
        if (n.category == Notification.CATEGORY_CALL || n.category == Notification.CATEGORY_ALARM) return true
        // Never snooze a group summary: that snoozes the whole group, including
        // messages that should break through. Android hides empty summaries.
        return n.flags and Notification.FLAG_GROUP_SUMMARY != 0
    }

    /** The shared rule, plus People matching on every sender the notification names. */
    private fun verdictFor(sbn: StatusBarNotification, now: PolicyEvaluator.LocalNow): Pair<PolicyEvaluator.NotificationVerdict, AppCatalog.Entry>? {
        val entry = entries.getOrPut(sbn.packageName) { catalog.entry(sbn.packageName) } ?: return null
        val (names, phones) = senders(sbn.notification)
        val people = store.people()
        val app = PolicyEvaluator.App(entry.id, entry.category, entry.isEmergency)
        val focusUntil = store.focusUntilMs().takeIf { it > now.epochMs }
        var verdict = PolicyEvaluator.notificationDecision(
            app, store.policy(), now, store.passes(), people, focusUntilMs = focusUntil)
        if (verdict.decision == PolicyEvaluator.NotificationDecision.hold &&
            (names.any { PolicyEvaluator.matchesPerson(people, it, "") } ||
                phones.any { PolicyEvaluator.matchesPerson(people, "", it) })
        ) {
            verdict = PolicyEvaluator.NotificationVerdict(PolicyEvaluator.NotificationDecision.breakThrough)
        }
        return verdict to entry
    }

    private fun handle(sbn: StatusBarNotification, rankingMap: RankingMap) {
        if (exempt(sbn)) return
        // Cleared from a peek: it comes back once (see clear()) and is taken
        // away here. A newer notification under the same key still comes:
        // Android gives a returning one a new postTime, but its `when` stays.
        val clearedAt = cleared(this)[sbn.key]
        if (clearedAt != null) {
            cleared(this).remove(sbn.key)
            saveHeld()
            val sameOne = System.currentTimeMillis() - clearedAt < CLEARED_RETURN_MS ||
                sbn.notification.`when` in 1..clearedAt
            if (sameOne) {
                cancelNotification(sbn.key)
                return
            }
        }
        val returning = held(this).remove(sbn.key) != null
        if (returning) saveHeld()

        val now = PolicyStore.now()
        val (verdict, entry) = verdictFor(sbn, now) ?: return
        if (verdict.decision == PolicyEvaluator.NotificationDecision.hold) {
            hold(sbn.key, verdict.holdUntilMs ?: return, now.epochMs)
        } else if (!returning) {
            relay(sbn, rankingMap, entry.label, senders(sbn.notification).first.lastOrNull())
        }
    }

    /** Snooze until [untilMs], in chunks of at most 10 minutes (re-checked on return). */
    private fun hold(key: String, untilMs: Long, nowMs: Long) {
        val ms = (untilMs - nowMs).coerceIn(1_000L, CHUNK_MS)
        snoozeNotification(key, ms)
        held(this)[key] = nowMs + ms
        saveHeld()
    }

    /**
     * Re-check everything Abide is holding against the rules as they are now.
     * Anything no longer held (a window or session ended early, a prayer
     * screen closed, someone added to People) comes back within a second;
     * anything now due back sooner is re-snoozed to the new time.
     */
    fun reconcile() {
        val map = held(this)
        if (map.isEmpty()) return
        val snoozed = try {
            snoozedNotifications.orEmpty().associateBy { it.key }
        } catch (e: Exception) {
            return
        }
        map.keys.retainAll(snoozed.keys) // dismissed by their app while held
        val now = PolicyStore.now()
        for ((key, dueBack) in map.toMap()) {
            val sbn = snoozed[key] ?: continue
            val verdict = try {
                verdictFor(sbn, now)?.first
            } catch (e: Exception) {
                null
            }
            val stillHeld = verdict?.decision == PolicyEvaluator.NotificationDecision.hold
            val until = verdict?.holdUntilMs
            when {
                !stillHeld -> release(key, now.epochMs)
                until != null && until < dueBack - SLACK_MS -> hold(key, until, now.epochMs)
            }
        }
        saveHeld()
    }

    /** Bring a held notification back now (re-snoozing it for a second). */
    private fun release(key: String, nowMs: Long) {
        snoozeNotification(key, RELEASE_MS)
        held(this)[key] = nowMs + RELEASE_MS
    }

    /** One gentle alert for something Abide lets through while the phone is quiet. */
    private fun relay(sbn: StatusBarNotification, rankingMap: RankingMap, appLabel: String, sender: String?) {
        if (!QuietMode.isOn(this)) return
        val n = sbn.notification
        val ranking = Ranking()
        if (rankingMap.getRanking(sbn.key, ranking) && ranking.importance < NotificationManager.IMPORTANCE_DEFAULT) return
        if (n.flags and Notification.FLAG_ONLY_ALERT_ONCE != 0 && sbn.key in relayedKeys) return
        relayedKeys.add(sbn.key)

        val extras = n.extras
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty()
        val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString().orEmpty()
        QuietMode.ensureRelayChannel(this)
        val relay = Notification.Builder(this, QuietMode.RELAY_CHANNEL)
            .setSmallIcon(R.mipmap.ic_launcher_foreground)
            .setContentTitle(listOfNotNull(sender ?: title.ifEmpty { null }, appLabel).distinct().joinToString(" · "))
            .setContentText(text)
            .setCategory(Notification.CATEGORY_MESSAGE)
            .setAutoCancel(true)
            .setTimeoutAfter(RELAY_TIMEOUT_MS) // the original stays in the shade
            .apply { n.contentIntent?.let { setContentIntent(it) } }
            .build()
        getSystemService(NotificationManager::class.java).notify(sbn.key.hashCode(), relay)
    }

    /** Clear held notifications for good: they don't come back when the hold ends. */
    private fun clear(keys: Collection<String>): Int {
        val map = held(this)
        val now = System.currentTimeMillis()
        var n = 0
        for (key in keys) {
            if (map.remove(key) == null) continue
            cleared(this)[key] = now
            // Android keeps a snoozed notification even when it's cancelled,
            // so bring it back in a second (quiet mode still on) and cancel it
            // as it arrives — see handle().
            snoozeNotification(key, RELEASE_MS)
            cancelNotification(key)
            n++
        }
        saveHeld()
        if (n > 0) {
            QuietMode.setLastReturn(this, maxOf(map.values.maxOrNull() ?: 0L, now + RELEASE_MS))
        }
        return n
    }

    /** Persist what's held, and tell quiet mode when the last one is due back. */
    private fun saveHeld() {
        val json = JSONObject()
        for ((k, v) in held(this)) json.put(k, v)
        val now = System.currentTimeMillis()
        cleared(this).values.removeAll { it < now - CLEARED_KEEP_MS }
        val clearedJson = JSONObject()
        for ((k, v) in cleared(this)) clearedJson.put(k, v)
        QuietMode.setLastReturn(this, held(this).values.maxOrNull() ?: 0L)
        getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString(KEY_HELD, json.toString())
            .putString(KEY_CLEARED, clearedJson.toString())
            .apply()
    }

    companion object {
        private const val TICK_MS = 30_000L
        private val SYSTEM_PACKAGES = setOf("android", "com.android.systemui")
        private const val CHUNK_MS = 10 * 60_000L
        private const val RELEASE_MS = 1_000L
        private const val SLACK_MS = 5_000L
        private const val RELAY_TIMEOUT_MS = 10_000L
        private const val PREFS = "abide_held"
        private const val KEY_HELD = "heldDueBack"
        private const val KEY_CLEARED = "clearedAt"
        private const val CLEARED_KEEP_MS = 24 * 60 * 60_000L
        private const val CLEARED_RETURN_MS = 60_000L

        @Volatile
        var instance: AbideNotificationListener? = null
            private set

        private var heldMap: MutableMap<String, Long>? = null
        private var clearedMap: MutableMap<String, Long>? = null

        /** Keys Abide snoozed → when each is due back. Returning ones must not alert again. */
        private fun held(context: Context): MutableMap<String, Long> =
            heldMap ?: loadMap(context, KEY_HELD).also { heldMap = it }

        /** Keys cleared from a peek → when. Kept a day, in case Android re-posts one. */
        private fun cleared(context: Context): MutableMap<String, Long> =
            clearedMap ?: loadMap(context, KEY_CLEARED).also { clearedMap = it }

        private fun loadMap(context: Context, key: String): MutableMap<String, Long> {
            val map = mutableMapOf<String, Long>()
            try {
                val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(key, null)
                if (raw != null) {
                    val o = JSONObject(raw)
                    o.keys().forEach { map[it] = o.getLong(it) }
                }
            } catch (e: Exception) {
                // start empty
            }
            return map
        }

        /** Clear held notifications so they don't come back. Returns how many. */
        fun clearHeld(keys: List<String>): Int {
            val l = instance ?: return 0
            return l.clear(keys)
        }

        /** Re-check held notifications now (called when rules or focus change). */
        fun requestReconcile() {
            val l = instance ?: return
            l.handler.post {
                try {
                    l.reconcile()
                    QuietMode.apply(l)
                } catch (e: Exception) {
                    // the 10-minute backstop still applies
                }
            }
        }

        /** Held notifications, read live for a peek. Nothing is stored. */
        fun held(): List<Map<String, Any?>> {
            val l = instance ?: return emptyList()
            val catalog = AppCatalog(l)
            val keys = held(l).keys
            return l.snoozedNotifications.orEmpty()
                .filter { it.key in keys }
                .sortedByDescending { it.postTime }
                .map { sbn ->
                    val e = sbn.notification.extras
                    val entry = catalog.entry(sbn.packageName)
                    mapOf(
                        "key" to sbn.key,
                        "appId" to sbn.packageName,
                        "label" to (entry?.label ?: sbn.packageName),
                        "category" to (entry?.category?.name ?: "other"),
                        "title" to e.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty(),
                        "text" to e.getCharSequence(Notification.EXTRA_TEXT)?.toString().orEmpty(),
                        "postTime" to sbn.postTime,
                    )
                }
        }

        /** Open what a held notification points to (after the Pause, if any). */
        fun open(key: String): Boolean {
            val l = instance ?: return false
            val sbn = l.snoozedNotifications.orEmpty().firstOrNull { it.key == key } ?: return false
            val intent = sbn.notification.contentIntent ?: return false
            return try {
                intent.send()
                true
            } catch (e: PendingIntent.CanceledException) {
                false
            }
        }

        /** Sender names and phone numbers from a messaging notification. */
        fun senders(n: Notification): Pair<List<String>, List<String>> {
            val names = mutableListOf<String>()
            val phones = mutableListOf<String>()
            val extras = n.extras
            @Suppress("DEPRECATION")
            val messages: Array<Parcelable>? = extras.getParcelableArray(Notification.EXTRA_MESSAGES)
            messages?.lastOrNull()?.let { m ->
                val b = m as? Bundle ?: return@let
                b.getCharSequence("sender")?.toString()?.let(names::add)
                @Suppress("DEPRECATION")
                (b.get("sender_person") as? android.app.Person)?.let { p ->
                    p.name?.toString()?.let(names::add)
                    p.uri?.takeIf { it.startsWith("tel:") }?.let { phones.add(it.removePrefix("tel:")) }
                }
            }
            @Suppress("DEPRECATION")
            extras.getParcelableArrayList<android.app.Person>(Notification.EXTRA_PEOPLE_LIST)?.forEach { p ->
                p.uri?.takeIf { it.startsWith("tel:") }?.let { phones.add(it.removePrefix("tel:")) }
            }
            // SMS-style apps put the contact's name in the title.
            extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.let { t ->
                names.add(t)
                t.substringAfter(": ", "").takeIf { it.isNotEmpty() }?.let(names::add) // "Family: Mom"
            }
            return names.distinct() to phones.distinct()
        }
    }
}
