package io.github.lunarjg.reminderview

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

/** The last Reminders lists seen in the app, kept for the home-screen widget. */
data class ReminderItem(val title: String, val due: Long?)

data class ReminderList(val name: String, val count: Int?, val items: List<ReminderItem> = emptyList())

data class ReminderSnapshot(val source: String, val lists: List<ReminderList>, val updatedAt: Long)

object ReminderStore {
    private const val PREFS = "reminderview"
    private const val KEY = "snapshot"
    private const val MAX_LISTS = 100
    private const val MAX_NAME = 100
    private const val MAX_ITEMS = 50
    private const val MAX_TITLE = 300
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

        write(context, ReminderSnapshot(source, lists, now))
        return true
    }

    /** Drops a reminder the user just completed from the widget, before iCloud.com reports it. */
    fun removeItem(context: Context, listName: String, title: String) {
        val current = load(context) ?: return
        val lists = current.lists.map { list ->
            val index = list.items.indexOfFirst { it.title == title }
            if (list.name != listName || index < 0) return@map list
            list.copy(
                count = list.count?.let { maxOf(0, it - 1) },
                items = list.items.filterIndexed { i, _ -> i != index },
            )
        }
        write(context, current.copy(lists = lists))
    }

    private fun write(context: Context, snapshot: ReminderSnapshot) {
        val out = JSONObject()
            .put("source", snapshot.source)
            .put("updatedAt", snapshot.updatedAt)
            .put("lists", JSONArray().apply {
                snapshot.lists.forEach { list ->
                    put(
                        JSONObject()
                            .put("name", list.name)
                            .put("count", list.count ?: JSONObject.NULL)
                            .put("items", JSONArray().apply {
                                list.items.forEach { put(JSONObject().put("title", it.title).put("due", it.due ?: JSONObject.NULL)) }
                            })
                    )
                }
            })
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(KEY, out.toString()).apply()
    }

    private fun parseLists(array: JSONArray): List<ReminderList> = (0 until minOf(array.length(), MAX_LISTS)).mapNotNull { i ->
        val item = array.optJSONObject(i) ?: return@mapNotNull null
        val name = item.optString("name").trim().take(MAX_NAME)
        if (name.isEmpty()) return@mapNotNull null
        ReminderList(name, if (item.isNull("count")) null else item.optInt("count"), parseItems(item.optJSONArray("items")))
    }

    private fun parseItems(array: JSONArray?): List<ReminderItem> {
        if (array == null) return emptyList()
        return (0 until minOf(array.length(), MAX_ITEMS)).mapNotNull { i ->
            val item = array.optJSONObject(i) ?: return@mapNotNull null
            val title = item.optString("title").trim().take(MAX_TITLE)
            if (title.isEmpty()) return@mapNotNull null
            ReminderItem(title, if (item.isNull("due")) null else item.optLong("due"))
        }
    }
}
