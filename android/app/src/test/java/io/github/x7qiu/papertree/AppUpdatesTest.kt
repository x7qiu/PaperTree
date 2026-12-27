package io.github.x7qiu.papertree

import java.io.File
import java.io.IOException
import java.security.MessageDigest
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class AppUpdatesTest {
    @get:Rule val tmp = TemporaryFolder()
    private val payload = "test build"
    private val hash =
        MessageDigest.getInstance("SHA-256").digest(payload.toByteArray()).joinToString("") {
            "%02x".format(it)
        }

    private fun apk(version: String) =
        CloudFile(
            "apk",
            "PaperTree-$version.apk",
            false,
            sha256 = hash,
            size = payload.length.toLong(),
        )

    @Test
    fun versionOrderingIsNumericAndOnlyStableReleasesAreConsidered() {
        val files =
            listOf(
                apk("1.9.9"),
                apk("1.10.0"),
                apk("1.11.0-rc1"),
                apk("1.99.99").copy(folder = true),
                apk("../4.0.0"),
                apk("9.0.0").copy(name = "Other-9.0.0.apk"),
            )
        assertEquals("1.10.0", findRelease(files, "1.9.1")?.version)
        assertNull(findRelease(files, "1.10.0"))
        assertNull(findRelease(files, "2.0.0"))
        assertThrows(IOException::class.java) { findRelease(emptyList(), "1.0.0") }
        assertThrows(IOException::class.java) { findRelease(files + apk("1.10.0"), "1.0.0") }
        assertThrows(IOException::class.java) {
            findRelease(listOf(apk("2.0.0").copy(sha256 = "")), "1.0.0")
        }
        assertThrows(IOException::class.java) {
            findRelease(listOf(apk("2.0.0").copy(size = Long.MAX_VALUE)), "1.0.0")
        }
    }

    @Test
    fun checkOnlyListsTheUpdateFolderAndDownloadsOnlyOnRequest() {
        MockWebServer().use { server ->
            server.enqueue(
                MockResponse()
                    .setBody(
                        """{"files":[{"id":"updates","name":"PaperTree Updates","mimeType":"application/vnd.google-apps.folder"}]}"""
                    )
            )
            server.enqueue(
                MockResponse()
                    .setBody(
                        """{"files":[{"id":"old","name":"PaperTree-1.0.0.apk","mimeType":"application/octet-stream"}],"nextPageToken":"more"}"""
                    )
            )
            server.enqueue(
                MockResponse()
                    .setBody(
                        """{"files":[{"id":"apk","name":"PaperTree-2.0.0.apk","mimeType":"application/octet-stream","size":"${payload.length}","sha256Checksum":"$hash"}]}"""
                    )
            )
            server.enqueue(MockResponse().setBody(payload))
            val drive = Drive("dummy", server.url("/files"))
            val release = requireNotNull(drive.checkForUpdate("1.2.0"))
            assertEquals(3, server.requestCount)
            val list = List(3) { server.takeRequest() }
            assertTrue(
                list.all { it.method == "GET" && it.requestUrl!!.queryParameter("alt") == null }
            )
            assertTrue(
                list[0].requestUrl!!.queryParameter("q")!!.let {
                    it.contains("'root' in parents") &&
                        it.contains("name = 'PaperTree Updates'") &&
                        it.contains("trashed = false")
                }
            )
            assertTrue(
                list.drop(1).all {
                    it.requestUrl!!.queryParameter("q")!!.contains("'updates' in parents")
                }
            )
            var progress = 0
            val file =
                downloadRelease(drive, release, tmp.root, { true }, { progress = it }) {
                    verifyBytes(it, release)
                }
            assertEquals(100, progress)
            assertEquals(payload, file.readText())
            val request = server.takeRequest()
            assertEquals("GET", request.method)
            assertEquals("/files/apk?alt=media", request.path)
            assertEquals("https://www.googleapis.com/auth/drive.readonly", Drive.SCOPE)
            file.writeText("X".repeat(payload.length))
            assertThrows(IOException::class.java) { verifyBytes(file, release) }
        }
    }

    @Test
    fun interruptedWrongOrOversizedDownloadsLeaveNoInstaller() {
        MockWebServer().use { server ->
            val drive = Drive("dummy", server.url("/files"))
            val release = Release("2.0.0", apk("2.0.0"))
            fun download(active: Boolean, verify: (File) -> Unit) {
                assertThrows(IOException::class.java) {
                    downloadRelease(drive, release, tmp.root, { active }, {}, verify)
                }
                assertTrue(tmp.root.listFiles()!!.isEmpty())
            }
            download(false) { fail("cancelled") }
            server.enqueue(MockResponse().setBody("invalid"))
            download(true) { fail("bad hash") }
            server.enqueue(MockResponse().setBody(payload + payload))
            download(true) { fail("oversized") }
            server.enqueue(MockResponse().setBody(payload))
            download(true) { throw IOException("invalid signer") }
            assertEquals(3, server.requestCount)
        }
    }

    @Test
    fun absentAmbiguousAndShortcutFoldersCannotSupplyAnApk() {
        MockWebServer().use { server ->
            val drive = Drive("dummy", server.url("/files"))
            val folder =
                """{"id":"updates","name":"PaperTree Updates","mimeType":"application/vnd.google-apps.folder"}"""
            for (files in listOf("", "$folder,$folder", folder.replace(".folder", ".shortcut"))) {
                server.enqueue(MockResponse().setBody("""{"files":[$files]}"""))
                assertThrows(Exception::class.java) { drive.checkForUpdate("1.2.0") }
            }
            assertEquals(3, server.requestCount)
        }
    }
}
