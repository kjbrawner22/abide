package org.abide.abide

import android.app.AutomaticZenRule
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.net.Uri
import android.os.Build
import android.service.notification.Condition
import android.service.notification.ZenPolicy

/**
 * Abide's Do Not Disturb mode. While a window that holds notifications is in
 * force, the phone is silent except for calls (anyone, so emergencies always
 * ring) and alarms. Apps Abide allows are announced by one gentle alert on
 * [RELAY_CHANNEL], which is allowed through.
 *
 * Android 10+: an AutomaticZenRule ("Abide"), visible in system settings and
 * Quick Settings as its own mode. Older: the global DND filter, restored when
 * the window ends (only if Abide was the one that turned it on).
 */
object QuietMode {
    const val RELAY_CHANNEL = "abide_relay"
    private const val PREFS = "abide_quiet"
    private const val KEY_RULE_ID = "ruleId"
    private const val KEY_LEGACY_ON = "legacyOn"
    private const val KEY_LAST_RETURN = "lastReturn"
    private val CONDITION: Uri = Uri.parse("condition://org.abide.abide/quiet")

    /** Keep quiet this long after the last holding window ends, so held
     *  notifications coming back from snooze return silently. */
    const val SETTLE_MS = 90_000L

    fun hasAccess(context: Context): Boolean = nm(context).isNotificationPolicyAccessGranted

    fun ensureRelayChannel(context: Context) {
        val nm = nm(context)
        if (nm.getNotificationChannel(RELAY_CHANNEL) != null) return
        val ch = NotificationChannel(RELAY_CHANNEL, "Messages that reach you", NotificationManager.IMPORTANCE_HIGH).apply {
            description = "During quiet windows, one gentle alert for apps and people you allow."
            setBypassDnd(true)
            setShowBadge(false)
        }
        nm.createNotificationChannel(ch)
    }

    /** Turn the mode on or off to match the synced rules at this moment. */
    fun apply(context: Context) {
        val store = PolicyStore(context)
        val policy = store.policy()
        val now = System.currentTimeMillis()
        val lastReturn = prefs(context).getLong(KEY_LAST_RETURN, 0L)
        val want = PolicyEvaluator.anyHolding(policy, PolicyEvaluator.localNowAt(now)) ||
            PolicyEvaluator.anyHolding(policy, PolicyEvaluator.localNowAt(now - SETTLE_MS)) ||
            now < lastReturn + SETTLE_MS || // held notifications still on their way back
            now < store.focusUntilMs() // praying or reading in Abide
        set(context, want)
    }

    /** The last held notification is due back at [atMs] (0 = none held);
     *  stay quiet until then, so they all return silently. */
    fun setLastReturn(context: Context, atMs: Long) {
        prefs(context).edit().putLong(KEY_LAST_RETURN, atMs).apply()
    }

    fun isOn(context: Context): Boolean {
        val nm = nm(context)
        return nm.currentInterruptionFilter != NotificationManager.INTERRUPTION_FILTER_ALL &&
            (prefs(context).getString(KEY_RULE_ID, null) != null || prefs(context).getBoolean(KEY_LEGACY_ON, false))
    }

    /** Last state Abide set, so the 30-second check only calls into the
     *  system when something changes. Reset when the process restarts. */
    @Volatile
    private var lastSet: Boolean? = null

    private fun set(context: Context, on: Boolean) {
        if (!hasAccess(context)) {
            lastSet = null
            return
        }
        if (lastSet == on) return
        lastSet = on
        ensureRelayChannel(context)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val id = ruleId(context) ?: return
            val state = if (on) Condition.STATE_TRUE else Condition.STATE_FALSE
            nm(context).setAutomaticZenRuleState(id, Condition(CONDITION, "Abide", state))
        } else {
            legacySet(context, on)
        }
    }

    private fun ruleId(context: Context): String? {
        val nm = nm(context)
        val p = prefs(context)
        p.getString(KEY_RULE_ID, null)?.let { id -> if (nm.getAutomaticZenRule(id) != null) return id }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null
        val policy = ZenPolicy.Builder()
            .allowCalls(ZenPolicy.PEOPLE_TYPE_ANYONE)
            .allowRepeatCallers(true)
            .allowAlarms(true)
            .allowMedia(true)
            .allowMessages(ZenPolicy.PEOPLE_TYPE_NONE)
            .allowReminders(false)
            .allowEvents(false)
            .allowSystem(false)
            .showInNotificationList(true) // allowed apps still appear, silently
            .showPeeking(false)
            .showBadges(false)
            .showLights(false)
            .showFullScreenIntent(false)
            .apply {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    allowConversations(ZenPolicy.CONVERSATION_SENDERS_NONE)
                }
            }
            .build()
        val rule = AutomaticZenRule(
            "Abide",
            null,
            ComponentName(context, MainActivity::class.java),
            CONDITION,
            policy,
            NotificationManager.INTERRUPTION_FILTER_PRIORITY,
            true,
        )
        val id = nm.addAutomaticZenRule(rule)
        p.edit().putString(KEY_RULE_ID, id).apply()
        return id
    }

    @Suppress("DEPRECATION")
    private fun legacySet(context: Context, on: Boolean) {
        val nm = nm(context)
        val p = prefs(context)
        if (on && !p.getBoolean(KEY_LEGACY_ON, false)) {
            if (nm.currentInterruptionFilter != NotificationManager.INTERRUPTION_FILTER_ALL) return // someone else's DND
            nm.notificationPolicy = NotificationManager.Policy(
                NotificationManager.Policy.PRIORITY_CATEGORY_CALLS or
                    NotificationManager.Policy.PRIORITY_CATEGORY_REPEAT_CALLERS or
                    NotificationManager.Policy.PRIORITY_CATEGORY_ALARMS or
                    NotificationManager.Policy.PRIORITY_CATEGORY_MEDIA,
                NotificationManager.Policy.PRIORITY_SENDERS_ANY,
                NotificationManager.Policy.PRIORITY_SENDERS_ANY,
            )
            nm.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_PRIORITY)
            p.edit().putBoolean(KEY_LEGACY_ON, true).apply()
        } else if (!on && p.getBoolean(KEY_LEGACY_ON, false)) {
            nm.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_ALL)
            p.edit().putBoolean(KEY_LEGACY_ON, false).apply()
        }
    }

    private fun nm(context: Context) = context.getSystemService(NotificationManager::class.java)
    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
}
