package io.github.x7qiu.papertree

import androidx.room.Room
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import java.io.*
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
class OfflineTest {
    private lateinit var database: LibraryDb
    private val dao
        get() = database.dao()

    private val context
        get() = RuntimeEnvironment.getApplication()

    private val id = "F9FD2ABC-17BA-4F84-B946-01807EFF8239"
    private val key = "demo:${id.lowercase()}"
    private val storage
        get() = File(context.filesDir, "books")

    private val sync
        get() = Synchronizer(dao, storage)

    @Before
    fun start() {
        PDFBoxResourceLoader.init(context)
        database =
            Room.inMemoryDatabaseBuilder(context, LibraryDb::class.java)
                .allowMainThreadQueries()
                .build()
    }

    @After
    fun stop() {
        database.close()
    }

    private class TestDrive(val id: String) : ReadSource {
        var version = 1
        var calls = mutableListOf<String>()
        var fail = false
        var incomplete = false
        var trashed = false

        override fun children(parent: String) =
            when (parent) {
                "demo" -> listOf(CloudFile("papers", "Papers", true))
                "papers" ->
                    if (incomplete) throw IOException("interrupted")
                    else listOf(CloudFile("p", id, true))
                "p" ->
                    listOf(
                        CloudFile("m", "metadata.json", false, trashed.toString()),
                        CloudFile("n", "notes.md", false),
                        CloudFile("d", "sample.pdf", false, "v$version"),
                        CloudFile("h", "History", true),
                    )
                else -> error("Unexpected folder $parent")
            }

        override fun read(file: CloudFile, target: OutputStream, permitted: () -> Boolean) {
            calls += file.id
            if (!permitted()) throw Paused()
            val bytes =
                when (file.id) {
                    "m" ->
                        """{"id":"$id","title":"Networks","file":"sample.pdf","trashed":$trashed}"""
                            .toByteArray()
                    "n" -> "## Observatory".toByteArray()
                    "d" ->
                        if (fail) throw IOException("offline")
                        else samplePDF(if (version == 1) "Greenfield" else "Evergreen")
                    else -> error("Unexpected file")
                }
            target.write(bytes)
        }
    }

    @Test
    fun syncSkipsHistoryAndKeepsRecordsThroughFailures() = runBlocking {
        val source = TestDrive(id)
        sync.sync(source, "demo") {}
        assertEquals(listOf("m", "n"), source.calls)
        assertEquals(
            key,
            dao.matches(searchExpression("observ"), "Notes").first().single().paperKey,
        )
        assertTrue(dao.matches(searchExpression("green"), "PDF").first().isEmpty())
        source.calls.clear()
        sync.sync(source, "demo") {}
        assertTrue(source.calls.isEmpty())
        source.incomplete = true
        assertThrows(IOException::class.java) { runBlocking { sync.sync(source, "demo") {} } }
        assertEquals(key, dao.visible("demo").first().single().key)
        source.incomplete = false
        source.trashed = true
        sync.sync(source, "demo") {}
        assertTrue(dao.visible("demo").first().isEmpty())
    }

    @Test
    fun failedUpdatePreservesSavedPagesAndSearch() = runBlocking {
        val source = TestDrive(id)
        sync.sync(source, "demo") {}
        sync.download(source, dao.record(key)!!) { true }
        val old = dao.download(key)!!
        assertEquals(7, old.count)
        assertEquals(7, dao.highlights(key).first().single().position)
        dao.save(Progress(key, 7, 123))
        assertEquals(
            7,
            dao.matches(searchExpression("greenfield"), "PDF").first().single().position,
        )
        assertEquals(
            7,
            dao.matches(searchExpression("greenfield"), "Highlights").first().single().position,
        )
        source.version++
        sync.sync(source, "demo") {}
        val revised = dao.record(key)!!
        source.fail = true
        assertThrows(IOException::class.java) { sync.download(source, revised) { true } }
        assertEquals(old, dao.download(key))
        assertTrue(File(storage, old.path).isFile)
        assertEquals(
            7,
            dao.matches(searchExpression("greenfield"), "PDF").first().single().position,
        )
        source.fail = false
        sync.download(source, revised) { true }
        assertFalse(File(storage, old.path).exists())
        assertTrue(dao.matches(searchExpression("greenfield"), "").first().isEmpty())
        assertEquals(7, dao.matches(searchExpression("evergreen"), "PDF").first().single().position)
        sync.remove(key)
        assertNull(dao.download(key))
        assertTrue(dao.highlights(key).first().isEmpty())
        assertEquals(7, dao.last(key)?.page)
        assertTrue(dao.matches(searchExpression("evergreen"), "").first().isEmpty())
        assertEquals(
            key,
            dao.matches(searchExpression("observatory"), "Notes").first().single().paperKey,
        )
    }

