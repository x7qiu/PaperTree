package io.github.x7qiu.papertree

import java.io.*
import java.security.MessageDigest
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.ResponseBody
import org.json.JSONObject

class Expired : IOException("Reconnect Google Drive to refresh.")

class Paused : IOException("Automatic updates paused until Wi-Fi is available.")

// GET only. The updater uses a separate, explicitly named folder in My Drive.
// File IDs come from Drive listings, never from a link in a note or a PDF.
class Drive(
    private val token: String,
    private val base: HttpUrl = "https://www.googleapis.com/drive/v3/files".toHttpUrl(),
    private val client: OkHttpClient = http,
) : ReadSource {
    companion object {
        const val SCOPE = "https://www.googleapis.com/auth/drive.readonly"
        private val http = OkHttpClient.Builder().followRedirects(false).build()
    }

    private fun <T> get(url: HttpUrl, consume: (ResponseBody) -> T): T {
        val request =
            Request.Builder().url(url).header("Authorization", "Bearer $token").get().build()
        return client.newCall(request).execute().use { response ->
            if (response.code == 401) throw Expired()
            if (!response.isSuccessful)
                throw IOException("Drive request failed (${response.code}). Retry or check access.")
            consume(requireNotNull(response.body))
        }
    }

    override fun children(parent: String) = list(parent, false)

    fun folders(parent: String) = list(parent, true)

    fun updateFolder(): CloudFile? = list("root", true, updatesOnly = true).named(UPDATE_FOLDER)

    private fun list(
        parent: String,
        foldersOnly: Boolean,
        updatesOnly: Boolean = false,
    ): List<CloudFile> {
        require(parent.matches(Regex("[A-Za-z0-9_-]+")))
        val result = mutableListOf<CloudFile>()
        val folder = "application/vnd.google-apps.folder"
        val filter =
            (if (foldersOnly) " and mimeType = '$folder'" else "") +
                (if (updatesOnly) " and name = '$UPDATE_FOLDER'" else "")
        var next = ""
        do {
            val url =
                base
                    .newBuilder()
                    .addQueryParameter("q", "'$parent' in parents and trashed = false$filter")
                    .addQueryParameter(
                        "fields",
                        "nextPageToken,incompleteSearch,files(id,name,mimeType,version,headRevisionId,sha256Checksum,size)",
                    )
                    .addQueryParameter("pageSize", "1000")
                    .apply { if (next.isNotEmpty()) addQueryParameter("pageToken", next) }
                    .build()
            val data = get(url) { JSONObject(it.string()) }
            if (data.optBoolean("incompleteSearch"))
                throw IOException("Incomplete Drive listing. Please retry.")
            next = data.optString("nextPageToken")
            val items = data.getJSONArray("files")
            for (i in 0 until items.length()) {
                val item = items.getJSONObject(i)
                val type = item.getString("mimeType")
                if (type == "application/vnd.google-apps.shortcut") continue
                val sha = item.optString("sha256Checksum")
                result +=
                    CloudFile(
                        item.getString("id"),
                        item.getString("name"),
                        type == folder,
                        sha.ifEmpty {
                            item.optString("headRevisionId").ifEmpty { item.optString("version") }
                        },
                        sha,
                        item.optString("size").toLongOrNull(),
                    )
            }
        } while (next.isNotEmpty())
        return result
    }

    override fun read(file: CloudFile, target: OutputStream, permitted: () -> Boolean) {
        require(!file.folder && file.id.matches(Regex("[A-Za-z0-9_-]+")))
        if (!permitted()) throw Paused()
        get(base.newBuilder().addPathSegment(file.id).addQueryParameter("alt", "media").build()) {
            body ->
            val digest = MessageDigest.getInstance("SHA-256")
            val bytes = ByteArray(65536)
            body.byteStream().use { stream ->
                while (true) {
                    if (!permitted()) throw Paused()
                    val n = stream.read(bytes)
                    if (n < 0) break
                    digest.update(bytes, 0, n)
                    target.write(bytes, 0, n)
                }
            }
            if (
                file.sha256.isNotEmpty() &&
                    !digest
                        .digest()
                        .joinToString("") { "%02x".format(it) }
                        .equals(file.sha256, true)
            )
                throw IOException("The file changed during download. Refresh to retry.")
        }
    }
}

class Synchronizer(private val dao: LibraryDao, private val storage: File) {
    fun validate(source: ReadSource, root: String): Pair<CloudFile, CloudFile?> {
        val listing = source.children(root)
        val papers =
            requireNotNull(listing.named("Papers")?.takeIf { it.folder }) {
                "Choose the PaperTree library folder containing Papers."
            }
        return papers to listing.named("Library.json")
    }

