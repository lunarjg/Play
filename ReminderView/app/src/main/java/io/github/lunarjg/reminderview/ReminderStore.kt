package io.github.lunarjg.reminderview

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

/** The last Reminders lists seen in the app, kept for the home-screen widget. */
data class ReminderItem(
    val title: String,
    val due: Long?,
    /** CloudKit record name, change tag and ResolutionTokenMap: what ticking it from the widget needs. */
    val id: String? = null,
    val tag: String? = null,
    val tokens: String? = null,
)

data class ReminderList(val name: String, val count: Int?, val items: List<ReminderItem> = emptyList())

data class ReminderSnapshot(
    val source: String,
    val lists: List<ReminderList>,
    val updatedAt: Long,
    /** CloudKit zoneID (JSON) the reminders live in. */
    val zone: String? = null,
)

object ReminderStore {
    private const val PREFS = "reminderview"
    private const val KEY = "snapshot"
    private const val KEY_ENDPOINT = "cloudkit_endpoint"
    private const val MAX_LISTS = 100
    private const val MAX_NAME = 100
    private const val MAX_ITEMS = 50
    private const val MAX_TITLE = 300
    private const val MAX_TOKENS = 20_000
    // Readings from the screen are a fallback; don't let them replace fresh CloudKit data.
    private const val CLOUDKIT_PRIORITY_MS = 10 * 60_000L

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun load(context: Context): ReminderSnapshot? {
        val raw = prefs(context).getString(KEY, null) ?: return null
        return runCatching {
            val json = JSONObject(raw)
            ReminderSnapshot(
                json.getString("source"),
                parseLists(json.getJSONArray("lists")),
                json.getLong("updatedAt"),
                json.optJSONObject("zone")?.toString(),
            )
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
        val zone = json.optJSONObject("zone")?.toString() ?: current?.zone
        write(context, ReminderSnapshot(source, lists, now, zone))
        return true
    }

    /** The private Reminders database URL iCloud.com used, query parameters included. */
    fun saveEndpoint(context: Context, url: String) {
        if (url.startsWith("https://") && url.contains("ckdatabasews.icloud.com/") && url.contains("/private/")) {
            prefs(context).edit().putString(KEY_ENDPOINT, url).apply()
        }
    }

    fun endpoint(context: Context): String? = prefs(context).getString(KEY_ENDPOINT, null)

    /** Drops a reminder the user just completed from the widget, before iCloud.com reports it. */
    fun removeItem(context: Context, id: String) {
        val current = load(context) ?: return
        val lists = current.lists.map { list ->
            if (list.items.none { it.id == id }) return@map list
            list.copy(
                count = list.count?.let { maxOf(0, it - 1) },
                items = list.items.filter { it.id != id },
            )
        }
        write(context, current.copy(lists = lists))
    }

    fun findItem(context: Context, id: String): ReminderItem? =
        load(context)?.lists?.flatMap { it.items }?.firstOrNull { it.id == id }

    private fun write(context: Context, snapshot: ReminderSnapshot) {
        val out = JSONObject()
            .put("source", snapshot.source)
            .put("updatedAt", snapshot.updatedAt)
            .put("zone", snapshot.zone?.let { runCatching { JSONObject(it) }.getOrNull() } ?: JSONObject.NULL)
            .put("lists", JSONArray().apply {
                snapshot.lists.forEach { list ->
                    put(
                        JSONObject()
                            .put("name", list.name)
                            .put("count", list.count ?: JSONObject.NULL)
                            .put("items", JSONArray().apply {
                                list.items.forEach { item ->
                                    put(
                                        JSONObject()
                                            .put("title", item.title)
                                            .put("due", item.due ?: JSONObject.NULL)
                                            .put("id", item.id ?: JSONObject.NULL)
                                            .put("tag", item.tag ?: JSONObject.NULL)
                                            .put("tokens", item.tokens ?: JSONObject.NULL)
                                    )
                                }
                            })
                    )
                }
            })
        prefs(context).edit().putString(KEY, out.toString()).apply()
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
            ReminderItem(
                title = title,
                due = if (item.isNull("due")) null else item.optLong("due"),
                id = item.optStringOrNull("id"),
                tag = item.optStringOrNull("tag"),
                tokens = item.optStringOrNull("tokens")?.takeIf { it.length <= MAX_TOKENS },
            )
        }
    }

    private fun JSONObject.optStringOrNull(name: String): String? =
        if (isNull(name)) null else optString(name).takeIf { it.isNotEmpty() }
}
