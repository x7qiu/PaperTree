package io.github.x7qiu.papertree

import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.Signature
import android.content.pm.SigningInfo
import android.os.Looper
import java.io.File
import java.io.IOException
import java.time.Duration
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class InstallTest {
    private val app
        get() = RuntimeEnvironment.getApplication()

    private fun pkg(code: Int, signers: List<Int> = listOf(1)) =
        PackageInfo().apply {
            packageName = app.packageName
            versionName = "1.$code.0"
            longVersionCode = code.toLong()
            signingInfo =
                SigningInfo().also { info ->
                    shadowOf(info)
                        .setSignatures(
                            signers.map { Signature(byteArrayOf(it.toByte())) }.toTypedArray()
                        )
                }
        }

    @Test
    fun requireExactPackageSignerAdvertisedVersionAndIncreasingCode() {
        val current = pkg(1)
        validatePackage(current, pkg(2), "1.2.0")
        for (invalid in
            listOf(
                pkg(2, listOf(2)),
                pkg(2, emptyList()),
                pkg(2, listOf(1, 2)),
                pkg(2).apply { packageName = "invalid.other" },
                pkg(2).apply { versionName = "2.1.1" },
                pkg(2).apply { longVersionCode = 1 },
                pkg(2).apply { longVersionCode = 0 },
            )) assertThrows(IOException::class.java) { validatePackage(current, invalid, "1.2.0") }
    }

    @Test
    fun onlyTheApkCacheCanBeSharedWithReadOnlyPermission() {
        val file = File(app.cacheDir, "apk-updates/upgrade.apk")
        file.parentFile!!.mkdirs()
        file.writeText("fixture")
        val intent = installerIntent(app, file)
        assertEquals(Intent.ACTION_VIEW, intent.action)
        assertEquals("application/vnd.android.package-archive", intent.type)
        assertEquals("content", intent.data!!.scheme)
        assertEquals(app.packageName + ".updates", intent.data!!.authority)
        assertEquals(Intent.FLAG_GRANT_READ_URI_PERMISSION, intent.flags)
        assertThrows(IllegalArgumentException::class.java) {
            installerIntent(app, File(app.noBackupFilesDir, "reader/a.pdf"))
        }
        assertThrows(IllegalArgumentException::class.java) {
            installerIntent(app, File(app.cacheDir, "other.apk"))
        }
    }

    @Test
    fun updateCheckStopsAtOfferAndDoesNotDownloadOrSelectALibrary() {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
        try {
            val updater = AppUpdater(app, scope)
            MockWebServer().use { server ->
                server.enqueue(
                    MockResponse()
                        .setBody(
                            """{"files":[{"id":"folder","name":"PaperTree Updates","mimeType":"application/vnd.google-apps.folder"}]}"""
                        )
                )
                server.enqueue(
                    MockResponse()
                        .setBody(
                            """{"files":[{"id":"apk","name":"PaperTree-999.0.0.apk","size":"12","mimeType":"application/octet-stream","sha256Checksum":"${"a".repeat(64)}"}]}"""
                        )
                )
                updater.begin()
                updater.check(Drive("dummy", server.url("/files")))
                val deadline = System.nanoTime() + 5_000_000_000L
                while (updater.state == UpdateState.Checking && System.nanoTime() < deadline) {
                    shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(20))
                    Thread.sleep(10)
                }
                assertTrue(updater.state is UpdateState.Available)
                assertEquals(2, server.requestCount)
                updater.dismiss()
                assertNull(updater.state)
                assertEquals(2, server.requestCount)
            }
        } finally {
            scope.cancel()
        }
    }
}
