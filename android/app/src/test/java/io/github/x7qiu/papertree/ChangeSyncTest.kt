package io.github.x7qiu.papertree

import androidx.room.Room
import java.io.File
import java.io.IOException
import java.io.OutputStream
import java.util.Collections
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.junit.*
import org.junit.Assert.*
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class ChangeSyncTest {
    private val context
        get() = RuntimeEnvironment.getApplication()

    private lateinit var db: LibraryDb
    private val dao
        get() = db.dao()

    private val sync
        get() = Synchronizer(dao, File(context.filesDir, "library"))

    private val drive = FakeDrive()
    private val a = "11111111-AAAA-AAAA-AAAA-000000000001"
    private val b = "22222222-BBBB-BBBB-BBBB-000000000002"
    private val key = "root:${a.lowercase()}"

    private class FakeDrive : ChangeSource {
        val log = Collections.synchronizedList(mutableListOf<String>())
        val tree = mutableMapOf<String, List<CloudFile>>()
        val content = mutableMapOf<String, String>()
        val pages = mutableMapOf<String, ChangePage>()
        var invalid = false
        var start = "initial"
        var fail: String? = null

        override fun startToken(): String {
            log += "start"
            return start
        }

        override fun changes(token: String): ChangePage {
            log += "changes:$token"
            if (invalid) throw InvalidPageToken()
            return pages.getValue(token)
        }

        override fun children(parent: String): List<CloudFile> {
            log += "list:$parent"
            if (fail == parent) throw IOException("offline")
            return tree.getValue(parent)
        }

        override fun read(file: CloudFile, target: OutputStream, permitted: () -> Boolean) {
            log += "read:${file.id}"
            if (file.id == fail) throw IOException("offline")
            target.write(content.getValue(file.id).toByteArray())
        }

        fun add(id: String, uuid: String) {
            tree["papers"] = tree.getValue("papers") + CloudFile(id, uuid, true)
            tree[id] =
                listOf(
                    CloudFile("m$id", "metadata.json", false, "1"),
                    CloudFile("p$id", "paper.pdf", false, "1"),
                )
            content["m$id"] =
                """{"id":"$uuid","title":"Sample $id","file":"paper.pdf","collections":["c"],"tags":["DNS"]}"""
        }

        fun page(vararg changes: DriveChange) {
            pages["initial"] = ChangePage(changes.toList(), null, "done")
            log.clear()
        }
    }

    @Before
    fun setup() {
        db =
            Room.inMemoryDatabaseBuilder(context, LibraryDb::class.java)
                .allowMainThreadQueries()
                .build()
        drive.tree["root"] =
            listOf(
                CloudFile("papers", "Papers", true),
                CloudFile("settings", "Library.json", false, "1"),
            )
        drive.tree["papers"] = emptyList()
        drive.content["settings"] = """{"folders":[{"name":"Original","id":"c"}]}"""
        drive.add("a", a)
        drive.add("b", b)
    }

    @After
    fun close() {
        db.close()
    }

    private suspend fun initial() {
        assertEquals(0, sync.sync(drive, "root") {})
        assertEquals("start", drive.log.first())
        assertEquals("initial", dao.checkpoint("root")!!.token)
        drive.log.clear()
    }

    @Test
    fun upgradeLoadsStarsWithoutRefetchingNotesOrPdfsAndResumesIncrementalSync() = runBlocking {
        drive.tree["a"] = drive.tree.getValue("a") + CloudFile("n", "notes.md", false)
        drive.content["n"] = "Offline note"
        drive.content["ma"] = """{"id":"$a","file":"paper.pdf","favorite":true}"""
        initial()
        val paper = dao.record(key)!!
        assertEquals(true, paper.favorite)
        assertEquals(false, dao.record("root:${b.lowercase()}")!!.favorite)
        dao.save(paper.copy(favorite = null))
        val download = Download(key, "local.pdf", paper.version(), 8)
        dao.save(download)
        dao.save(Progress(key, 5, 1000))
        drive.page()
        sync.sync(drive, "root") {}
        assertEquals(listOf("read:ma"), drive.log.filter { it.startsWith("read:m") })
        assertFalse("list:a" in drive.log || "read:n" in drive.log || "read:pa" in drive.log)
        assertEquals(paper, dao.record(key))
        assertEquals(download, dao.download(key))
        assertEquals(5, dao.last(key)?.page)
        assertFalse(dao.needsFavorites("root"))
        drive.pages["done"] = ChangePage(emptyList(), null, "next")
        drive.log.clear()
        sync.sync(drive, "root") {}
        assertEquals(listOf("changes:done"), drive.log)
        drive.pages["next"] = ChangePage(listOf(DriveChange("ma", listOf("a"))), null, "last")
        drive.tree["a"] =
            drive.tree.getValue("a").map { if (it.id == "ma") it.copy(revision = "2") else it }
        drive.content["ma"] = """{"id":"$a","file":"paper.pdf","favorite":false}"""
        sync.sync(drive, "root") {}
        assertEquals(false, dao.record(key)!!.favorite)
        assertEquals(download, dao.download(key))
    }

    @Test
    fun unchangedAndUnrelatedChangesDoNotListOrReadAnyFiles() = runBlocking {
        initial()
        drive.page(
            DriveChange("unrelated", listOf("otherFolder")),
            DriveChange("gone", emptyList()),
        )
        sync.sync(drive, "root") {}
        assertEquals(listOf("changes:initial"), drive.log)
        assertEquals("done", dao.checkpoint("root")!!.token)
        assertFalse(dao.checkpoint("root")!!.tracked.contains("unrelated"))
        drive.pages["done"] = ChangePage(emptyList(), null, "done")
        drive.log.clear()
        sync.sync(drive, "root") {}
        assertEquals(listOf("changes:done"), drive.log)
    }

    @Test
    fun paginateAndRecheckOnlyAffectedPapers() = runBlocking {
        initial()
        drive.pages["initial"] = ChangePage(emptyList(), "second", null)
        drive.pages["second"] = ChangePage(listOf(DriveChange("note", listOf("a"))), null, "end")
        drive.tree["a"] = drive.tree.getValue("a") + CloudFile("note", "notes.md", false, "note1")
        drive.content["note"] = "New note"
        sync.sync(drive, "root") {}
        assertTrue("list:a" in drive.log)
        assertFalse("list:b" in drive.log)
        assertEquals("New note", dao.record(key)?.notes)
        assertEquals("end", dao.checkpoint("root")?.token)
        drive.log.clear()
        drive.pages["end"] = ChangePage(listOf(DriveChange("note", emptyList())), null, "next")
        drive.tree["a"] = drive.tree.getValue("a").filter { it.id != "note" }
        sync.sync(drive, "root") {}
        assertEquals("", dao.record(key)?.notes)
        assertTrue(dao.matches(searchExpression("New"), "Notes").first().isEmpty())
    }

    @Test
    fun movesAndDeletionsIncludeOldOwnersAndPreserveOfflineState() = runBlocking {
        initial()
        dao.save(Download(key, "local.pdf", "pa:1", 7))
        dao.save(Progress(key, 6, 42))
        drive.tree["a"] = drive.tree.getValue("a").filter { it.id != "pa" }
        drive.tree["b"] =
            drive.tree.getValue("b").filter { it.id != "pb" } +
                CloudFile("pa", "paper.pdf", false, "2")
        drive.page(DriveChange("pa", listOf("b")))
        sync.sync(drive, "root") {}
        assertTrue(drive.log.containsAll(listOf("list:a", "list:b")))
        assertEquals("", dao.record(key)?.pdfId)
        assertEquals("pa", dao.record("root:${b.lowercase()}")?.pdfId)
        drive.pages["done"] = ChangePage(listOf(DriveChange("a", emptyList())), null, "deleted")
        drive.tree["papers"] = drive.tree.getValue("papers").filter { it.id != "a" }
        sync.sync(drive, "root") {}
        assertTrue(dao.record(key)!!.hidden)
        assertEquals(6, dao.last(key)?.page)
        assertEquals("local.pdf", dao.download(key)?.path)
    }

    @Test
    fun addedFoldersAndCatalogChangesUseCachedMemberships() = runBlocking {
        initial()
        drive.add("c", "33333333-CCCC-CCCC-CCCC-000000000003")
        drive.content["settings"] =
            """{"folders":[{"name":"Updated","id":"c"}],"tagNodes":{"dns":{"name":"DNS","parent":"network"},"network":{"name":"Network"}}}"""
        drive.page(DriveChange("settings", listOf("root")), DriveChange("c", listOf("papers")))
        sync.sync(drive, "root") {}
        assertEquals(3, dao.visible("root").first().size)
        assertFalse("list:a" in drive.log)
        assertTrue("list:c" in drive.log)
        assertEquals("Updated", dao.record(key)?.collections)
        assertEquals("Network", dao.record(key)?.ancestors)
        assertEquals(3, dao.matches(searchExpression("Updated"), "Details").first().size)
    }

    @Test
    fun interruptedPagesAndNetworkFailuresKeepPreviousCheckpoint() = runBlocking {
        initial()
        val before = dao.checkpoint("root")
        drive.pages["initial"] = ChangePage(emptyList(), null, null)
        assertThrows(IOException::class.java) { runBlocking { sync.sync(drive, "root") {} } }
        assertEquals(before, dao.checkpoint("root"))
        drive.page(DriveChange("a", emptyList()))
        drive.fail = "a"
        assertThrows(IOException::class.java) { runBlocking { sync.sync(drive, "root") {} } }
        assertEquals(before, dao.checkpoint("root"))
        assertEquals(2, dao.visible("root").first().size)
        drive.fail = null
        sync.sync(drive, "root") {}
        assertEquals("done", dao.checkpoint("root")?.token)
    }

    @Test
    fun incompleteRecordIsRetriedEvenOnAnEmptyChangePage() = runBlocking {
        initial()
        val old = drive.tree.getValue("a")
        drive.tree["a"] = emptyList()
        drive.page(DriveChange("ma", emptyList()))
        assertEquals(1, sync.sync(drive, "root") {})
        assertEquals(2, dao.visible("root").first().size)
        drive.tree["a"] = old
        drive.pages["done"] = ChangePage(emptyList(), null, "fixed")
        drive.log.clear()
        assertEquals(0, sync.sync(drive, "root") {})
        assertTrue("list:a" in drive.log)
        assertFalse("list:b" in drive.log)
    }

    @Test
    fun invalidTokenRescansAndManualFullRefreshBypassesAllStamps() = runBlocking {
        initial()
        drive.invalid = true
        drive.start = "new"
        sync.sync(drive, "root") {}
        assertTrue(drive.log.containsAll(listOf("start", "list:a", "list:b")))
        assertEquals("new", dao.checkpoint("root")?.token)
        drive.log.clear()
        drive.content["ma"] = drive.content.getValue("ma").replace("Sample a", "Recovered")
        drive.start = "full"
        sync.sync(drive, "root", force = true) {}
        assertFalse(drive.log.any { it.startsWith("changes:") })
        assertTrue(drive.log.containsAll(listOf("read:ma", "read:mb")))
        assertEquals("Recovered", dao.record(key)?.title)
        assertEquals("full", dao.checkpoint("root")?.token)
    }

    @Test
    fun sameNamePdfRevisionMarksOnlyTheSavedCopyAsStale() = runBlocking {
        initial()
        dao.save(Download(key, "local.pdf", "pa:1", 8))
        assertTrue(dao.staleDownloads("root").isEmpty())
        drive.tree["a"] =
            drive.tree.getValue("a").map { if (it.id == "pa") it.copy(revision = "2") else it }
        drive.page(DriveChange("pa", listOf("a")))
        sync.sync(drive, "root") {}
        assertEquals(listOf(key), dao.staleDownloads("root").map { it.key })
        assertFalse("read:ma" in drive.log)
        assertFalse("read:pa" in drive.log)
        assertFalse("list:b" in drive.log)
        assertEquals("pa:1", dao.download(key)?.version)
    }

    @Test
    fun changeBeneathImagesRoutesBackToTheSourcePaper() = runBlocking {
        drive.tree["a"] =
            drive.tree.getValue("a") +
                listOf(
                    CloudFile("images", "Images", true),
                    CloudFile("note", "notes.md", false, "1"),
                )
        drive.content["note"] = "![Figure](Images/tree.png)"
        drive.tree["images"] = emptyList()
        initial()
        drive.tree["images"] = listOf(CloudFile("tree", "tree.png", false))
        drive.content["tree"] = "fixture"
        drive.page(DriveChange("tree", listOf("images")))
        sync.sync(drive, "root") {}
        assertTrue("read:tree" in drive.log)
        assertFalse("list:b" in drive.log)
        assertTrue(dao.checkpoint("root")!!.tracked.contains("tree"))
    }

    @Test
    fun fullScanFailureDoesNotPublishPartialRowsOrReplaceToken() = runBlocking {
        initial()
        val before = dao.checkpoint("root")
        drive.content["ma"] = drive.content.getValue("ma").replace("Sample a", "Changed")
        drive.fail = "mb"
        drive.start = "uncommitted"
        assertThrows(IOException::class.java) {
            runBlocking { sync.sync(drive, "root", force = true) {} }
        }
        assertEquals("Sample a", dao.record(key)?.title)
        assertEquals(before, dao.checkpoint("root"))
    }
}
