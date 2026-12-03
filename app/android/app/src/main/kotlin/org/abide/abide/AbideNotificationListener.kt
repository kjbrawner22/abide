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

/**
 * Holds notifications from paused apps during quiet windows.
 *
 * - Hold: snoozed until the window (or chain of windows) ends; Android brings
 *   it back by itself. Abide keeps only its key, never its content.
 * - Deliver / break through: left alone (silent under Abide's quiet mode),
 *   plus one gentle relay alert so allowed apps and People still reach you.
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

    private fun handle(sbn: StatusBarNotification, rankingMap: RankingMap) {
        if (sbn.packageName == packageName) return
        val n = sbn.notification
        // Music, navigation, calls and downloads: never hold.
        if (n.flags and (Notification.FLAG_ONGOING_EVENT or Notification.FLAG_FOREGROUND_SERVICE) != 0) return
        if (n.category == Notification.CATEGORY_CALL || n.category == Notification.CATEGORY_ALARM) return
        // Never snooze a group summary: that snoozes the whole group, including
        // messages that should break through. Android hides empty summaries.
        if (n.flags and Notification.FLAG_GROUP_SUMMARY != 0) return

        val returning = releasedKeys(this).remove(sbn.key)
        if (returning) saveReleased()

        val entry = entries.getOrPut(sbn.packageName) { catalog.entry(sbn.packageName) } ?: return
        val (names, phones) = senders(n)
        val now = PolicyStore.now()
        val people = store.people()
        val app = PolicyEvaluator.App(entry.id, entry.category, entry.isEmergency)
        // Break through if any sender candidate matches someone on the People list.
        var verdict = PolicyEvaluator.notificationDecision(app, store.policy(), now, store.passes(), people)
        if (verdict.decision == PolicyEvaluator.NotificationDecision.hold &&
            (names.any { PolicyEvaluator.matchesPerson(people, it, "") } ||
                phones.any { PolicyEvaluator.matchesPerson(people, "", it) })
        ) {
            verdict = PolicyEvaluator.NotificationVerdict(PolicyEvaluator.NotificationDecision.breakThrough)
        }

        when (verdict.decision) {
            PolicyEvaluator.NotificationDecision.hold -> {
                val until = verdict.holdUntilMs ?: return
                // Snooze in chunks and re-check on return, so ending a window
                // early (or editing it) releases held notifications soon.
                val ms = (until - now.epochMs).coerceIn(1_000L, CHUNK_MS)
                snoozeNotification(sbn.key, ms)
                releasedKeys(this).add(sbn.key)
                saveReleased()
                QuietMode.noteReturnAt(this, now.epochMs + ms)
            }
            else -> if (!returning) relay(sbn, rankingMap, entry.label, names.lastOrNull())
        }
    }

    /** One gentle alert for something Abide lets through while the phone is quiet. */
    private fun relay(sbn: StatusBarNotification, rankingMap: RankingMap, appLabel: String, sender: String?) {
        if (!QuietMode.isOn(this)) return
        val n = sbn.notification
        if (n.flags and Notification.FLAG_GROUP_SUMMARY != 0) return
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

    companion object {
        private const val TICK_MS = 30_000L
        private const val CHUNK_MS = 10 * 60_000L
        private const val RELAY_TIMEOUT_MS = 10_000L
        private const val PREFS = "abide_held"
        private const val KEY_RELEASED = "released"

        @Volatile
        var instance: AbideNotificationListener? = null
            private set

        private var released: MutableSet<String>? = null

        /** Keys Abide snoozed; when they come back they must not alert again. */
        private fun releasedKeys(context: Context): MutableSet<String> =
            released ?: context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .getStringSet(KEY_RELEASED, emptySet())!!.toMutableSet().also { released = it }

        /** Held notifications, read live for a peek. Nothing is stored. */
        fun held(): List<Map<String, Any?>> {
            val l = instance ?: return emptyList()
            val catalog = AppCatalog(l)
            return l.snoozedNotifications.orEmpty()
                .filter { it.key in releasedKeys(l) }
                .also { if (releasedKeys(l).size > 500) releasedKeys(l).retainAll(it.map { s -> s.key }.toSet()) }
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

    private fun saveReleased() {
        getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putStringSet(KEY_RELEASED, releasedKeys(this).toSet()).apply()
    }
}
