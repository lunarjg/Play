package io.github.lunarjg.reminderview

import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URI

/**
 * Marks a reminder completed by sending iCloud.com's own kind of CloudKit request, reusing the
 * endpoint (with its session parameters) and cookies the app's iCloud.com page already has.
 */
object CloudKitClient {
    enum class Outcome { DONE, NOT_READY, SIGNED_OUT, FAILED }

    data class Result(val outcome: Outcome, val detail: String = "")

    private const val ORIGIN = "https://www.icloud.com"
    // Reminders stores modification times in seconds since 2001-01-01 (Apple's reference date).
    private const val APPLE_EPOCH_MS = 978_307_200_000L
    private val COMPLETION_FIELDS = listOf("completed", "completionDate")

    fun complete(
        item: ReminderItem,
        zone: String?,
        endpoint: String?,
        cookies: String?,
        replicaId: String,
        now: Long = System.currentTimeMillis(),
    ): Result {
        val id = item.id ?: return Result(Outcome.NOT_READY, "no record id")
        val zoneId = zone?.let { runCatching { JSONObject(it) }.getOrNull() } ?: return Result(Outcome.NOT_READY, "no zone")
        val modify = endpointFor(endpoint, "records/modify") ?: return Result(Outcome.NOT_READY, "no endpoint")
        val lookup = endpointFor(endpoint, "records/lookup")!!
        if (cookies.isNullOrEmpty()) return Result(Outcome.SIGNED_OUT, "no cookies")

        var tag = item.tag
        var tokens = item.tokens
        // A stale change tag means the reminder changed since we saw it: reload it and retry once.
        for (attempt in 0..1) {
            val body = modifyBody(id, tag, tokens, zoneId, replicaId, now)
            val (code, text) = post(modify, body.toString(), cookies)
            if (code == 401 || code == 421) return Result(Outcome.SIGNED_OUT, "HTTP $code")
            if (code !in 200..299) return Result(Outcome.FAILED, "HTTP $code")

            val record = runCatching { JSONObject(text).getJSONArray("records").getJSONObject(0) }.getOrNull()
                ?: return Result(Outcome.FAILED, "unexpected response")
            val error = record.optString("serverErrorCode")
            if (error.isEmpty()) return Result(Outcome.DONE)
            if (attempt == 1 || !(error.contains("CONFLICT") || error.contains("OP_LOCK"))) {
                return Result(Outcome.FAILED, error)
            }

            val fresh = fetch(lookup, id, zoneId, cookies) ?: return Result(Outcome.FAILED, error)
            val fields = fresh.optJSONObject("fields")
            if (fields?.optJSONObject("Completed")?.optInt("value") == 1) return Result(Outcome.DONE)
            tag = fresh.optString("recordChangeTag").takeIf { it.isNotEmpty() }
            tokens = fields?.optJSONObject("ResolutionTokenMap")?.optString("value")?.takeIf { it.isNotEmpty() }
        }
        return Result(Outcome.FAILED, "retry")
    }

    /** Same database URL and query parameters, different operation. */
    fun endpointFor(endpoint: String?, operation: String): String? {
        if (endpoint == null) return null
        val marker = "/private/"
        val at = endpoint.indexOf(marker)
        if (at < 0) return null
        val query = endpoint.indexOf('?').let { if (it >= 0) endpoint.substring(it) else "" }
        return endpoint.substring(0, at + marker.length) + operation + query
    }

    fun modifyBody(id: String, tag: String?, tokens: String?, zone: JSONObject, replicaId: String, now: Long): JSONObject {
        val fields = JSONObject()
            .put("Completed", JSONObject().put("value", 1).put("type", "INT64"))
            .put("CompletionDate", JSONObject().put("value", now).put("type", "TIMESTAMP"))
        bumpTokens(tokens, now, replicaId)?.let {
            fields.put("ResolutionTokenMap", JSONObject().put("value", it).put("type", "STRING"))
        }
        val record = JSONObject()
            .put("recordName", id)
            .put("recordType", "Reminder")
            .put("fields", fields)
        tag?.let { record.put("recordChangeTag", it) }
        return JSONObject()
            .put("operations", JSONArray().put(JSONObject().put("operationType", "update").put("record", record)))
            .put("zoneID", zone)
            .put("atomic", true)
    }

    /**
     * Reminders resolves sync conflicts per field with a ResolutionTokenMap (a counter and time
     * per field). Bump the entries for the fields we change so other devices accept the change.
     * Returns null when there is no map to update.
     */
    fun bumpTokens(tokens: String?, now: Long, replicaId: String): String? {
        val root = tokens?.let { runCatching { JSONObject(it) }.getOrNull() } ?: return null
        val map = root.optJSONObject("map") ?: root
        val modificationTime = (now - APPLE_EPOCH_MS) / 1000.0
        for (field in COMPLETION_FIELDS) {
            val key = map.keys().asSequence().firstOrNull { it.equals(field, ignoreCase = true) } ?: field
            val counter = (map.optJSONObject(key)?.optLong("counter") ?: 0L) + 1
            map.put(
                key,
                JSONObject()
                    .put("counter", counter)
                    .put("modificationTime", modificationTime)
                    .put("replicaID", replicaId),
            )
        }
        return root.toString()
    }

    private fun fetch(url: String, id: String, zone: JSONObject, cookies: String): JSONObject? {
        val body = JSONObject()
            .put("records", JSONArray().put(JSONObject().put("recordName", id)))
            .put("zoneID", zone)
        val (code, text) = post(url, body.toString(), cookies)
        if (code !in 200..299) return null
        return runCatching { JSONObject(text).getJSONArray("records").getJSONObject(0) }.getOrNull()
    }

    private fun post(url: String, body: String, cookies: String): Pair<Int, String> {
        val connection = URI(url).toURL().openConnection() as HttpURLConnection
        return try {
            connection.requestMethod = "POST"
            connection.doOutput = true
            connection.connectTimeout = 15_000
            connection.readTimeout = 20_000
            connection.setRequestProperty("Content-Type", "text/plain")
            connection.setRequestProperty("Origin", ORIGIN)
            connection.setRequestProperty("Referer", "$ORIGIN/")
            connection.setRequestProperty("Cookie", cookies)
            connection.outputStream.use { it.write(body.toByteArray()) }
            val code = connection.responseCode
            val stream = if (code in 200..299) connection.inputStream else connection.errorStream
            code to (stream?.bufferedReader()?.use { it.readText() } ?: "")
        } finally {
            connection.disconnect()
        }
    }
}
