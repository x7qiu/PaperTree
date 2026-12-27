package io.github.x7qiu.papertree

import android.database.sqlite.SQLiteDatabase
import android.text.Spannable
import android.widget.TextView
import androidx.room.Room
import io.noties.markwon.Markwon
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class UpgradeTest {
    private val context
        get() = RuntimeEnvironment.getApplication()

    @Test
    fun v1DownloadsProgressAndTextSurviveUpgrade() = runBlocking {
        val path = context.getDatabasePath("upgrade.db")
        path.parentFile?.mkdirs()
        val schema =
            JSONObject(
                    requireNotNull(
                            javaClass.getResourceAsStream(
                                "/io.github.x7qiu.papertree.LibraryDb/1.json"
                            )
                        )
                        .bufferedReader()
                        .use { it.readText() }
                )
                .getJSONObject("database")
        SQLiteDatabase.openOrCreateDatabase(path, null).use { old ->
            val tables = schema.getJSONArray("entities")
            for (i in 0 until tables.length()) {
                val table = tables.getJSONObject(i)
                old.execSQL(
                    table
                        .getString("createSql")
                        .replace("${'$'}{TABLE_NAME}", table.getString("tableName"))
                )
            }
            old.execSQL(
                "INSERT INTO Paper VALUES ('lib:1','lib','Title','','','','','','','','Saved','A note',0,'file','paper.pdf','1','','stamp')"
            )
            old.execSQL("INSERT INTO Download VALUES ('lib:1','old.pdf','file:1',12)")
            old.execSQL("INSERT INTO Progress VALUES ('lib:1',7,123)")
            old.execSQL("INSERT INTO Passage VALUES ('lib:1',7,'PDF','Pinecone')")
            old.version = 1
        }
        val db =
            Room.databaseBuilder(context, LibraryDb::class.java, "upgrade.db")
                .allowMainThreadQueries()
                .build()
        try {
            val dao = db.dao()
            val before = dao.record("lib:1")!!
            assertEquals("A note", before.notes)
            assertEquals("", before.collectionIds)
            assertNull(before.favorite)
            assertTrue(dao.needsFavorites("lib"))
            assertEquals(7, dao.last(before.key)?.page)
            assertEquals("old.pdf", dao.download(before.key)?.path)
            assertEquals(
                listOf(before.key),
                dao.matchingKeys("lib", searchExpression("Pinecone"), listOf("PDF")),
            )
            assertTrue(
                dao.matchingKeys("elsewhere", searchExpression("Pinecone"), listOf("PDF")).isEmpty()
            )
            val raw = """{"folders":[{"id":"a","name":"Offline"}]}"""
            dao.save(SavedCatalog("lib", raw))
            assertEquals(raw, dao.catalog("lib").first()?.json)
        } finally {
            db.close()
        }
    }

    @Test
    fun renderedLinkLocatesCorrectParagraphAndIsClickable() {
        val target = Paper("lib:46626c1a-6035-41e8-8be5-a8b50fc12345", "lib", "Test")
        val cite = "[Chen](papertree://paper/" + target.key.substringAfter(':') + ")"
        val source =
            Paper(
                "lib:source",
                "lib",
                "Notes",
                notes = "First $cite and $cite.\n\n- Second **item** $cite\n- Third $cite",
            )
        val links = backlinksFor(listOf(source, target)).getValue(target.key)
        var tapped: String? = null
        val renderer = Markwon.builder(context).usePlugin(notePlugin { tapped = it }).build()
        val text = TextView(context)
        renderer.setMarkdown(text, source.notes)
        val rendered = text.text as Spannable
        val range = requireNotNull(rendered.paragraphFor(links[1]))
        assertEquals("Second item Chen", rendered.substring(range))
        rendered.citations().last().onClick(text)
        assertEquals(target.key.substringAfter(':'), tapped)
    }
}
