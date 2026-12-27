package io.github.x7qiu.papertree

import androidx.room.*
import java.util.UUID
import org.json.JSONArray
import org.json.JSONObject

data class CloudFile(
    val id: String,
    val name: String,
    val folder: Boolean,
    val revision: String = "",
    val sha256: String = "",
    val size: Long? = null,
)

interface ReadSource {
    fun children(parent: String): List<CloudFile>

    fun read(file: CloudFile, target: java.io.OutputStream, permitted: () -> Boolean = { true })
}

fun ReadSource.text(file: CloudFile?) =
    if (file == null) ""
    else java.io.ByteArrayOutputStream().apply { read(file, this) }.toString("UTF-8")

fun List<CloudFile>.named(name: String): CloudFile? {
    val found = filter { it.name == name }
    require(found.size <= 1) { "Multiple files named $name. Resolve the duplicate on the Mac." }
    return found.firstOrNull()
}

private fun JSONArray?.strings() = List(this?.length() ?: 0) { this!!.getString(it) }

private fun JSONObject?.entries(): Map<String, String> =
    this?.keys()?.asSequence()?.associateWith { getString(it) }.orEmpty()

data class Catalog(
    val folders: Map<String, String>,
    val aliases: Map<String, String>,
    val parents: Map<String, String>,
    val tree: List<CollectionNode>,
    val tagNames: List<String>,
    val colors: Map<String, Int>,
) {
    fun parse(
        folder: String,
        json: String,
        notes: String,
        files: List<CloudFile>,
        root: String,
    ): Paper {
        val m = JSONObject(json)
        val id = m.getString("id")
        require(UUID.fromString(id).toString().equals(folder, true) && id.equals(folder, true))
        val filename = m.optString("file")
        require(filename.isEmpty() || (filename.endsWith(".pdf", true) && '/' !in filename))
        val pdf = if (filename.isEmpty()) null else files.named(filename)?.takeUnless { it.folder }
        val venue = m.optString("venue")
        val tags = m.optJSONArray("tags").strings().distinct().sortedBy { it.lowercase() }
        val ids = m.optJSONArray("collections").strings().map { it.lowercase() }.distinct()
        return project(
            Paper(
                collectionIds = ids.joinToString("\n"),
                key = "$root:${id.lowercase()}",
                root = root,
                title = m.optString("title").ifBlank { "Untitled" },
                authors = m.optString("authors"),
                year = m.optString("year"),
                venue = venue,
                summary = m.optString("abstract"),
                tags = tags.joinToString("\n"),
                notes = notes,
                hidden = m.optBoolean("trashed"),
                favorite = m.optBoolean("favorite"),
                pdfId = pdf?.id.orEmpty(),
                pdfName = filename,
                revision = pdf?.revision.orEmpty(),
                sha = pdf?.sha256.orEmpty(),
            )
        )
    }

    // Folder names, tag ancestry and venue aliases can change without any change
    // to the per-paper metadata files. Recompute these fields from local IDs.
    fun project(paper: Paper): Paper {
        val tags = paper.tags.lines().filter(String::isNotBlank)
        val ancestorTags = mutableSetOf<String>()
        tags.forEach { tag ->
            var parent = parents[tag.lowercase()]
            while (parent != null && ancestorTags.add(parent)) parent = parents[parent.lowercase()]
        }
        return paper.copy(
            displayVenue = aliases[paper.venue.lowercase()] ?: paper.venue,
            ancestors = ancestorTags.joinToString("\n"),
            collections = paper.collectionIds.lines().mapNotNull { folders[it] }.joinToString("\n"),
        )
    }

    companion object {
        fun from(raw: String): Catalog {
            val obj = JSONObject(raw.ifBlank { "{}" })
            val tree = mutableListOf<CollectionNode>()
            val list = obj.optJSONArray("folders")
            for (i in 0 until (list?.length() ?: 0)) {
                val f = list!!.getJSONObject(i)
                tree +=
                    CollectionNode(
                        f.getString("id").lowercase(),
                        f.getString("name"),
                        if (f.isNull("parent")) null else f.getString("parent").lowercase(),
                        f.optJSONObject("rule")?.let { SmartRule.from(it) },
                    )
            }
            val tagNames = mutableListOf<String>()
            val parents = mutableMapOf<String, String>()
            val tags = obj.optJSONObject("tagNodes")
            tags?.keys()?.forEach { key ->
                val node = tags.getJSONObject(key)
                tagNames += node.getString("name")
                node
                    .optString("parent")
                    .takeIf { !node.isNull("parent") && it.isNotBlank() }
                    ?.let {
                        parents[node.getString("name").lowercase()] =
                            tags.optJSONObject(it)?.optString("name") ?: it
                    }
            }
            return Catalog(
                tree.filter { it.rule == null }.associate { it.id to it.name },
                obj.optJSONObject("venueAliases").entries().mapKeys { it.key.lowercase() },
                parents,
                tree,
                tagNames,
                obj.optJSONObject("colors")
                    ?.let { slots -> slots.keys().asSequence().associateWith { slots.optInt(it) } }
                    .orEmpty(),
            )
        }
    }
}