    @Test
    fun bulkSkipsSavedTrashedMetadataOnlyAndOtherLibraries() = runBlocking {
        val source = TestDrive(id)
        val first = Paper(key, "demo", "A", pdfId = "d", revision = "1")
        val second = first.copy(key = "demo:second", title = "B")
        listOf(
                first,
                second,
                first.copy(key = "demo:trashed", hidden = true),
                first.copy(key = "demo:missing", pdfId = ""),
                first.copy(key = "elsewhere:other", root = "elsewhere"),
            )
            .forEach(dao::update)
        sync.download(source, first) { true }
        val saved = dao.download(first.key)!!
        dao.save(Progress(first.key, 3, 123L))
        source.calls.clear()
        val queue = sync.missingPdfs("demo")
        assertEquals(listOf(second), queue)
        val ticks = mutableListOf<BatchProgress>()
        val completed = downloadMissing(source, sync, queue, { true }) { ticks += it }
        assertEquals(listOf("d"), source.calls)
        assertEquals("B", ticks.single().title)
        assertEquals(1, completed.saved)
        assertEquals(saved, dao.download(first.key))
        assertEquals(3, dao.last(first.key)?.page)
        assertNull(dao.last(second.key))
        assertTrue(sync.missingPdfs("demo").isEmpty())
        assertEquals(2, dao.matches(searchExpression("Greenfield"), "Highlights").first().size)
        // Recover a missing local file even if its database entry survived.
        assertTrue(File(storage, saved.path).delete())
        assertEquals(listOf(first), sync.missingPdfs("demo"))
    }

    @Test
    fun batchKeepsSuccessfulPdfsAndRetriesOnlyFailedOnes() = runBlocking {
        val source = TestDrive(id)
        val a = Paper(key, "demo", "A", pdfId = "d")
        val b = a.copy(key = "demo:b", title = "B")
        val c = a.copy(key = "demo:c", title = "C")
        listOf(a, b, c).forEach(dao::update)
        val result =
            downloadMissing(source, sync, sync.missingPdfs("demo"), { true }) {
                source.fail = it.title == "B"
            }
        assertEquals(1, result.failed)
        assertEquals(2, result.saved)
        assertEquals(listOf(b), sync.missingPdfs("demo"))
        assertFalse(storage.listFiles()!!.any { it.extension == "part" })
        val retry = downloadMissing(source, sync, sync.missingPdfs("demo"), { true }) {}
        assertEquals(1, retry.saved)
        assertTrue(sync.missingPdfs("demo").isEmpty())
    }

    @Test
    fun wifiLossStopsBatchAndKeepsPreviousFiles() = runBlocking {
        val source = TestDrive(id)
        val a = Paper(key, "demo", "A", pdfId = "d")
        val b = a.copy(key = "demo:b", title = "B")
        listOf(a, b).forEach(dao::update)
        var wifi = true
        try {
            downloadMissing(source, sync, sync.missingPdfs("demo"), { wifi }) {
                wifi = it.completed == 0
            }
            fail("Expected a pause")
        } catch (_: Paused) {}
        assertEquals(1, source.calls.size)
        assertEquals(listOf(b), sync.missingPdfs("demo"))
        assertTrue(File(storage, dao.download(a.key)!!.path).isFile)
        assertFalse(storage.listFiles()!!.any { it.extension == "part" })
    }

    @Test
    fun cancelDuringIndexingLeavesNoPartialDownload() {
        val source = TestDrive(id)
        val p = Paper(key, "demo", "A", pdfId = "d")
        var checks = 0
        assertThrows(Paused::class.java) { sync.download(source, p) { ++checks < 4 } }
        assertNull(dao.download(p.key))
        assertTrue(storage.listFiles()!!.isEmpty())
    }

    @Test
    fun expiredAccessDoesNotTryTheRestOfTheQueue() = runBlocking {
        var attempts = 0
        val source =
            object : ReadSource {
                override fun children(parent: String): List<CloudFile> = error("unexpected listing")

                override fun read(file: CloudFile, target: OutputStream, permitted: () -> Boolean) {
                    attempts++
                    throw Expired()
                }
            }
        val p = Paper(key, "demo", "Test", pdfId = "d")
        try {
            downloadMissing(source, sync, listOf(p, p.copy(key = "demo:q")), { true }) {}
            fail("Expected a reconnect request")
        } catch (_: Expired) {}
        assertEquals(1, attempts)
    }
}

// A tiny ASCII PDF with selectable text and embedded annotations on page seven.
internal fun samplePDF(
    word: String,
    pageSettings: String = "",
    marks: List<String> =
        listOf(
            "/Subtype /Highlight /Rect [39 635 160 655] /QuadPoints [39 655 160 655 39 635 160 635] /C [1 1 0]"
        ),
): ByteArray {
    val objects =
        mutableListOf(
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Count 7 /Kids [${(3..9).joinToString(" "){"$it 0 R"}}] >>",
        )
    for (i in 3..9) {
        val references = marks.indices.joinToString(" ") { "${it + 13} 0 R" }
        val annotation = if (i == 9) "$pageSettings /Annots [$references]" else ""
        objects +=
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] " +
                "/Resources << /Font << /F1 10 0 R >> >> /Contents ${if(i==9) 12 else 11} 0 R $annotation >>"
    }
    objects += "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"
    for (line in listOf("Testing", word)) {
        val stream = "BT /F1 14 Tf 40 640 Td ($line) Tj ET\n"
        objects += "<< /Length ${stream.length} >>\nstream\n${stream}endstream"
    }
    for (mark in marks) objects += "<< /Type /Annot $mark >>"
    val data = StringBuilder("%PDF-1.4\n")
    val offsets =
        objects.mapIndexed { n, obj ->
            data.length.also { data.append("${n+1} 0 obj\n$obj\nendobj\n") }
        }
    val xref = data.length
    data.append("xref\n0 ${objects.size+1}\n0000000000 65535 f \n")
    offsets.forEach { data.append(it.toString().padStart(10, '0') + " 00000 n \n") }
    data.append("trailer\n<< /Size ${objects.size+1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n")
    return data.toString().toByteArray()
}
