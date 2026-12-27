package io.github.x7qiu.papertree

import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.os.Build
import androidx.core.content.FileProvider
import androidx.core.content.pm.PackageInfoCompat
import java.io.File
import java.io.IOException
import java.io.OutputStream
import java.security.MessageDigest

internal const val UPDATE_FOLDER = "PaperTree Updates"
private const val MAX_APK_BYTES = 128L * 1024 * 1024
private val releaseName =
    Regex("""PaperTree-((?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*))\.apk""")

internal data class Release(val version: String, val file: CloudFile)

private fun numericVersion(version: String): List<Int>? {
    val numbers = version.split('.').map { it.toIntOrNull() ?: return null }
    return numbers.takeIf { it.size == 3 }
}

/** File names are discovery hints. Only the signed APK can authorize an upgrade. */
internal fun findRelease(files: List<CloudFile>, installed: String): Release? {
    val current = requireNotNull(numericVersion(installed))
    val candidates =
        files.mapNotNull { file ->
            if (file.folder) return@mapNotNull null
            val name =
                releaseName.matchEntire(file.name)?.groupValues?.get(1) ?: return@mapNotNull null
            val parts = numericVersion(name) ?: return@mapNotNull null
            parts to Release(name, file)
        }
    if (candidates.isEmpty())
        throw IOException(
            "No releases found. Copy a signed PaperTree-X.Y.Z.apk to My Drive / $UPDATE_FOLDER."
        )
    val order = compareBy<List<Int>>({ it[0] }, { it[1] }, { it[2] })
    val latest = candidates.maxWith(compareBy(order) { it.first })
    if (order.compare(latest.first, current) <= 0) return null
    if (candidates.count { it.first == latest.first } != 1)
        throw IOException(
            "Multiple APKs have the same latest version. Keep one copy and try again."
        )
    val file = latest.second.file
    if (
        file.size == null ||
            file.size !in 1..MAX_APK_BYTES ||
            !file.sha256.matches(Regex("[a-fA-F0-9]{64}"))
    )
        throw IOException(
            "The APK is incomplete or missing its checksum. Wait for Drive to finish syncing."
        )
    return latest.second
}

internal fun Drive.checkForUpdate(installed: String): Release? {
    val dir =
        updateFolder()?.takeIf { it.folder }
            ?: throw IOException(
                "My Drive / $UPDATE_FOLDER was not found. Use option 3 in the Mac updater to put a release there."
            )
    return findRelease(children(dir.id), installed)
}

internal class UpdateProvider : FileProvider()

@Suppress("DEPRECATION")
private fun PackageInfo.signers(): Set<Signature> =
    (if (Build.VERSION.SDK_INT >= 28) signingInfo?.apkContentsSigners else signatures)
        ?.toSet()
        .orEmpty()

internal fun validatePackage(installed: PackageInfo, candidate: PackageInfo, version: String) {
    if (installed.packageName != candidate.packageName || candidate.versionName != version)
        throw IOException("The APK does not match PaperTree or the advertised release.")
    if (
        PackageInfoCompat.getLongVersionCode(candidate) <=
            PackageInfoCompat.getLongVersionCode(installed)
    )
        throw IOException("This build is not newer than the installed app.")
    if (candidate.applicationInfo?.minSdkVersion?.let { it > Build.VERSION.SDK_INT } == true)
        throw IOException("This release needs a newer version of Android.")
    val trusted = installed.signers()
    if (trusted.isEmpty() || trusted != candidate.signers())
        throw IOException("The signing certificate does not match your installed PaperTree.")
}

@Suppress("DEPRECATION")
internal fun checkArchive(context: Context, release: Release, apk: File) {
    if (!apk.isFile || apk.length() != release.file.size)
        throw IOException("The download is missing or incomplete. Please download it again.")
    val pm = context.packageManager
    val flags =
        if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES
        else PackageManager.GET_SIGNATURES
    val installed = pm.getPackageInfo(context.packageName, flags)
    val archive =
        pm.getPackageArchiveInfo(apk.absolutePath, flags)
            ?: throw IOException("Android could not read the downloaded APK.")
    validatePackage(installed, archive, release.version)
}

internal fun verifyBytes(file: File, release: Release) {
    if (!file.isFile || file.length() != release.file.size)
        throw IOException("Incomplete update. Check again.")
    val digest = MessageDigest.getInstance("SHA-256")
    file.inputStream().use { input ->
        val buffer = ByteArray(65536)
        while (true) {
            val n = input.read(buffer)
            if (n < 0) break
            digest.update(buffer, 0, n)
        }
    }
    val result = digest.digest().joinToString("") { "%02x".format(it) }
    if (!result.equals(release.file.sha256, true))
        throw IOException("The downloaded update changed. Check again.")
}

internal fun downloadRelease(
    source: ReadSource,
    release: Release,
    directory: File,
    active: () -> Boolean,
    progress: (Int) -> Unit,
    verify: (File) -> Unit,
): File {
    val total = requireNotNull(release.file.size)
    require(total in 1..MAX_APK_BYTES)
    directory.mkdirs()
    val tmp = File.createTempFile("PaperTree-", ".apk", directory)
    try {
        tmp.outputStream().use { stream ->
            var written = 0L
            val bounded =
                object : OutputStream() {
                    override fun write(b: Int) = write(byteArrayOf(b.toByte()), 0, 1)

                    override fun write(bytes: ByteArray, off: Int, len: Int) {
                        if (!active()) throw IOException("Cancelled")
                        if (len > total - written)
                            throw IOException("Update size changed. Check again.")
                        stream.write(bytes, off, len)
                        written += len
                        progress((written * 100 / total).toInt())
                    }
                }
            source.read(release.file, bounded, active)
        }
        // Drive.read checks SHA-256 during transfer, then Android inspects the archive.
        verify(tmp)
        return tmp
    } catch (error: Throwable) {
        tmp.delete()
        throw error
    }
}

internal fun installerIntent(context: Context, file: File): Intent {
    val uri = FileProvider.getUriForFile(context, context.packageName + ".updates", file)
    return Intent(Intent.ACTION_VIEW)
        .setDataAndType(uri, "application/vnd.android.package-archive")
        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
}
