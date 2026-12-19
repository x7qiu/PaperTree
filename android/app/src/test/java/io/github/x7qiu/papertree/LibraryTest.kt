package io.github.x7qiu.papertree

import java.io.ByteArrayOutputStream
import java.io.IOException
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.Assert.*
import org.junit.Test

class LibraryTest {
    private val id = "46626C1A-6035-41E8-8BE5-A8B50FC12345"
    private val pdf = CloudFile("fid", "Revised Paper.pdf", false, "12")

    @Test
    fun macRecordAndCatalog() {
        fun fixture(name: String) =
            requireNotNull(javaClass.getResourceAsStream("/$name.json")).bufferedReader().use {
                it.readText()
            }
        val catalog = Catalog.from(fixture("catalog"))
        val paper = catalog.parse(id, fixture("metadata"), "## Note", listOf(pdf), "root")
        assertEquals("Networks", paper.ancestors)
        assertEquals("DNS\nTCP", paper.tags)
        assertEquals("Reading", paper.collections)
        assertEquals("NSDI", paper.displayVenue)
        assertTrue(paper.metadata().contains("Find this"))
        assertEquals("fid:12", paper.version())
        assertEquals("## Note", paper.notes)
    }

    @Test
    fun optionalCatalogAndMetadataOnlyPapers() {
        val p =
            Catalog.from("").parse(id, """{"id":"$id","trashed":true}""", "", emptyList(), "root")
        assertTrue(p.hidden)
        assertTrue(p.pdfId.isEmpty())
    }

    @Test
    fun mismatchedRecordsAndAmbiguousNamesAreRejected() {
        val catalog = Catalog.from("")
        listOf(
                """{"id":"bad"}""",
                """{"id":"$id","file":"../other.pdf"}""",
                """{"id":"$id","file":"Revised Paper.pdf"}""",
            )
            .forEach { json ->
                assertThrows(IllegalArgumentException::class.java) {
                    catalog.parse(id, json, "", listOf(pdf, pdf), "root")
                }
            }
    }

    @Test
    fun queryUsesLiteralPrefixes() {
        assertEquals("\"wire*\" \"guard*\" \"2024*\"", searchExpression("wire-guard (2024)"))
        assertEquals("", searchExpression("\"*()"))
    }

    @Test
    fun driveReadsEveryPageAndOnlyUsesGet() {
        MockWebServer().use { server ->
            server.enqueue(MockResponse().setBody("""{"files":[],"nextPageToken":"more"}"""))
            server.enqueue(
                MockResponse()
                    .setBody(
                        """{"files":[{"name":"a.pdf","id":"f1",
                "mimeType":"application/pdf","headRevisionId":"new"}]}"""
                    )
            )
            server.enqueue(MockResponse().setBody("sample bytes"))
            val drive = Drive("dummy", server.url("/drive/v3/files"))
            val item = drive.children("paper").single()
            assertEquals("new", item.revision)
            assertEquals("sample bytes", drive.text(item))
            val requests = List(3) { server.takeRequest() }
            assertTrue(requests.all { it.method == "GET" })
            assertEquals(
                "'paper' in parents and trashed = false",
                requests[0].requestUrl!!.queryParameter("q"),
            )
            assertEquals("more", requests[1].requestUrl!!.queryParameter("pageToken"))
            assertEquals("/drive/v3/files/f1?alt=media", requests[2].path)
        }
    }

    @Test
    fun failedOrPartialDriveResponsesAreNotSuccessful() {
        MockWebServer().use { server ->
            val drive = Drive("dummy", server.url("/files"))
            server.enqueue(MockResponse().setBody("""{"files":[],"incompleteSearch":true}"""))
            server.enqueue(MockResponse().setResponseCode(401))
            server.enqueue(MockResponse().setBody("broken"))
            assertThrows(IOException::class.java) { drive.children("root") }
            assertThrows(Expired::class.java) { drive.children("root") }
            assertThrows(IOException::class.java) { drive.text(pdf.copy(sha256 = "abc")) }
            assertThrows(Paused::class.java) { drive.read(pdf, ByteArrayOutputStream()) { false } }
            assertEquals(3, server.requestCount)
        }
    }
}
