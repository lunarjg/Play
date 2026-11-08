package io.github.lunarjg.reminderview

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

/** The last Reminders lists seen in the app, kept for the home-screen widget. */
data class ReminderList(val name: String, val count: Int?)

data class ReminderSnapshot(val source: String, val lists: List<ReminderList>, val updatedAt: Long)

object ReminderStore {
    private const val PREFS = "reminderview"
    private const val KEY = "snapshot"
    private const val MAX_LISTS = 100
    private const val MAX_NAME = 100
    // Readings from the screen are a fallback; don't let them replace fresh CloudKit data.
    private const val CLOUDKIT_PRIORITY_MS = 10 * 60_000L

    fun load(context: Context): ReminderSnapshot? {
        val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY, null) ?: return null
        return runCatching {
            val json = JSONObject(raw)
            ReminderSnapshot(json.getString("source"), parseLists(json.getJSONArray("lists")), json.getLong("updatedAt"))
        }.getOrNull()
    }

    /** Saves a message from capture.js; returns true when the widget should be refreshed. */
    fun saveFromPage(context: Context, message: String, now: Long = System.currentTimeMillis()): Boolean {
        val json = runCatching { JSONObject(message) }.getOrNull() ?: return false
        val source = json.optString("source")
        if (source != "cloudkit" && source != "screen") return false
        val lists = runCatching { parseLists(json.getJSONArray("lists")) }.getOrNull() ?: return false
        if (lists.isEmpty()) return false

        val current = load(context)
        if (source == "screen" && current?.source == "cloudkit" && now - current.updatedAt < CLOUDKIT_PRIORITY_MS) {
            return false
        }

        val out = JSONObject()
            .put("source", source)
            .put("updatedAt", now)
            .put("lists", JSONArray().apply {
                lists.forEach { put(JSONObject().put("name", it.name).put("count", it.count ?: JSONObject.NULL)) }
            })
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(KEY, out.toString()).apply()
        return true
    }

    private fun parseLists(array: JSONArray): List<ReminderList> = (0 until minOf(array.length(), MAX_LISTS)).mapNotNull { i ->
        val item = array.optJSONObject(i) ?: return@mapNotNull null
        val name = item.optString("name").trim().take(MAX_NAME)
        if (name.isEmpty()) return@mapNotNull null
        ReminderList(name, if (item.isNull("count")) null else item.optInt("count"))
    }
}
