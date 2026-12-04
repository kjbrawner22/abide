package org.abide.abide

import android.accessibilityservice.AccessibilityService
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.view.accessibility.AccessibilityEvent

/**
 * Notices which app is in front and, during a quiet window, brings Abide
 * forward to show the Pause. Reads only the foreground package name.
 *
 * Also re-checks every 30 seconds, so a window that starts while you're in an
 * app (or a pass that runs out) takes effect without reopening the app.
 */
class AbideAccessibilityService : AccessibilityService() {

    private lateinit var store: PolicyStore
    private lateinit var catalog: AppCatalog
    private val handler = Handler(Looper.getMainLooper())
    private val entries = mutableMapOf<String, AppCatalog.Entry?>()

    private var foreground: String? = null
    private var lastPausedPkg: String? = null
    private var lastPausedAt = 0L

    private val recheck = object : Runnable {
        override fun run() {
            foreground?.let { followAppFocus(it) }
            foreground?.let { evaluate(it, fromTimer = true) }
            handler.postDelayed(this, RECHECK_MS)
        }
    }

    override fun onServiceConnected() {
        store = PolicyStore(this)
        catalog = AppCatalog(this)
        handler.postDelayed(recheck, RECHECK_MS)
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event?.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) return
        val pkg = event.packageName?.toString() ?: return
        if (pkg in IGNORED || pkg == packageName) {
            if (pkg == packageName) {
                foreground = null
                followAppFocus(pkg) // back in Abide: its own screens decide
            }
            return
        }
        // Only launchable apps count; keyboards, dialogs and overlays don't
        // change what's "in front".
        val entry = entryFor(pkg) ?: return
        foreground = entry.id
        followAppFocus(entry.id)
        evaluate(entry.id, fromTimer = false)
    }

    /**
     * Quiet that follows an app opened from Abide's journal (Obsidian): renew
     * it while that app is in front, end it as soon as anything else is.
     */
    private fun followAppFocus(pkg: String) {
        val target = store.appFocusPackage() ?: return
        val now = System.currentTimeMillis()
        if (pkg == packageName) {
            // Abide's own window events also fire while it's in the background
            // (a route or message closing just after the hand-off), so they
            // can't mean "back in Abide". MainActivity.onResume ends it instead.
            return
        }
        if (pkg == target && store.activeAppFocus(now) == target) {
            store.setAppFocus(target, now + APP_FOCUS_LEASE_MS)
        } else {
            store.setAppFocus(null, 0L)
            QuietMode.apply(this)
            AbideNotificationListener.requestReconcile() // release what it held
        }
    }

    private fun entryFor(pkg: String): AppCatalog.Entry? =
        entries.getOrPut(pkg) {
            if (packageManager.getLaunchIntentForPackage(pkg) == null) null else catalog.entry(pkg)
        }

    private fun evaluate(pkg: String, fromTimer: Boolean) {
        val entry = entryFor(pkg) ?: return
        // Opened from Abide's prayer list / journal (Obsidian): that's prayer,
        // not a distraction, so no window pauses it. followAppFocus has already
        // renewed or cleared the lease, so this only holds while it's in front.
        if (pkg == store.activeAppFocus()) return
        val decision = PolicyEvaluator.decide(
            PolicyEvaluator.App(entry.id, entry.category, entry.isEmergency),
            store.policy(),
            PolicyStore.now(),
            store.passes(),
        )
        if (decision.allowed) return

        // Don't stack Pauses if the app re-sends window events.
        val now = System.currentTimeMillis()
        if (!fromTimer && pkg == lastPausedPkg && now - lastPausedAt < DEBOUNCE_MS) return
        lastPausedPkg = pkg
        lastPausedAt = now

        val intent = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            putExtra(MainActivity.EXTRA_PAUSE_APP, entry.id)
            putExtra(MainActivity.EXTRA_PAUSE_LABEL, entry.label)
            putExtra(MainActivity.EXTRA_PAUSE_CATEGORY, entry.category.name)
            putExtra(MainActivity.EXTRA_PAUSE_WINDOW, decision.windowId)
        }
        startActivity(intent)
    }

    override fun onInterrupt() {}

    override fun onDestroy() {
        handler.removeCallbacks(recheck)
        super.onDestroy()
    }

    companion object {

        private const val RECHECK_MS = 30_000L
        private const val DEBOUNCE_MS = 2_000L
        private const val APP_FOCUS_LEASE_MS = 2 * 60_000L
        private val IGNORED = setOf("com.android.systemui", "android")
    }
}
