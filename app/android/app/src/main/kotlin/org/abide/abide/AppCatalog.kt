package org.abide.abide

import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.provider.Settings
import android.provider.Telephony
import android.telecom.TelecomManager
import org.abide.abide.PolicyEvaluator.Category

/**
 * Lists launchable apps and sorts them into categories. Emergency and
 * essential apps are identified by the intents they handle, so they are
 * protected even when they don't declare a category.
 */
class AppCatalog(private val context: Context) {

    data class Entry(val id: String, val label: String, val category: Category, val isEmergency: Boolean)

    private val pm: PackageManager = context.packageManager

    /** Well-known apps that often don't declare a Play category. */
    private val known = mapOf(
        "com.instagram.android" to Category.social,
        "com.facebook.katana" to Category.social,
        "com.facebook.lite" to Category.social,
        "com.twitter.android" to Category.social,
        "com.snapchat.android" to Category.social,
        "com.reddit.frontpage" to Category.social,
        "com.pinterest" to Category.social,
        "com.linkedin.android" to Category.social,
        "com.instagram.barcelona" to Category.social,
        "com.bereal.ft" to Category.social,
        "com.discord" to Category.social,
        // Chat apps declare themselves "social" to Android; they're messaging.
        "org.thoughtcrime.securesms" to Category.messaging, // Signal
        "com.whatsapp" to Category.messaging,
        "com.whatsapp.w4b" to Category.messaging,
        "org.telegram.messenger" to Category.messaging,
        "org.telegram.messenger.web" to Category.messaging,
        "com.facebook.orca" to Category.messaging, // Messenger
        "com.facebook.mlite" to Category.messaging,
        "com.viber.voip" to Category.messaging,
        "jp.naver.line.android" to Category.messaging,
        "com.tencent.mm" to Category.messaging, // WeChat
        "com.kakao.talk" to Category.messaging,
        "ch.threema.app" to Category.messaging,
        "im.vector.app" to Category.messaging, // Element
        "network.loki.messenger" to Category.messaging, // Session
        "com.Slack" to Category.messaging,
        "com.microsoft.teams" to Category.messaging,
        "com.google.android.apps.dynamite" to Category.messaging, // Google Chat
        "com.zhiliaoapp.musically" to Category.video,
        "com.ss.android.ugc.trill" to Category.video,
        "com.google.android.youtube" to Category.video,
        "com.netflix.mediaclient" to Category.video,
        "tv.twitch.android.app" to Category.video,
        "com.amazon.avod.thirdpartyclient" to Category.video,
        "com.disney.disneyplus" to Category.video,
        "com.hulu.plus" to Category.video,
        "com.google.android.apps.magazines" to Category.news,
        "flipboard.app" to Category.news,
        "com.amazon.mShop.android.shopping" to Category.shopping,
        "com.einnovation.temu" to Category.shopping,
        "com.zzkko" to Category.shopping,
        "com.ebay.mobile" to Category.shopping,
    )

    // Looked up once per catalog, not once per app (each is several
    // PackageManager calls).
    private val emergencySet by lazy { emergencyPackages() }
    private val essentialSet by lazy { essentialPackages() }
    private val browserSet by lazy { handlers(Intent(Intent.ACTION_VIEW, Uri.parse("https://example.com"))) }

    /**
     * All launchable apps. Slow on phones with many apps (each label is read
     * from its APK), so call it off the main thread; the result is cached
     * until an app is installed, removed or updated ([invalidate]).
     */
    fun entries(): List<Entry> {
        cachedEntries?.let { return it }
        return buildEntries().also { cachedEntries = it }
    }

    private fun buildEntries(): List<Entry> {
        val emergency = emergencySet
        val essential = essentialSet
        val browsers = browserSet
        val launchIntent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        @Suppress("DEPRECATION")
        val activities = pm.queryIntentActivities(launchIntent, 0)
        return activities
            .map { it.activityInfo.packageName }
            .distinct()
            .mapNotNull { pkg -> entryFor(pkg, emergency, essential, browsers) }
            .sortedBy { it.label.lowercase() }
    }

    fun entry(pkg: String): Entry? =
        cachedEntries?.firstOrNull { it.id == pkg } ?: entryFor(pkg, emergencySet, essentialSet, browserSet)

