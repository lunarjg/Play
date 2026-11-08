package io.github.lunarjg.reminderview

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

class CloudKitClientTest {

    private val endpoint = "https://p12-ckdatabasews.icloud.com/database/1/com.apple.reminders/production/private/" +
        "changes/zone?clientBuildNumber=1&clientId=abc&dsid=123"
    // 2025-01-01T00:00:00Z
    private val now = 1_735_689_600_000L

    @Test
    fun `reuses the database url and session parameters`() {
        assertEquals(
            "https://p12-ckdatabasews.icloud.com/database/1/com.apple.reminders/production/private/" +
                "records/modify?clientBuildNumber=1&clientId=abc&dsid=123",
            CloudKitClient.endpointFor(endpoint, "records/modify"),
        )
        assertNull(CloudKitClient.endpointFor("https://www.icloud.com/reminders/", "records/modify"))
        assertNull(CloudKitClient.endpointFor(null, "records/modify"))
    }

    @Test
    fun `update sets completed fields on the right record and zone`() {
        val zone = JSONObject().put("zoneName", "Reminders").put("ownerRecordName", "_owner")
        val body = CloudKitClient.modifyBody("R1", "tag7", null, zone, "REPLICA", now)

        val operation = body.getJSONArray("operations").getJSONObject(0)
        assertEquals("update", operation.getString("operationType"))
        val record = operation.getJSONObject("record")
        assertEquals("R1", record.getString("recordName"))
        assertEquals("Reminder", record.getString("recordType"))
        assertEquals("tag7", record.getString("recordChangeTag"))
        val fields = record.getJSONObject("fields")
        assertEquals(1, fields.getJSONObject("Completed").getInt("value"))
        assertEquals(now, fields.getJSONObject("CompletionDate").getLong("value"))
        assertFalse(fields.has("ResolutionTokenMap"))
        assertEquals("Reminders", body.getJSONObject("zoneID").getString("zoneName"))
    }

    @Test
    fun `bumps the completion tokens and leaves the others alone`() {
        val tokens = """{"map":{"completed":{"counter":3,"modificationTime":700000000.5,"replicaID":"PHONE"},""" +
            """"titleDocument":{"counter":2,"modificationTime":690000000,"replicaID":"PHONE"}}}"""
        val map = JSONObject(CloudKitClient.bumpTokens(tokens, now, "REPLICA")!!).getJSONObject("map")

        val completed = map.getJSONObject("completed")
        assertEquals(4, completed.getLong("counter"))
        assertEquals("REPLICA", completed.getString("replicaID"))
        // Seconds since 2001-01-01.
        assertEquals(757_382_400.0, completed.getDouble("modificationTime"), 0.001)
        assertEquals(1, map.getJSONObject("completionDate").getLong("counter"))
        assertEquals(2, map.getJSONObject("titleDocument").getLong("counter"))
        assertEquals("PHONE", map.getJSONObject("titleDocument").getString("replicaID"))
    }

    @Test
    fun `keeps the existing spelling of token keys`() {
        val tokens = """{"map":{"Completed":{"counter":1}}}"""
        val map = JSONObject(CloudKitClient.bumpTokens(tokens, now, "R")!!).getJSONObject("map")
        assertEquals(2, map.getJSONObject("Completed").getLong("counter"))
        assertFalse(map.has("completed"))
    }

    @Test
    fun `no token map means none is sent`() {
        assertNull(CloudKitClient.bumpTokens(null, now, "R"))
        assertNull(CloudKitClient.bumpTokens("not json", now, "R"))
    }
}
