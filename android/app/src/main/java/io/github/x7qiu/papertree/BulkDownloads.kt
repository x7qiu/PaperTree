package io.github.x7qiu.papertree

import android.database.sqlite.SQLiteFullException
import java.net.UnknownHostException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.isActive
import kotlinx.coroutines.withContext

internal data class BatchProgress(
    val total: Int,
    val saved: Int = 0,
    val failed: Int = 0,
    val title: String = "",
) {
    val completed
        get() = saved + failed
}

// Work on one snapshot of the active library. Re-running the command uses
// the files already committed to Room as its checkpoint.
internal suspend fun downloadMissing(
    source: ReadSource,
    sync: Synchronizer,
    queue: List<Paper>,
    allowed: () -> Boolean,
    report: (BatchProgress) -> Unit,
): BatchProgress {
    var progress = BatchProgress(queue.size)
    for (paper in queue) {
        val context = currentCoroutineContext()
        context.ensureActive()
        if (!allowed()) throw Paused()
        report(progress.copy(title = paper.title))
        try {
            withContext(Dispatchers.IO) {
                sync.download(source, paper) { context.isActive && allowed() }
            }
            progress = progress.copy(saved = progress.saved + 1)
        } catch (e: Exception) {
            context.ensureActive()
            when (e) {
                is CancellationException,
                is Expired,
                is Paused,
                is UnknownHostException -> throw e
                is SQLiteFullException -> throw StorageFull()
                else -> {
                    if (
                        generateSequence<Throwable>(e) { it.cause }
                            .any {
                                it.message?.contains("ENOSPC") == true ||
                                    it.message?.contains("no space left", true) == true
                            }
                    )
                        throw StorageFull()
                    // A single unreadable or locked file should not block the rest.
                    progress = progress.copy(failed = progress.failed + 1)
                }
            }
        }
    }
    return progress
}

internal class StorageFull :
    java.io.IOException("Storage is full. Free some space, then tap Download All again.")