    private fun entryFor(pkg: String, emergency: Set<String>, essential: Set<String>, browsers: Set<String>): Entry? {
        val info = try {
            @Suppress("DEPRECATION")
            pm.getApplicationInfo(pkg, 0)
        } catch (e: PackageManager.NameNotFoundException) {
            return null
        }
        val label = pm.getApplicationLabel(info).toString()
        val isEmergency = pkg in emergency
        val category = when {
            isEmergency || pkg in essential || pkg == context.packageName -> Category.essential
            pkg in known -> known.getValue(pkg)
            pkg in browsers -> Category.browser
            else -> declaredCategory(info)
        }
        return Entry(pkg, label, category, isEmergency)
    }

    private fun declaredCategory(info: ApplicationInfo): Category {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            return when (info.category) {
                ApplicationInfo.CATEGORY_GAME -> Category.games
                ApplicationInfo.CATEGORY_VIDEO -> Category.video
                ApplicationInfo.CATEGORY_SOCIAL -> Category.social
                ApplicationInfo.CATEGORY_NEWS -> Category.news
                ApplicationInfo.CATEGORY_MAPS -> Category.essential
                else -> Category.other
            }
        }
        @Suppress("DEPRECATION")
        return if (info.flags and ApplicationInfo.FLAG_IS_GAME != 0) Category.games else Category.other
    }

    /** Dialer and contacts: always reachable, even if the rules break. */
    fun emergencyPackages(): Set<String> {
        val set = mutableSetOf<String>()
        set += handlers(Intent(Intent.ACTION_DIAL))
        set += handlers(Intent(Intent.ACTION_VIEW, Uri.parse("tel:911")))
        defaultDialer()?.let { set += it }
        set += listOf("com.android.contacts", "com.google.android.contacts", "com.samsung.android.app.contacts",
            "com.android.emergency", "com.google.android.apps.safetyhub")
        return set
    }

    /** Messages, maps, camera, settings: essential, never paused. */
    fun essentialPackages(): Set<String> {
        val set = mutableSetOf<String>()
        defaultSms()?.let { set += it }
        set += handlers(Intent(Intent.ACTION_SENDTO, Uri.parse("sms:")))
        set += handlers(Intent(Intent.ACTION_VIEW, Uri.parse("geo:0,0?q=church")))
        set += handlers(Intent(MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA))
        set += handlers(Intent(MediaStore.ACTION_IMAGE_CAPTURE))
        // Never let rules lock someone out of Settings (or out of turning Abide off).
        handlers(Intent(Settings.ACTION_SETTINGS)).let { set += it }
        set += "com.android.settings"
        return set
    }

    /** One app per home-screen essential slot. */
    fun essentials(): Map<String, String> {
        val map = mutableMapOf<String, String>()
        (defaultDialer() ?: handlers(Intent(Intent.ACTION_DIAL)).firstOrNull())?.let { map["phone"] = it }
        (defaultSms() ?: handlers(Intent(Intent.ACTION_SENDTO, Uri.parse("sms:"))).firstOrNull())?.let { map["messages"] = it }
        preferred(Intent(Intent.ACTION_VIEW, Uri.parse("geo:0,0?q=church")))?.let { map["maps"] = it }
        preferred(Intent(MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA))?.let { map["camera"] = it }
        return map.filterValues { pm.getLaunchIntentForPackage(it) != null }
    }

    companion object {
        @Volatile
        private var cachedEntries: List<Entry>? = null

        /** Call when apps are installed, removed or updated. */
        fun invalidate() {
            cachedEntries = null
        }
    }

    private fun defaultDialer(): String? =
        (context.getSystemService(Context.TELECOM_SERVICE) as? TelecomManager)?.defaultDialerPackage

    private fun defaultSms(): String? = Telephony.Sms.getDefaultSmsPackage(context)

    private fun preferred(intent: Intent): String? {
        @Suppress("DEPRECATION")
        val r = pm.resolveActivity(intent, PackageManager.MATCH_DEFAULT_ONLY)
        val pkg = r?.activityInfo?.packageName
        // "android" means a chooser, not a real default.
        return if (pkg == null || pkg == "android") handlers(intent).firstOrNull() else pkg
    }

    private fun handlers(intent: Intent): Set<String> {
        @Suppress("DEPRECATION")
        return pm.queryIntentActivities(intent, 0).map { it.activityInfo.packageName }.toSet()
    }
}
