package io.github.x7qiu.papertree

import androidx.room.Entity
import androidx.room.PrimaryKey
import java.io.IOException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import org.json.JSONArray
import org.json.JSONObject

// Drive's feed covers My Drive. Only request IDs and parents, and retain
// identifiers belonging to the selected library. Removed files can lack parents.
data class DriveChange(val id: String, val parents: List<String>)

data class ChangePage(val changes: List<DriveChange>, val next: String?, val checkpoint: String?)

class InvalidPageToken : IOException("Drive needs a fresh library scan.")

interface ChangeSource : ReadSource {
    fun startToken(): String

    fun changes(token: String): ChangePage
}

@Entity
data class DriveCheckpoint(
    @PrimaryKey val root: String,
    val token: String,
    val papersId: String,
    val catalogId: String?,
    val tracked: String,
)

// The first ID is the UUID folder. The rest identify its live attachments and
// metadata. An empty list marks an incomplete record to retry on the next pass.
internal data class ScanPlan(
    val token: String?,
    val previous: Map<String, List<String>>,
    val dirty: Set<String>,
    val inspect: Boolean,
    val papersId: String?,
)

internal fun encodeTracked(files: Map<String, List<String>>): String {
    val json = JSONObject()
    for ((uuid, ids) in files) json.put(uuid, JSONArray(ids))
    return json.toString()
}

private fun decodeTracked(raw: String): Map<String, List<String>> {
    val json = JSONObject(raw)
    return json.keys().asSequence().associateWith { uuid ->
        val ids = json.getJSONArray(uuid)
        List(ids.length()) { ids.getString(it) }
    }
}

internal suspend fun planScan(source: ReadSource, saved: DriveCheckpoint?): ScanPlan {
    // Take the token BEFORE listing. Edits during a long baseline scan will
    // be replayed on the next refresh, even if the folder was already visited.
    fun baseline() =
        ScanPlan((source as? ChangeSource)?.startToken(), emptyMap(), emptySet(), true, null)
    if (source !is ChangeSource || saved == null || saved.token.isBlank()) return baseline()
    val tracked =
        try {
            decodeTracked(saved.tracked)
        } catch (_: org.json.JSONException) {
            return baseline()
        }
    val owner = mutableMapOf<String, String>()
    val dirty = mutableSetOf<String>()
    for ((uuid, ids) in tracked) {
        if (ids.isEmpty()) dirty.add(uuid)
        for (id in ids) owner[id] = uuid
    }
    val structural = setOfNotNull(saved.root, saved.papersId, saved.catalogId)
    var inspect = false
    var token = saved.token
    val seen = mutableSetOf<String>()
    while (true) {
        currentCoroutineContext().ensureActive()
        if (!seen.add(token)) throw IOException("Drive returned a repeated change page.")
        val page =
            try {
                source.changes(token)
            } catch (_: InvalidPageToken) {
                return baseline()
            }
        for (change in page.changes) {
            if (change.id in structural || change.parents.any { it in structural }) inspect = true
            // A move can affect both the previous and the new parent.
            owner[change.id]?.let(dirty::add)
            for (parent in change.parents) owner[parent]?.let(dirty::add)
        }
        if (page.next.isNullOrBlank()) {
            val end =
                page.checkpoint?.takeIf { it.isNotBlank() }
                    ?: throw IOException("Incomplete change list. Refresh to retry.")
            return ScanPlan(end, tracked, dirty, inspect || dirty.isNotEmpty(), saved.papersId)
        }
        token = page.next
    }
}
