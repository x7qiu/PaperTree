package io.github.x7qiu.papertree

import android.os.Looper
import androidx.activity.ComponentActivity
import androidx.lifecycle.ViewModelProvider
import androidx.room.Room
import java.io.File
import java.io.IOException
import java.io.OutputStream
import java.time.Duration
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class CachedStartTest {
    @Test
    fun cachedLibraryIsUsableWhileDriveIsBlockedAndAfterFailure() {
        val app = RuntimeEnvironment.getApplication()
        app.getSharedPreferences("settings", 0)
            .edit()
            .putString("root", "sample")
            .putLong("synced", 1000)
            .commit()
        val db =
            Room.databaseBuilder(app, LibraryDb::class.java, "reader.db")
                .allowMainThreadQueries()
                .build()
        val paper = Paper("sample:paper", "sample", "Cached paper", notes = "Cached note")
        val saved = Download(paper.key, "local.pdf", "v1", 10)
        db.dao().update(paper)
        db.dao().save(saved)
        db.dao().save(DriveCheckpoint("sample", "start", "papers", null, "{}"))
        db.close()
        val started = CountDownLatch(1)
        val resume = CountDownLatch(1)
        val feed =
            object : ChangeSource {
                override fun startToken(): String = error("unexpected full scan")

                override fun children(parent: String): List<CloudFile> = error("unexpected listing")

                override fun read(file: CloudFile, target: OutputStream, permitted: () -> Boolean) =
                    error("unexpected read")

                override fun changes(token: String): ChangePage {
                    started.countDown()
                    resume.await(10, TimeUnit.SECONDS)
                    throw IOException("Connection interrupted")
                }
            }
        fun until(ready: () -> Boolean) {
            val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(5)
            while (!ready() && System.nanoTime() < deadline) {
                Shadows.shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(20))
                Thread.sleep(10)
            }
            assertTrue(ready())
        }
        val controller = Robolectric.buildActivity(ComponentActivity::class.java).setup()
        try {
            val vm = ViewModelProvider(controller.get())[ReaderModel::class.java]
            vm.files.mkdirs()
            File(vm.files, saved.path).writeText("test fixture")
            vm.refresh(feed, RefreshMode.Automatic)
            assertTrue(started.await(3, TimeUnit.SECONDS))
            until { vm.papers.value.size == 1 }
            assertTrue(vm.refreshing)
            assertTrue(vm.busy.isBlank())
            assertEquals(paper, vm.papers.value.single())
            vm.readSaved(paper, saved, 7)
            assertEquals(7, vm.open?.page)
            resume.countDown()
            until { !vm.refreshing }
            assertEquals(1000L, vm.lastSync)
            assertEquals(paper, vm.papers.value.single())
        } finally {
            resume.countDown()
            controller.pause().stop().destroy()
        }
    }
}
