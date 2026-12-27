package io.github.x7qiu.papertree

import android.app.Application
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import androidx.compose.runtime.*
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import androidx.room.Room
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import java.io.File
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

data class OpenPaper(val paper: Paper, val download: Download, val page: Int)

data class NoteVisit(val key: String, val jump: Backlink? = null)

enum class RefreshMode {
    Automatic,
    Changes,
    Full,
}

internal fun refreshDue(lastSuccess: Long, now: Long): Boolean =
    lastSuccess <= 0 || now < lastSuccess || now - lastSuccess >= 5 * 60_000L

enum class Appearance {
    System,
    Light,
    Dark,
}

data class FolderScreen(val path: List<CloudFile>, val folders: List<CloudFile>)

@OptIn(ExperimentalCoroutinesApi::class)
class ReaderModel(app: Application) : AndroidViewModel(app) {
    private val prefs = app.getSharedPreferences("settings", 0)
    private val network = requireNotNull(app.getSystemService(ConnectivityManager::class.java))
    val files = File(app.noBackupFilesDir, "reader")
    private val db = Room.databaseBuilder(app, LibraryDb::class.java, "reader.db").build()
    private val dao = db.dao()
    private val sync = Synchronizer(dao, files)
    private val jobs = Mutex()
    private val root = MutableStateFlow(prefs.getString("root", "").orEmpty())
    val rootId = root.asStateFlow()
    // A returning screen can draw the last Room snapshot without waiting for Google.
    val papers =
        root
            .flatMapLatest { dao.visible(it) }
            .stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())
    val downloads = dao.downloads()
    val recent = dao.progress()
    val browse =
        root
            .flatMapLatest { id ->
                combine(dao.visible(id), dao.catalog(id), dao.downloads()) { records, catalog, _ ->
                        records to catalog
                    }
                    .mapLatest { (records, catalog) ->
                        delay(90) // Group the many individual record changes from a refresh.
                        val model = Catalog.from(catalog?.json.orEmpty())
                        BrowseIndex.build(model, records) { expression, kinds ->
                            dao.matchingKeys(id, expression, kinds).toSet()
                        }
                    }
                    .onStart { emit(BrowseIndex.empty) }
                    .flowOn(Dispatchers.IO)
            }
            .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), BrowseIndex.empty)

    var appearance by
        mutableStateOf(
            Appearance.entries.firstOrNull { it.name == prefs.getString("appearance", null) }
                ?: Appearance.System
        )
        private set

    fun chooseAppearance(value: Appearance) {
        appearance = value
        prefs.edit().putString("appearance", value.name).apply()
    }

    val noteTabs = mutableStateListOf<NoteVisit>()
    var previewKey by mutableStateOf<String?>(null)

    fun showNote(key: String, jump: Backlink? = null) {
        previewKey = null
        noteTabs.removeAll { it.key == key }
        noteTabs.add(NoteVisit(key, jump))
    }

    fun closeNote() {
        if (noteTabs.isNotEmpty()) noteTabs.removeAt(noteTabs.lastIndex)
    }

    fun showPDF(paper: Paper, download: Download?, progress: Progress?) {
        previewKey = null
        if (open?.paper?.key == paper.key) {
            noteTabs.clear()
        } else if (download != null) readSaved(paper, download, progress?.page ?: 1)
        else read(paper)
    }

    val googleRoot = CloudFile("root", "My Drive", true)
    var folder by mutableStateOf<FolderScreen?>(null)
    var open by mutableStateOf<OpenPaper?>(null)
    var updatingKey by mutableStateOf<String?>(null)
        private set

    var refreshing by mutableStateOf(false)
        private set

    var refreshLabel by mutableStateOf("")
        private set

    private var requestedRefresh = RefreshMode.Changes
    val shouldConnectOnStart: Boolean
        get() = !refreshing && (client == null || refreshDue(lastSync, System.currentTimeMillis()))

    var busy by mutableStateOf("")
    var message by mutableStateOf("")
    var needsLogin by mutableStateOf(false)
    @Volatile var foreground = false
    private var client: Drive? = null
    var query by mutableStateOf("")
    var scope by mutableStateOf("")
    var filter by mutableStateOf("")
    var tab by mutableIntStateOf(0)
    var selected by mutableStateOf<String?>(null)
    var lastSync by mutableLongStateOf(prefs.getLong("synced", 0))
    internal val updater = AppUpdater(app, viewModelScope)
    private var requestedUpdate = false
    private var requestedBrowse = false

    init {
        PDFBoxResourceLoader.init(app)
    }

    fun search(q: String, scope: String): Flow<List<Hit>> {
        val expression = searchExpression(q)
        return if (expression.isBlank()) flowOf(emptyList()) else dao.matches(expression, scope)
    }

    fun highlights(key: String) = dao.highlights(key)

    fun wifi(): Boolean {
        val caps = network.getNetworkCapabilities(network.activeNetwork) ?: return false
        return caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) &&
            caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) &&
            !caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)
    }

    private fun job(label: String, block: suspend () -> Unit): Job =
        viewModelScope.launch {
            jobs.withLock {
                busy = label
                message = ""
                try {
                    block()
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Paused) {
                    message = "PDF updates paused. Waiting for Wi-Fi."
                } catch (_: Expired) {
                    needsLogin = true
                    client = null
                    message = "Reconnect Drive to continue."
                } catch (_: java.net.UnknownHostException) {
                    message = "Offline · Saved papers are still available."
                } catch (e: Exception) {
                    message = e.message?.take(180) ?: "Could not finish. Please retry."
                } finally {
                    busy = ""
                }
            }
        }

    internal var batch by mutableStateOf<BatchProgress?>(null)
        private set

    private var bulkJob: Job? = null

    fun cancelDownloads() {
        bulkJob?.cancel()
    }

    fun downloadAll(wifiOnly: Boolean) {
        if (busy.isNotEmpty() || root.value.isBlank()) return
        val library = root.value
        bulkJob =
            job("Preparing offline copies") {
                val queue = withContext(Dispatchers.IO) { sync.missingPdfs(library) }
                if (queue.isEmpty()) {
                    message = "All available PDFs are saved on this device."
                    return@job
                }
                val drive = client ?: throw Expired()
                try {
                    val result =
                        downloadMissing(drive, sync, queue, { !wifiOnly || wifi() }) { batch = it }
                    val saved = if (result.saved == 1) "1 PDF" else "${result.saved} PDFs"
                    message =
                        if (result.failed == 0) "Saved $saved for offline reading."
                        else
                            "Saved $saved. ${result.failed} failed. Tap Download All to retry missing files."
                } catch (e: CancellationException) {
                    message = "Download cancelled. Completed PDFs are still available."
                    throw e
                } catch (_: Paused) {
                    message = "Wi-Fi unavailable. Tap Download All again to resume on Wi-Fi."
                } finally {
                    batch = null
                }
            }
    }

    fun beginAuthorization(
        browse: Boolean,
        update: Boolean = false,
        refreshMode: RefreshMode = RefreshMode.Changes,
    ) {
        requestedRefresh = refreshMode
        requestedUpdate = update
        if (update) updater.begin()
        requestedBrowse = browse
    }

    fun authorized(token: String) {
        if (requestedUpdate) {
            updater.check(Drive(token))
            return
        }
        client = Drive(token)
        needsLogin = false
        if (requestedBrowse || root.value.isEmpty()) browse(listOf(googleRoot))
        else if (
            requestedRefresh != RefreshMode.Automatic ||
                refreshDue(lastSync, System.currentTimeMillis())
        ) {
            refresh(requireNotNull(client), requestedRefresh)
        } else resumeUpdates()
    }

    fun failedAuth() {
        if (requestedUpdate) {
            if (updater.state == UpdateState.Authorizing)
                updater.fail("Google Drive authorization was cancelled or unavailable.")
            return
        }
        needsLogin = true
        message = "Drive access unavailable. Reconnect to refresh or continue offline."
    }

    fun browse(path: List<CloudFile>) {
        job("Loading folders") {
            val drive = client ?: throw Expired()
            val rows =
                withContext(Dispatchers.IO) {
                    drive.folders(path.last().id).sortedBy { it.name.lowercase() }
                }
            folder = FolderScreen(path, rows)
        }
    }

    fun choose() {
        val id = folder?.path?.lastOrNull()?.id ?: return
        job("Checking library") {
            val drive = client ?: throw Expired()
            withContext(Dispatchers.IO) { sync.validate(drive, id) }
            if (root.value != id) {
                root.value = id
                noteTabs.clear()
                previewKey = null
                lastSync = 0
                prefs.edit().putString("root", id).remove("synced").apply()
                query = ""
                scope = ""
                filter = ""
                tab = 0
                selected = null
            }
            folder = null
            refresh(drive, RefreshMode.Changes)
        }
    }

    // Catalog I/O is independent of foreground file jobs. Do not make an
    // already-saved paper, a search result or a note wait behind a Drive scan.
    internal fun refresh(source: ReadSource, mode: RefreshMode) {
        if (refreshing || folder != null || root.value.isBlank()) return
        val library = root.value
        val full = mode == RefreshMode.Full
        if (mode != RefreshMode.Automatic) message = ""
        refreshing = true
        refreshLabel =
            when {
                full -> "Full refresh"
                mode == RefreshMode.Automatic && lastSync > 0 -> ""
                else -> "Checking for changes"
            }
        viewModelScope.launch {
            try {
                val skipped =
                    withContext(Dispatchers.IO) {
                        sync.sync(source, library, force = full) { label ->
                            if (mode != RefreshMode.Automatic || lastSync == 0L) {
                                launch(Dispatchers.Main.immediate) { refreshLabel = label }
                            }
                        }
                    }
                if (library != root.value) return@launch
                lastSync = System.currentTimeMillis()
                prefs.edit().putLong("synced", lastSync).apply()
                if (skipped > 0)
                    message =
                        "Skipped $skipped incomplete or duplicate records. Check the library on your Mac."
                else if (full) message = "Full refresh complete."
            } catch (e: CancellationException) {
                throw e
            } catch (_: Expired) {
                needsLogin = true
                client = null
                message = "Reconnect Drive to refresh. Saved papers are available offline."
                return@launch
            } catch (e: Exception) {
                message =
                    if (e is java.net.UnknownHostException || e is java.net.SocketTimeoutException)
                        "Offline · Showing the saved library."
                    else e.message?.take(180) ?: "Refresh failed. Showing the saved library."
                return@launch
            } finally {
                refreshing = false
                refreshLabel = ""
            }
            resumeUpdates()
        }
    }

    fun resumeUpdates() {
        val drive = client ?: return
        if (!foreground || !wifi() || refreshing || busy.isNotEmpty() || root.value.isBlank())
            return
        val library = root.value
        viewModelScope.launch {
            val updates = withContext(Dispatchers.IO) { dao.staleDownloads(library) }
            if (
                updates.isNotEmpty() &&
                    library == root.value &&
                    busy.isEmpty() &&
                    !refreshing &&
                    foreground
            ) {
                job("Checking downloads") { updateSaved(drive, updates) }
            }
        }
    }

    private suspend fun updateSaved(drive: Drive, updates: List<Paper>) {
        var failed = 0
        for (paper in updates) {
            if (!foreground || !wifi()) break
            if (open?.paper?.key == paper.key) continue
            updatingKey = paper.key
            busy = "Updating · ${paper.title}"
            try {
                withContext(Dispatchers.IO) { sync.download(drive, paper) { foreground && wifi() } }
            } catch (e: Expired) {
                throw e
            } catch (e: Paused) {
                throw e
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                failed++
            } finally {
                updatingKey = null
            }
        }
        if (failed > 0)
            message = "Couldn't update $failed PDFs. Previous downloads are still available."
    }

    // Keep offline reading independent of a long catalog refresh. The updater
    // skips any open paper and won't swap out the file being displayed.
    fun readSaved(paper: Paper, download: Download, page: Int) {
        if (updatingKey != paper.key && File(files, download.path).isFile) {
            noteTabs.clear()
            open = OpenPaper(paper, download, page.coerceIn(1, download.count))
        } else if (busy.isEmpty()) read(paper, page)
    }

    fun read(paper: Paper, target: Int = 0, update: Boolean = false) {
        job("Opening PDF") {
            val saved = withContext(Dispatchers.IO) { dao.download(paper.key) }
            if (saved == null || !File(files, saved.path).isFile || update) {
                val drive = client ?: throw Expired()
                busy = "Downloading and indexing · ${paper.title}"
                withContext(Dispatchers.IO) { sync.download(drive, paper) { true } }
            }
            val next =
                withContext(Dispatchers.IO) {
                    val d = requireNotNull(dao.download(paper.key))
                    val page =
                        (if (target > 0) target else dao.last(paper.key)?.page ?: 1).coerceIn(
                            1,
                            d.count,
                        )
                    OpenPaper(paper, d, page)
                }
            noteTabs.clear()
            open = next
        }
    }

    private val positionLock = Mutex()

    fun rememberPage(key: String, page: Int) {
        viewModelScope.launch {
            positionLock.withLock {
                withContext(Dispatchers.IO) {
                    dao.save(Progress(key, page, System.currentTimeMillis()))
                }
            }
        }
    }

    fun closeReader() {
        open = null
        resumeUpdates()
    }

    override fun onCleared() {
        super.onCleared()
        db.close()
    }

    fun remove(paper: Paper) {
        job("Removing local copy") { withContext(Dispatchers.IO) { sync.remove(paper.key) } }
    }
}