    // Read all pages before inferring a removal. Never infer deletion from a bad record.
    suspend fun sync(source: ReadSource, root: String, report: (String) -> Unit): Int {
        val (papers, settings) = validate(source, root)
        val raw = source.text(settings)
        val catalog = Catalog.from(raw)
        val folders =
            source.children(papers.id).filter {
                it.folder &&
                    runCatching { UUID.fromString(it.name).toString().equals(it.name, true) }
                        .getOrDefault(false)
            }
        val grouped = folders.groupBy { it.name.lowercase() }
        val previous = dao.records(root).associateBy { it.key }
        var skipped = 0
        fun importOne(uuid: String, matches: List<CloudFile>): Boolean {
            val key = "$root:$uuid"
            if (matches.size != 1) {
                return false
            }
            val files = source.children(matches.single().id)
            try {
                val metadata = requireNotNull(files.named("metadata.json"))
                val note = files.named("notes.md")
                val images = files.named("Images")?.takeIf { it.folder }
                val stamp =
                    // v1 cached names only. Refresh each old record once to recover its IDs.
                    "v2|" +
                        listOfNotNull(settings, metadata, note, images).joinToString("|") {
                            it.id + ":" + it.revision
                        }
                val old = previous[key]
                val pdf = old?.pdfName?.takeIf { it.isNotBlank() }?.let { files.named(it) }
                if (
                    old != null &&
                        !old.hidden &&
                        old.stamp == stamp &&
                        pdf?.id.orEmpty() == old.pdfId &&
                        pdf?.revision.orEmpty() == old.revision &&
                        images == null
                )
                    return true
                val paper =
                    catalog
                        .parse(uuid, source.text(metadata), source.text(note), files, root)
                        .copy(stamp = stamp)
                if (images != null && !paper.hidden && "Images/" in paper.notes)
                    syncImages(source, images, paper)
                dao.update(paper)
            } catch (e: IllegalArgumentException) {
                return false
            } catch (e: org.json.JSONException) {
                return false
            }
            return true
        }
        // Bound simultaneous requests, report progress once per group, and
        // stop before the removal pass if Drive returns an incomplete list.
        grouped.entries.chunked(4).forEachIndexed { batch, group ->
            report("Reading library · ${batch * 4 + 1} / ${grouped.size}")
            val results = coroutineScope {
                group
                    .map { (uuid, matches) -> async(Dispatchers.IO) { importOne(uuid, matches) } }
                    .awaitAll()
            }
            skipped += results.count { !it }
        }
        previous.keys.filter { it.substringAfter(':') !in grouped }.forEach { dao.hide(it) }
        dao.save(SavedCatalog(root, raw))
        return skipped
    }

    private fun syncImages(source: ReadSource, images: CloudFile, paper: Paper) {
        val directory = File(storage, paper.key).apply { mkdirs() }
        val children = source.children(images.id)
        for (image in children) {
            if (
                image.folder ||
                    !image.name.matches(Regex("[a-zA-Z0-9_-]+[.]png")) ||
                    "Images/${image.name}" !in paper.notes ||
                    children.named(image.name) == null
            )
                continue
            val target = File(directory, image.name)
            if (target.exists()) continue // Mac image filenames are immutable UUIDs.
            val temp = File.createTempFile("img", ".part", directory)
            try {
                temp.outputStream().use { source.read(image, it) }
                check(temp.renameTo(target))
            } finally {
                temp.delete()
            }
        }
    }

    // Only missing files belong to Download All. Existing copies keep their
    // normal revision and Wi-Fi update policy.
    fun missingPdfs(root: String): List<Paper> {
        val saved = dao.savedFor(root).associateBy { it.paperKey }
        return dao.records(root)
            .filter { paper ->
                !paper.hidden &&
                    paper.pdfId.isNotBlank() &&
                    saved[paper.key]?.let { File(storage, it.path).isFile } != true
            }
            .sortedBy { it.title.lowercase() }
    }

    fun download(source: ReadSource, paper: Paper, permitted: () -> Boolean) {
        require(paper.pdfId.isNotEmpty())
        if (!permitted()) throw Paused()
        val previous = dao.download(paper.key)
        storage.mkdirs()
        val temp = File.createTempFile("pdf", ".part", storage)
        val target = File(storage, "${UUID.randomUUID()}.pdf")
        try {
            temp.outputStream().use { source.read(paper.file(), it, permitted) }
            val indexed = extractPages(temp, paper.key, permitted)
            if (!permitted()) throw Paused()
            check(temp.renameTo(target)) { "Could not store PDF. Check available storage." }
            dao.replace(
                Download(paper.key, target.name, paper.version(), indexed.first),
                indexed.second,
            )
        } catch (e: Exception) {
            target.delete()
            throw e
        } finally {
            temp.delete()
        }
        previous?.let { File(storage, it.path).delete() }
    }

    fun remove(key: String) {
        val old = dao.download(key) ?: return
        dao.remove(key)
        File(storage, old.path).delete()
    }
}
