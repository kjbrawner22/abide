package org.abide.abide

import android.app.role.RoleManager
import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.ContactsContract
import android.provider.Settings
import android.text.TextUtils
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject

/**
 * Abide's single activity: the home screen (when chosen as launcher), the
 * Pause (when the accessibility service brings it forward), and the bridge to
 * Dart over `org.abide/platform`.
 */
class MainActivity : FlutterActivity() {

    private var channel: MethodChannel? = null

    /** Slow PackageManager / notification work runs here, never on the main
     *  thread (a blocked main thread is what makes Android say "Abide isn't
     *  responding", even while Flutter keeps drawing). */
    private val background = java.util.concurrent.Executors.newSingleThreadExecutor()
    private val mainHandler = android.os.Handler(android.os.Looper.getMainLooper())

    private val packagesChanged = object : android.content.BroadcastReceiver() {
        override fun onReceive(context: android.content.Context, intent: Intent) = AppCatalog.invalidate()
    }

    /** Run [work] in the background and answer Dart on the main thread. */
    private fun offMain(result: MethodChannel.Result, work: () -> Any?) {
        background.execute {
            val outcome = try {
                Result.success(work())
            } catch (e: Exception) {
                Result.failure(e)
            }
            mainHandler.post {
                outcome.fold(
                    onSuccess = { result.success(it) },
                    onFailure = { result.error("abide", it.message, null) },
                )
            }
        }
    }
    private var pendingPause: Map<String, Any?>? = null
    private var pendingContact: MethodChannel.Result? = null
    private var pendingVault: MethodChannel.Result? = null

