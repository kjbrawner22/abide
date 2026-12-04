package org.abide.abide

import android.content.Context
import org.json.JSONObject

/**
 * What the Dart side last synced: rules and active passes. Stored in plain
 * SharedPreferences so the accessibility service can read it without Flutter.
 */
class PolicyStore(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences("abide_native", Context.MODE_PRIVATE)

    fun save(syncJson: String) {
        prefs.edit().putString(KEY, syncJson).apply()
        cached = null
    }

    fun policy(): PolicyEvaluator.Policy? = load()?.first

    fun passes(): List<PolicyEvaluator.Pass> = load()?.second ?: emptyList()

    /** Until when notifications are held for prayer/reading: in Abide, or in
     *  an app opened from Abide's journal (Obsidian). 0 = not. */
    fun focusUntilMs(): Long = maxOf(prefs.getLong(KEY_FOCUS, 0L), prefs.getLong(KEY_APP_FOCUS_UNTIL, 0L))

    /** The app whose time in front counts as journaling (e.g. Obsidian). */
    fun appFocusPackage(): String? = prefs.getString(KEY_APP_FOCUS_PKG, null)

    /** The app opened from Abide, while its lease lasts; null otherwise. */
    fun activeAppFocus(now: Long = System.currentTimeMillis()): String? =
        appFocusPackage()?.takeIf { prefs.getLong(KEY_APP_FOCUS_UNTIL, 0L) > now }

    fun setAppFocus(pkg: String?, untilMs: Long) {
        prefs.edit().putString(KEY_APP_FOCUS_PKG, pkg).putLong(KEY_APP_FOCUS_UNTIL, untilMs).apply()
    }

    fun setFocusUntil(ms: Long) {
        prefs.edit().putLong(KEY_FOCUS, ms).apply()
    }

    /** The People list, for notifications that break through. */
    fun people(): List<PolicyEvaluator.Person> = try {
        PolicyEvaluator.parsePeople(org.json.JSONObject(prefs.getString(KEY, null) ?: "{}").optJSONArray("people"))
    } catch (e: Exception) {
        emptyList()
    }

    private fun load(): Pair<PolicyEvaluator.Policy, List<PolicyEvaluator.Pass>>? {
        cached?.let { return it }
        val raw = prefs.getString(KEY, null) ?: return null
        return try {
            val root = JSONObject(raw)
            val policy = PolicyEvaluator.parsePolicy(root.getJSONObject("policy"))
            val passes = root.optJSONArray("passes")?.let { a ->
                (0 until a.length()).map { i ->
                    val p = a.getJSONObject(i)
                    PolicyEvaluator.Pass(p.getString("appId"), p.getLong("expiresAtMs"))
                }
            } ?: emptyList()
            (policy to passes).also { cached = it }
        } catch (e: Exception) {
            null // fail open: no policy means nothing is paused
        }
    }

    companion object {
        private const val KEY = "sync"
        private const val KEY_FOCUS = "focusUntil"
        private const val KEY_APP_FOCUS_PKG = "appFocusPackage"
        private const val KEY_APP_FOCUS_UNTIL = "appFocusUntil"

        @Volatile
        private var cached: Pair<PolicyEvaluator.Policy, List<PolicyEvaluator.Pass>>? = null

        fun now(): PolicyEvaluator.LocalNow = PolicyEvaluator.localNowAt(System.currentTimeMillis())
    }
}
