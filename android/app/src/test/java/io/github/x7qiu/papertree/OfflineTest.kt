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
}

// A tiny ASCII PDF with selectable text and one real highlight on page seven.
private fun samplePDF(word: String): ByteArray {
    val objects =
        mutableListOf(
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Count 7 /Kids [${(3..9).joinToString(" "){"$it 0 R"}}] >>",
        )
    for (i in 3..9) {
        val annotation = if (i == 9) "/Annots [13 0 R]" else ""
        objects +=
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] " +
                "/Resources << /Font << /F1 10 0 R >> >> /Contents ${if(i==9) 12 else 11} 0 R $annotation >>"
    }
    objects += "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"
    for (line in listOf("Testing", word)) {
        val stream = "BT /F1 14 Tf 40 640 Td ($line) Tj ET\n"
        objects += "<< /Length ${stream.length} >>\nstream\n${stream}endstream"
    }
    objects +=
        "<< /Type /Annot /Subtype /Highlight /Rect [39 635 160 655] /QuadPoints [39 655 160 655 39 635 160 635] /C [1 1 0] >>"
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