@Entity data class SavedCatalog(@PrimaryKey val root: String, val json: String)

@Entity
data class Paper(
    @PrimaryKey val key: String,
    val root: String,
    val title: String,
    val authors: String = "",
    val year: String = "",
    val venue: String = "",
    val displayVenue: String = "",
    val summary: String = "",
    val tags: String = "",
    val ancestors: String = "",
    val collections: String = "",
    @ColumnInfo(defaultValue = "''") val collectionIds: String = "",
    val notes: String = "",
    val hidden: Boolean = false,
    val pdfId: String = "",
    val pdfName: String = "",
    val revision: String = "",
    val sha: String = "",
    val stamp: String = "",
    // null only for older cached rows until the first successful metadata refresh.
    val favorite: Boolean? = null,
) {
    fun metadata() =
        listOf(title, authors, year, venue, displayVenue, summary, tags, ancestors, collections)
            .joinToString(" ")

    fun file() = CloudFile(pdfId, pdfName, false, revision, sha)

    fun version() = "$pdfId:$revision"
}

@Entity
data class Download(
    @PrimaryKey val paperKey: String,
    val path: String,
    val version: String,
    val count: Int,
)

@Entity data class Progress(@PrimaryKey val paperKey: String, val page: Int, val opened: Long)

@Fts4(tokenizer = FtsOptions.TOKENIZER_UNICODE61)
@Entity
data class Passage(val paperKey: String, val position: Int, val kind: String, val body: String)

data class Hit(val paperKey: String, val position: Int, val kind: String, val body: String)

fun searchExpression(input: String): String =
    Regex("[\\p{L}\\p{N}]+").findAll(input).take(16).joinToString(" ") { "\"" + it.value + "*\"" }

@Dao
interface LibraryDao {
    @Query("SELECT * FROM DriveCheckpoint WHERE root=:root")
    fun checkpoint(root: String): DriveCheckpoint?

    @Insert(onConflict = OnConflictStrategy.REPLACE) fun save(checkpoint: DriveCheckpoint)

    @Query("DELETE FROM DriveCheckpoint WHERE root=:root") fun clearCheckpoint(root: String)

    @Query("SELECT * FROM SavedCatalog WHERE root=:root")
    fun storedCatalog(root: String): SavedCatalog?

    // A failed write or interrupted scan cannot advance the token beyond its records.
    @Transaction
    fun applyScan(
        catalog: SavedCatalog,
        changes: List<Paper>,
        removed: List<String>,
        checkpoint: DriveCheckpoint?,
    ) {
        for (paper in changes) update(paper)
        for (key in removed) hide(key)
        if (storedCatalog(catalog.root) != catalog) save(catalog)
        if (checkpoint != null) save(checkpoint) else clearCheckpoint(catalog.root)
    }

    @Query(
        "SELECT p.* FROM Paper p INNER JOIN Download d ON p.`key`=d.paperKey WHERE p.root=:root AND p.hidden=0 AND p.pdfId!='' AND d.version != (p.pdfId || ':' || p.revision)"
    )
    fun staleDownloads(root: String): List<Paper>

    @Insert(onConflict = OnConflictStrategy.REPLACE) fun save(catalog: SavedCatalog)

