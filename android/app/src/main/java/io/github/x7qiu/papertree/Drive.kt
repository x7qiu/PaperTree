package io.github.x7qiu.papertree

import java.io.*
import java.security.MessageDigest
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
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
) : ChangeSource {
    companion object {
        const val SCOPE = "https://www.googleapis.com/auth/drive.readonly"
        private val http = OkHttpClient.Builder().followRedirects(false).build()
    }

    private fun <T> get(
        url: HttpUrl,
        changePage: Boolean = false,
        consume: (ResponseBody) -> T,
    ): T {
        val request =
            Request.Builder().url(url).header("Authorization", "Bearer $token").get().build()
        return client.newCall(request).execute().use { response ->
            if (response.code == 401) throw Expired()
            if (changePage && (response.code == 410 || response.code == 400))
                throw InvalidPageToken()
            if (!response.isSuccessful)
                throw IOException("Drive request failed (${response.code}). Retry or check access.")
            consume(requireNotNull(response.body))
        }
    }

    private fun changesUrl() =
        base.newBuilder().removePathSegment(base.pathSize - 1).addPathSegment("changes")

    override fun startToken(): String {
        val url =
            changesUrl()
                .addPathSegment("startPageToken")
                .addQueryParameter("fields", "startPageToken")
                .build()
        return get(url) { JSONObject(it.string()).getString("startPageToken") }
            .takeIf { it.isNotBlank() } ?: throw IOException("Missing Drive change token.")
    }

    override fun changes(token: String): ChangePage {
        val url =
            changesUrl()
                .addQueryParameter("pageToken", token)
                .addQueryParameter("pageSize", "1000")
                .addQueryParameter("spaces", "drive")
                .addQueryParameter("restrictToMyDrive", "true")
                .addQueryParameter("includeRemoved", "true")
                .addQueryParameter(
                    "fields",
                    "nextPageToken,newStartPageToken,changes(fileId,file(parents))",
                )
                .build()
        val data = get(url, changePage = true) { JSONObject(it.string()) }
        val entries = data.getJSONArray("changes")
        val changes =
            List(entries.length()) { i ->
                val item = entries.getJSONObject(i)
                val parents = item.optJSONObject("file")?.optJSONArray("parents")
                DriveChange(
                    item.getString("fileId"),
                    List(parents?.length() ?: 0) { parents!!.getString(it) },
                )
            }
        return ChangePage(
            changes,
            data.optString("nextPageToken"),
            data.optString("newStartPageToken"),
        )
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

    private data class Pending(
        val uuid: String,
        val folder: CloudFile,
        val unchangedIds: List<String>? = null,
    )

    private data class Scanned(val paper: Paper, val tracked: List<String>)

    suspend fun sync(
        source: ReadSource,
        root: String,
        force: Boolean = false,
        report: (String) -> Unit,
    ): Int {
        val saved = if (force) null else dao.checkpoint(root)
        val plan = planScan(source, saved)
        if (!plan.inspect && saved != null && !dao.needsFavorites(root)) {
            if (saved.token != plan.token) dao.save(saved.copy(token = requireNotNull(plan.token)))
            return 0
        }

        // Refresh the authoritative folder list for additions, moves and deletions.
        // Never interpret an unrelated Drive change as an instruction to download a file.
        val (papers, settings) = validate(source, root)
        val raw = source.text(settings)
        val catalog = Catalog.from(raw)
        val grouped =
            source
                .children(papers.id)
                .filter { folder ->
                    folder.folder &&
                        runCatching {
                                UUID.fromString(folder.name).toString().equals(folder.name, true)
                            }
                            .getOrDefault(false)
                }
                .groupBy { it.name.lowercase() }
        val previous = dao.records(root).associateBy { it.key }
        val remap = dao.storedCatalog(root)?.json != raw
        val tracked = mutableMapOf<String, List<String>>()
        val updates = mutableListOf<Paper>()
        val pending = mutableListOf<Pending>()
        for ((uuid, matches) in grouped) {
            val folder = matches.singleOrNull()
            val old = previous["$root:$uuid"]
            val ids = plan.previous[uuid]
            if (folder == null) {
                tracked[uuid] = emptyList()
            } else if (
                old != null &&
                    papers.id == plan.papersId &&
                    uuid !in plan.dirty &&
                    ids?.firstOrNull() == folder.id
            ) {
                if (!old.hidden && old.favorite == null) {
                    pending += Pending(uuid, folder, ids)
                } else {
                    tracked[uuid] = ids
                    if (remap) catalog.project(old).takeIf { it != old }?.let(updates::add)
                }
            } else {
                pending += Pending(uuid, folder)
            }
        }
        // Fetch in parallel, then apply the results and the cursor as one local transaction.
        pending.chunked(4).forEachIndexed { batch, group ->
            report("Reading library · ${batch*4+1} / ${pending.size}")
            val results = coroutineScope {
                group
                    .map { item ->
                        async(Dispatchers.IO) {
                            scanPaper(
                                source,
                                root,
                                catalog,
                                settings,
                                item,
                                previous["$root:${item.uuid}"],
                                force,
                            )
                        }
                    }
                    .awaitAll()
            }
            for ((i, result) in results.withIndex()) {
                val uuid = group[i].uuid
                tracked[uuid] = result?.tracked.orEmpty()
                if (result != null && result.paper != previous[result.paper.key])
                    updates.add(result.paper)
            }
        }
        val removed =
            previous.values
                .filter { !it.hidden && it.key.substringAfter(':') !in grouped }
                .map { it.key }
        val checkpoint =
            plan.token?.let {
                DriveCheckpoint(root, it, papers.id, settings?.id, encodeTracked(tracked))
            }
        currentCoroutineContext().ensureActive()
        dao.applyScan(SavedCatalog(root, raw), updates, removed, checkpoint)
        return tracked.values.count { it.isEmpty() }
    }

    private fun scanPaper(
        source: ReadSource,
        root: String,
        catalog: Catalog,
        settings: CloudFile?,
        item: Pending,
        old: Paper?,
        force: Boolean,
    ): Scanned? {
        val (uuid, folder, unchangedIds) = item
        try {
            // The checkpoint stores metadata.json immediately after the folder ID.
            // On upgrade an unchanged record needs only that file, even if it has notes.
            if (old != null && unchangedIds != null && unchangedIds.size >= 2) {
                val metadata =
                    JSONObject(source.text(CloudFile(unchangedIds[1], "metadata.json", false)))
                require(metadata.getString("id").equals(uuid, true))
                return Scanned(
                    catalog.project(old).copy(favorite = metadata.optBoolean("favorite")),
                    unchangedIds,
                )
            }
            val files = source.children(folder.id)
            val metadata = requireNotNull(files.named("metadata.json"))
            val note = files.named("notes.md")
            val images = files.named("Images")?.takeIf { it.folder }
            val stamp =
                "v2|" +
                    listOfNotNull(settings, metadata, note, images).joinToString("|") {
                        it.id + ":" + it.revision
                    }
            val paper =
                if (!force && old?.favorite != null && !old.hidden && old.stamp == stamp) {
                    // Highlight edits often change just the PDF. The listing already
                    // contains its revision, so no need to fetch notes or metadata.
                    val pdf =
                        old.pdfName
                            .takeIf { it.isNotBlank() }
                            ?.let { files.named(it) }
                            ?.takeUnless { it.folder }
                    old.copy(
                        pdfId = pdf?.id.orEmpty(),
                        revision = pdf?.revision.orEmpty(),
                        sha = pdf?.sha256.orEmpty(),
                    )
                } else {
                    catalog
                        .parse(uuid, source.text(metadata), source.text(note), files, root)
                        .copy(stamp = stamp)
                }
            val ids = mutableListOf(folder.id, metadata.id)
            note?.let { ids += it.id }
            if (paper.pdfId.isNotBlank()) ids += paper.pdfId
            if (images != null) {
                ids += images.id
                if (!paper.hidden && "Images/" in paper.notes)
                    ids += syncImages(source, images, paper, force)
            }
            return Scanned(paper, ids)
        } catch (e: IllegalArgumentException) {
            return null
        } catch (e: org.json.JSONException) {
            return null
        }
    }

    private fun syncImages(
        source: ReadSource,
        images: CloudFile,
        paper: Paper,
        force: Boolean,
    ): List<String> {
        val directory = File(storage, paper.key).apply { mkdirs() }
        val children = source.children(images.id)
        val ids = mutableListOf<String>()
        for (image in children) {
            if (
                image.folder ||
                    !image.name.matches(Regex("[a-zA-Z0-9_-]+[.]png")) ||
                    "Images/${image.name}" !in paper.notes ||
                    children.named(image.name) == null
            )
                continue
            ids += image.id
            val target = File(directory, image.name)
            if (!force && target.isFile && image.sha256.isNotBlank()) {
                val digest = MessageDigest.getInstance("SHA-256")
                target.inputStream().use { stream ->
                    val buffer = ByteArray(65536)
                    while (true) {
                        val n = stream.read(buffer)
                        if (n < 0) break
                        digest.update(buffer, 0, n)
                    }
                }
                val local = digest.digest().joinToString("") { "%02x".format(it) }
                if (local.equals(image.sha256, true)) continue
            }
            val temp = File.createTempFile("img", ".part", directory)
            try {
                temp.outputStream().use { source.read(image, it) }
                check(temp.renameTo(target))
            } finally {
                temp.delete()
            }
        }
        return ids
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
