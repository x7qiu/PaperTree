package io.github.x7qiu.papertree

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import java.io.File
import kotlinx.coroutines.*

internal sealed interface UpdateState {
    data object Authorizing : UpdateState

    data object Checking : UpdateState

    data object Current : UpdateState

    data class Available(val release: Release) : UpdateState

    data class Downloading(val release: Release, val percent: Int) : UpdateState

    data class Ready(val release: Release, val apk: File) : UpdateState

    data class Error(val reason: String) : UpdateState
}

/** Update jobs never receive a library root, database, or paper storage directory. */
internal class AppUpdater(private val app: Context, private val scope: CoroutineScope) {
    private val cache = File(app.cacheDir, "apk-updates")
    private var drive: Drive? = null
    private var job: Job? = null
    var state by mutableStateOf<UpdateState?>(null)
        private set

    fun begin() {
        dismiss()
        state = UpdateState.Authorizing
    }

    fun fail(reason: String) {
        dismiss()
        state = UpdateState.Error(reason)
    }

    fun dismiss() {
        job?.cancel()
        job = null
        drive = null
        (state as? UpdateState.Ready)?.apk?.delete()
        state = null
    }

    private fun run(initial: UpdateState, work: suspend CoroutineScope.() -> UpdateState) {
        state = initial
        job =
            scope.launch {
                try {
                    val result = work()
                    ensureActive()
                    state = result
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    ensureActive()
                    state =
                        UpdateState.Error(
                            when (e) {
                                is Expired ->
                                    "Google authorization expired. Check again to reconnect."
                                is java.net.UnknownHostException,
                                is java.net.SocketTimeoutException ->
                                    "Cannot reach Google Drive. Check your connection and retry."
                                else -> e.message?.take(200) ?: "Could not check this update."
                            }
                        )
                }
            }
    }

    fun check(client: Drive) {
        if (state != UpdateState.Authorizing) return
        drive = client
        run(UpdateState.Checking) {
            val release =
                withContext(Dispatchers.IO) {
                    cache
                        .listFiles()
                        ?.filter { it.name.startsWith("PaperTree-") && it.extension == "apk" }
                        ?.forEach { it.delete() }
                    client.checkForUpdate(BuildConfig.VERSION_NAME)
                }
            if (release == null) UpdateState.Current else UpdateState.Available(release)
        }
    }

    fun download() {
        val next = (state as? UpdateState.Available)?.release ?: return
        val source = drive ?: return
        run(UpdateState.Downloading(next, 0)) {
            val file =
                withContext(Dispatchers.IO) {
                    val worker = coroutineContext.job
                    downloadRelease(
                        source,
                        next,
                        cache,
                        { worker.isActive },
                        { percent ->
                            launch(Dispatchers.Main.immediate) {
                                if (worker.isActive) state = UpdateState.Downloading(next, percent)
                            }
                        },
                    ) {
                        checkArchive(app, next, it)
                    }
                }
            UpdateState.Ready(next, file)
        }
    }

    suspend fun prepareInstall(ready: UpdateState.Ready): Intent? {
        // The user may have left PaperTree to grant per-app install permission.
        val intent =
            withContext(Dispatchers.IO) {
                verifyBytes(ready.apk, ready.release)
                checkArchive(app, ready.release, ready.apk)
                installerIntent(app, ready.apk)
            }
        return intent.takeIf { state == ready }
    }

    fun installerOpened() {
        // Keep this file available for Android until our next explicit check.
        drive = null
        state = null
    }
}

@Composable
internal fun UpdateDialog(updater: AppUpdater, retry: () -> Unit) {
    val state = updater.state ?: return
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var preparing by remember { mutableStateOf(false) }
    var explainPermission by
        androidx.compose.runtime.saveable.rememberSaveable { mutableStateOf(false) }
    fun install() {
        val ready = updater.state as? UpdateState.Ready ?: return
        if (preparing) return
        if (!context.packageManager.canRequestPackageInstalls()) {
            explainPermission = true
            return
        }
        preparing = true
        scope.launch {
            try {
                val intent = updater.prepareInstall(ready) ?: return@launch
                context.startActivity(intent)
                updater.installerOpened()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                updater.fail(e.message?.take(200) ?: "Android could not start the installer.")
            } finally {
                preparing = false
            }
        }
    }
    val settings =
        rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) {
            if (context.packageManager.canRequestPackageInstalls()) {
                explainPermission = false
                install()
            }
        }
    AlertDialog(
        onDismissRequest = updater::dismiss,
        title = {
            Text(
                when (state) {
                    is UpdateState.Available -> "Update available"
                    is UpdateState.Ready ->
                        if (explainPermission) "Allow installation" else "Update verified"
                    is UpdateState.Error -> "Update unavailable"
                    UpdateState.Current -> "You’re up to date"
                    else -> "PaperTree updates"
                }
            )
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(
                    "Installed · PaperTree ${BuildConfig.VERSION_NAME}",
                    style = MaterialTheme.typography.labelLarge,
                    color = MaterialTheme.colorScheme.primary,
                )
                when (state) {
                    UpdateState.Authorizing,
                    UpdateState.Checking -> {
                        Text("Checking My Drive / $UPDATE_FOLDER…")
                        LinearProgressIndicator(Modifier.fillMaxWidth())
                    }
                    UpdateState.Current ->
                        Text("No newer release was found in My Drive / $UPDATE_FOLDER.")
                    is UpdateState.Available -> {
                        val size =
                            android.text.format.Formatter.formatShortFileSize(
                                context,
                                requireNotNull(state.release.file.size),
                            )
                        Text("PaperTree ${state.release.version} · $size")
                        Text(
                            "Download from My Drive / $UPDATE_FOLDER? Your library stays read-only."
                        )
                    }
                    is UpdateState.Downloading -> {
                        Text(
                            if (state.percent == 100) "Verifying the APK…"
                            else "Downloading ${state.release.version} · ${state.percent}%"
                        )
                        LinearProgressIndicator(
                            progress = { state.percent / 100f },
                            modifier = Modifier.fillMaxWidth(),
                        )
                    }
                    is UpdateState.Ready ->
                        Text(
                            when {
                                preparing -> "Checking the downloaded file…"
                                explainPermission ->
                                    "In Android settings, allow installs from PaperTree, then return here. Android will ask you to confirm the update. You can turn this permission off afterward."
                                else ->
                                    "PaperTree ${state.release.version} matches the installed app’s signing certificate. Continue to Android’s installer?"
                            }
                        )
                    is UpdateState.Error -> Text(state.reason)
                }
            }
        },
        confirmButton = {
            when (state) {
                is UpdateState.Available -> Button(updater::download) { Text("Download") }
                is UpdateState.Ready ->
                    Button(
                        {
                            if (
                                explainPermission &&
                                    !context.packageManager.canRequestPackageInstalls()
                            ) {
                                try {
                                    settings.launch(
                                        Intent(
                                            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                            Uri.parse("package:" + context.packageName),
                                        )
                                    )
                                } catch (_: Exception) {
                                    updater.fail(
                                        "Open Android settings and allow PaperTree to install unknown apps, then check again."
                                    )
                                }
                            } else install()
                        },
                        enabled = !preparing,
                    ) {
                        Text(if (explainPermission) "Open settings" else "Install update")
                    }
                is UpdateState.Error -> TextButton(retry) { Text("Retry") }
                UpdateState.Current -> TextButton(updater::dismiss) { Text("Done") }
                else -> Unit
            }
        },
        dismissButton = {
            if (state != UpdateState.Current) TextButton(updater::dismiss) { Text("Cancel") }
        },
    )
}