    @Query("SELECT * FROM SavedCatalog WHERE root=:root")
    fun catalog(root: String): kotlinx.coroutines.flow.Flow<SavedCatalog?>

    @Query(
        "SELECT DISTINCT paperKey FROM Passage WHERE body MATCH :expression AND kind IN (:kinds) AND paperKey IN (SELECT `key` FROM Paper WHERE root=:root AND hidden=0)"
    )
    fun matchingKeys(root: String, expression: String, kinds: List<String>): List<String>

    @Query("SELECT * FROM Paper WHERE root=:root AND hidden=0 ORDER BY title COLLATE NOCASE")
    fun visible(root: String): kotlinx.coroutines.flow.Flow<List<Paper>>

    @Query("SELECT EXISTS(SELECT 1 FROM Paper WHERE root=:root AND hidden=0 AND favorite IS NULL)")
    fun needsFavorites(root: String): Boolean

    @Query("SELECT * FROM Paper WHERE root=:root") fun records(root: String): List<Paper>

    @Query("SELECT * FROM Paper WHERE `key`=:key") fun record(key: String): Paper?

    @Query("SELECT * FROM Download WHERE paperKey IN (SELECT `key` FROM Paper WHERE root=:root)")
    fun savedFor(root: String): List<Download>

    @Query("SELECT * FROM Download") fun downloads(): kotlinx.coroutines.flow.Flow<List<Download>>

    @Query("SELECT * FROM Download WHERE paperKey=:key") fun download(key: String): Download?

    @Query("SELECT * FROM Progress ORDER BY opened DESC")
    fun progress(): kotlinx.coroutines.flow.Flow<List<Progress>>

    @Query("SELECT * FROM Progress WHERE paperKey=:key") fun last(key: String): Progress?

    @Query(
        "SELECT paperKey,position,kind,substr(body,1,160) AS body FROM Passage WHERE body MATCH :expr AND (:scope='' OR kind=:scope) ORDER BY position"
    )
    fun matches(expr: String, scope: String): kotlinx.coroutines.flow.Flow<List<Hit>>

    @Query(
        "SELECT paperKey, position, kind, body FROM Passage WHERE paperKey=:key AND kind='Highlights' ORDER BY position"
    )
    fun highlights(key: String): kotlinx.coroutines.flow.Flow<List<Hit>>

    @Query("DELETE FROM Passage WHERE paperKey=:key AND position=0") fun clearDetails(key: String)

    @Query("DELETE FROM Passage WHERE paperKey=:key AND position>0") fun clearPages(key: String)

    @Query("DELETE FROM Download WHERE paperKey=:key") fun forget(key: String)

    @Query("UPDATE Paper SET hidden=1 WHERE `key`=:key") fun hide(key: String)

    @Insert(onConflict = OnConflictStrategy.REPLACE) fun save(paper: Paper)

    @Insert(onConflict = OnConflictStrategy.REPLACE) fun save(download: Download)

    @Insert(onConflict = OnConflictStrategy.REPLACE) fun save(progress: Progress)

    @Insert fun index(rows: List<Passage>)

    @Transaction
    fun update(p: Paper) {
        save(p)
        clearDetails(p.key)
        if (!p.hidden)
            index(
                listOf(
                    Passage(p.key, 0, "Details", p.metadata()),
                    Passage(p.key, 0, "Notes", p.notes),
                )
            )
    }

    @Transaction
    fun replace(d: Download, rows: List<Passage>) {
        clearPages(d.paperKey)
        index(rows)
        save(d)
    }

    @Transaction
    fun remove(key: String) {
        clearPages(key)
        forget(key)
    }
}

@Database(
    entities =
        [
            Paper::class,
            Download::class,
            Progress::class,
            Passage::class,
            SavedCatalog::class,
            DriveCheckpoint::class,
        ],
    version = 4,
    autoMigrations =
        [
            AutoMigration(from = 1, to = 2),
            AutoMigration(from = 2, to = 3),
            AutoMigration(from = 3, to = 4),
        ],
)
abstract class LibraryDb : RoomDatabase() {
    abstract fun dao(): LibraryDao
}
