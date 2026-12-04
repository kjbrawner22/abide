package org.abide.abide

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.File
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

/**
 * Runs the same vectors as packages/abide_core/test/vectors_test.dart, so the
 * Kotlin enforcement can't drift from the Dart rules.
 */
class PolicyEvaluatorTest {

    private fun vectorsFile(): File {
        var dir: File? = File("").absoluteFile
        while (dir != null) {
            val f = File(dir, "packages/abide_core/test/vectors/policy_vectors.json")
            if (f.exists()) return f
            dir = dir.parentFile
        }
        error("policy_vectors.json not found")
    }

    private fun localNow(iso: String): PolicyEvaluator.LocalNow {
        val ms = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", Locale.US).parse(iso)!!.time
        val c = Calendar.getInstance().apply { timeInMillis = ms }
        val dow = c.get(Calendar.DAY_OF_WEEK)
        return PolicyEvaluator.LocalNow(
            weekday = if (dow == Calendar.SUNDAY) 7 else dow - 1,
            minuteOfDay = c.get(Calendar.HOUR_OF_DAY) * 60 + c.get(Calendar.MINUTE),
            epochMs = ms,
        )
    }

    @Test
    fun sharedVectors() {
        val root = JSONObject(vectorsFile().readText())
        val policy = PolicyEvaluator.parsePolicy(root.getJSONObject("policy"))
        val cases = root.getJSONArray("cases")
        for (i in 0 until cases.length()) {
            val c = cases.getJSONObject(i)
            val a = c.getJSONObject("app")
            val app = PolicyEvaluator.App(
                a.getString("id"),
                PolicyEvaluator.Category.valueOf(a.getString("category")),
                a.optBoolean("emergency", false),
            )
            val passes = c.optJSONArray("passes")?.let { arr ->
                (0 until arr.length()).map { j ->
                    val p = arr.getJSONObject(j)
                    PolicyEvaluator.Pass(p.getString("appId"), PolicyEvaluator.parseLocalIso(p.getString("expiresAt"))!!)
                }
            } ?: emptyList()
            val d = PolicyEvaluator.decide(app, policy, localNow(c.getString("now")), passes)
            val e = c.getJSONObject("expect")
            val name = c.getString("name")
            assertEquals(name, e.getBoolean("allowed"), d.allowed)
            assertEquals(name, e.getString("reason"), d.reason)
            assertEquals(name, if (e.has("window")) e.getString("window") else null, d.windowId)
        }
    }

    @Test
    fun missingPolicyFailsOpenButEmergencyStillFirst() {
        val now = localNow("2026-12-06T14:00:00")
        val ig = PolicyEvaluator.App("ig", PolicyEvaluator.Category.social, false)
        assertEquals("engineError", PolicyEvaluator.decide(ig, null, now, emptyList()).reason)
        val dialer = PolicyEvaluator.App("d", PolicyEvaluator.Category.essential, true)
        assertEquals("emergency", PolicyEvaluator.decide(dialer, null, now, emptyList()).reason)
    }

    @Test
    fun parsesDartIsoWithMicroseconds() {
        val a = PolicyEvaluator.parseLocalIso("2026-12-06T14:15:00.123456")!!
        val b = PolicyEvaluator.parseLocalIso("2026-12-06T14:15:00")!!
        assertEquals(123L, a - b)
    }

    @Test
    fun notificationVectors() {
        val root = JSONObject(vectorsFile().readText())
        val policy = PolicyEvaluator.parsePolicy(root.getJSONObject("policy"))
        val people = PolicyEvaluator.parsePeople(root.getJSONArray("people"))
        val cases = root.getJSONArray("notificationCases")
        for (i in 0 until cases.length()) {
            val c = cases.getJSONObject(i)
            val a = c.getJSONObject("app")
            val app = PolicyEvaluator.App(
                a.getString("id"),
                PolicyEvaluator.Category.valueOf(a.getString("category")),
                a.optBoolean("emergency", false),
            )
            val passes = c.optJSONArray("passes")?.let { arr ->
                (0 until arr.length()).map { j ->
                    val p = arr.getJSONObject(j)
                    PolicyEvaluator.Pass(p.getString("appId"), PolicyEvaluator.parseLocalIso(p.getString("expiresAt"))!!)
                }
            } ?: emptyList()
            val sender = c.optJSONObject("sender")
            val focus = if (c.has("focusUntil")) PolicyEvaluator.parseLocalIso(c.getString("focusUntil")) else null
            val v = PolicyEvaluator.notificationDecision(
                app, policy, localNow(c.getString("now")), passes, people,
                sender?.optString("name") ?: "", sender?.optString("phone") ?: "",
                focusUntilMs = focus,
            )
            val e = c.getJSONObject("expect")
            val name = c.getString("name")
            assertEquals(name, e.getString("decision"), v.decision.name)
            val expectedUntil = if (e.has("holdUntil")) PolicyEvaluator.parseLocalIso(e.getString("holdUntil")) else null
            assertEquals(name, expectedUntil, v.holdUntilMs)
        }
    }
}