    /** Back in Abide: an app opened from its journal (Obsidian) no longer
     *  counts as prayer time. */
    override fun onResume() {
        super.onResume()
        val store = PolicyStore(this)
        if (store.appFocusPackage() != null) {
            store.setAppFocus(null, 0L)
            val context = applicationContext
            background.execute { QuietMode.apply(context) }
            AbideNotificationListener.requestReconcile()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        pendingPause = pauseFrom(intent)
        val filter = android.content.IntentFilter().apply {
            addAction(Intent.ACTION_PACKAGE_ADDED)
            addAction(Intent.ACTION_PACKAGE_REMOVED)
            addAction(Intent.ACTION_PACKAGE_CHANGED)
            addAction(Intent.ACTION_PACKAGE_REPLACED)
            addDataScheme("package")
        }
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(packagesChanged, filter, android.content.Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(packagesChanged, filter)
        }
    }

    override fun onDestroy() {
        try {
            unregisterReceiver(packagesChanged)
        } catch (e: IllegalArgumentException) {
            // not registered
        }
        background.shutdown()
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).also {
            it.setMethodCallHandler(::onCall)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val pause = pauseFrom(intent)
        if (pause == null) {
            // Home pressed while Abide is the launcher: back to the home screen itself.
            if (intent.hasCategory(Intent.CATEGORY_HOME)) channel?.invokeMethod("homePressed", null)
            return
        }
        val ch = channel
        if (ch == null) pendingPause = pause else ch.invokeMethod("pauseRequested", pause)
    }

    private fun pauseFrom(intent: Intent?): Map<String, Any?>? {
        val app = intent?.getStringExtra(EXTRA_PAUSE_APP) ?: return null
        return mapOf(
            "appId" to app,
            "label" to (intent.getStringExtra(EXTRA_PAUSE_LABEL) ?: "this app"),
            "category" to (intent.getStringExtra(EXTRA_PAUSE_CATEGORY) ?: "other"),
            "windowId" to intent.getStringExtra(EXTRA_PAUSE_WINDOW),
        ).also { intent.removeExtra(EXTRA_PAUSE_APP) }
    }

    private fun onCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "status" -> result.success(
                    mapOf(
                        "authorized" to accessibilityEnabled(),
                        "isDefaultLauncher" to isDefaultLauncher(),
                        "notificationAccess" to notificationAccess(),
                        "quietModeAccess" to QuietMode.hasAccess(this),
                    )
                )
                "requestNotificationAccess" -> {
                    // Ask to post our one gentle alert, then open the listener setting.
                    if (Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED
                    ) {
                        requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), REQ_POST)
                    }
                    val me = ComponentName(this, AbideNotificationListener::class.java)
                    val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS)
                            .putExtra(Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME, me.flattenToString())
                    } else {
                        Intent("android.settings.ACTION_NOTIFICATION_LISTENER_SETTINGS")
                    }
                    startActivity(intent)
                    result.success(null)
                }
                "requestQuietModeAccess" -> {
                    startActivity(Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS))
                    result.success(null)
                }
                "privacyCheck" -> offMain(result) { privacyCheck() }
                "startAppFocus" -> {
                    PolicyStore(this).setAppFocus(call.argument<String>("package"),
                        call.argument<Number>("untilMs")?.toLong() ?: 0L)
                    QuietMode.apply(this)
                    result.success(null)
                }
                "pickVault" -> {
                    pendingVault?.success(null)
                    pendingVault = result
                    @Suppress("DEPRECATION")
                    startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).addFlags(
                        Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                            Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION), REQ_VAULT)
                }
                "vaultInfo" -> offMain(result) { vaultInfo(call.argument<String>("uri")!!) }
                "vaultRead" -> offMain(result) {
                    VaultBridge(this, call.argument<String>("uri")!!).read(call.argument<String>("path")!!)
                }
                "vaultWrite" -> offMain(result) {
                    VaultBridge(this, call.argument<String>("uri")!!)
                        .write(call.argument<String>("path")!!, call.argument<String>("content")!!)
                }
                "vaultList" -> offMain(result) {
                    VaultBridge(this, call.argument<String>("uri")!!).list(call.argument<String>("dir")!!)
                }
                "releaseVault" -> {
                    try {
                        contentResolver.releasePersistableUriPermission(Uri.parse(call.argument<String>("uri")!!),
                            Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                    } catch (e: Exception) {
                        // already gone
                    }
                    result.success(null)
                }
                "setFocus" -> {
                    // untilMs: when the focus lapses unless renewed (0 = off).
                    PolicyStore(this).setFocusUntil(call.argument<Number>("untilMs")?.toLong() ?: 0L)
                    QuietMode.apply(this)
                    AbideNotificationListener.requestReconcile() // leaving a prayer screen releases at once
                    result.success(null)
                }
                "heldNotifications" -> offMain(result) { AbideNotificationListener.held() }
                "clearHeldNotifications" -> result.success(
                    AbideNotificationListener.clearHeld(call.argument<List<String>>("keys") ?: emptyList()))
                "openNotification" -> result.success(AbideNotificationListener.open(call.argument<String>("key")!!))
                "requestBlocking" -> {
                    startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                    result.success(null)
                }
                "openLauncherSettings" -> {
                    openLauncherChooser()
                    result.success(null)
                }
                "installedApps" -> offMain(result) {
                    AppCatalog(this).entries().map {
                        mapOf("id" to it.id, "label" to it.label, "category" to it.category.name, "emergency" to it.isEmergency)
                    }
                }
                "essentialApps" -> offMain(result) { AppCatalog(this).essentials() }
                "launchApp" -> {
                    val id = call.argument<String>("id")!!
                    val launch = packageManager.getLaunchIntentForPackage(id)
                    if (launch != null) {
                        launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(launch)
                    }
                    result.success(launch != null)
                }
                "sync" -> {
                    PolicyStore(this).save(toNativeSync(call.argument<String>("json")!!))
                    QuietMode.apply(this) // a session just started or ended
                    AbideNotificationListener.requestReconcile() // ended early? bring held ones back
                    result.success(null)
                }
                "pickContact" -> pickContact(result)
                "takeInitialPauseRequest" -> {
                    result.success(pendingPause)
                    pendingPause = null
                }
                "goHome" -> {
                    if (!isDefaultLauncher()) {
                        startActivity(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    }
                    result.success(null)
                }
                "openAppInfo" -> {
                    startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        android.net.Uri.fromParts("package", packageName, null)))
                    result.success(null)
                }
                "chooseAppsForWindow" -> result.success(null) // iOS only
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("abide", e.message, null)
        }
    }

    /**
     * Dart sends passes with local ISO times; the service compares epoch
     * millis, so convert once here.
     */
    private fun toNativeSync(json: String): String {
        val root = JSONObject(json)
        val passes = root.optJSONArray("passes") ?: JSONArray()
        val out = JSONArray()
        for (i in 0 until passes.length()) {
            val p = passes.getJSONObject(i)
            val ms = PolicyEvaluator.parseLocalIso(p.getString("expiresAt")) ?: continue
            out.put(JSONObject().put("appId", p.getString("appId")).put("expiresAtMs", ms))
        }
        root.put("passes", out)
        return root.toString()
    }

    private fun accessibilityEnabled(): Boolean {
        val enabled = Settings.Secure.getString(contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES)
            ?: return false
        val me = ComponentName(this, AbideAccessibilityService::class.java)
        val splitter = TextUtils.SimpleStringSplitter(':').apply { setString(enabled) }
        return splitter.any { ComponentName.unflattenFromString(it) == me }
    }

    /**
     * Read back, from Android's own records for this installed app, the two
     * facts the privacy page promises: no internet permission (so Android
     * blocks all network access) and no automatic backups.
     */
    private fun privacyCheck(): Map<String, Any> {
        @Suppress("DEPRECATION")
        val info = packageManager.getPackageInfo(packageName, android.content.pm.PackageManager.GET_PERMISSIONS)
        val requested = info.requestedPermissions?.toList().orEmpty()
        val network = listOf(
            android.Manifest.permission.INTERNET,
            android.Manifest.permission.ACCESS_NETWORK_STATE,
            android.Manifest.permission.ACCESS_WIFI_STATE,
            android.Manifest.permission.CHANGE_NETWORK_STATE,
        )
        val backup = (applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_ALLOW_BACKUP) != 0
        return mapOf(
            "internet" to (android.Manifest.permission.INTERNET in requested),
            "networkPermissions" to requested.filter { it in network },
            "allPermissions" to requested,
            "backupAllowed" to backup,
        )
    }

    private fun notificationAccess(): Boolean {
        val enabled = Settings.Secure.getString(contentResolver, "enabled_notification_listeners") ?: return false
        val me = ComponentName(this, AbideNotificationListener::class.java)
        return enabled.split(':').any { ComponentName.unflattenFromString(it) == me }
    }

    private fun isDefaultLauncher(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val roles = getSystemService(RoleManager::class.java)
            if (roles != null && roles.isRoleAvailable(RoleManager.ROLE_HOME)) {
                return roles.isRoleHeld(RoleManager.ROLE_HOME)
            }
        }
        val home = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
        @Suppress("DEPRECATION")
        val r = packageManager.resolveActivity(home, 0)
        return r?.activityInfo?.packageName == packageName
    }

    private fun openLauncherChooser() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val roles = getSystemService(RoleManager::class.java)
            if (roles != null && roles.isRoleAvailable(RoleManager.ROLE_HOME) && !roles.isRoleHeld(RoleManager.ROLE_HOME)) {
                @Suppress("DEPRECATION")
                startActivityForResult(roles.createRequestRoleIntent(RoleManager.ROLE_HOME), REQ_HOME)
                return
            }
        }
        startActivity(Intent(Settings.ACTION_HOME_SETTINGS))
    }

    /** System contact picker: returns one number without READ_CONTACTS. */
    private fun pickContact(result: MethodChannel.Result) {
        pendingContact?.success(null)
        pendingContact = result
        val pick = Intent(Intent.ACTION_PICK, ContactsContract.CommonDataKinds.Phone.CONTENT_URI)
        @Suppress("DEPRECATION")
        startActivityForResult(pick, REQ_CONTACT)
    }

    /** Name, whether it's a vault, and its Daily notes settings. */
    private fun vaultInfo(uri: String): Map<String, Any?> {
        val v = VaultBridge(this, uri)
        return mapOf(
            "uri" to uri,
            "name" to v.name,
            "isVault" to v.isVault,
            "dailyNotesJson" to v.read(".obsidian/daily-notes.json"),
        )
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_VAULT) {
            val result = pendingVault ?: return
            pendingVault = null
            val uri = data?.data
            if (resultCode != RESULT_OK || uri == null) {
                result.success(null)
                return
            }
            try {
                contentResolver.takePersistableUriPermission(uri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
            } catch (e: SecurityException) {
                // still usable for this session
            }
            offMain(result) { vaultInfo(uri.toString()) }
            return
        }
        if (requestCode != REQ_CONTACT) return
        val result = pendingContact ?: return
        pendingContact = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        val projection = arrayOf(
            ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
            ContactsContract.CommonDataKinds.Phone.NUMBER,
        )
        contentResolver.query(uri, projection, null, null, null)?.use { c ->
            if (c.moveToFirst()) {
                result.success(mapOf("name" to c.getString(0), "phone" to c.getString(1)))
                return
            }
        }
        result.success(null)
    }

    companion object {
        const val CHANNEL = "org.abide/platform"
        const val EXTRA_PAUSE_APP = "org.abide.PAUSE_APP"
        const val EXTRA_PAUSE_LABEL = "org.abide.PAUSE_LABEL"
        const val EXTRA_PAUSE_CATEGORY = "org.abide.PAUSE_CATEGORY"
        const val EXTRA_PAUSE_WINDOW = "org.abide.PAUSE_WINDOW"
        private const val REQ_CONTACT = 4201
        private const val REQ_HOME = 4202
        private const val REQ_POST = 4203
        private const val REQ_VAULT = 4204
    }
}
