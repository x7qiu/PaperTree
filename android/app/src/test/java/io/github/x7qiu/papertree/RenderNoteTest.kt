package io.github.x7qiu.papertree

import android.os.Looper
import android.text.Spanned
import android.text.style.BackgroundColorSpan
import android.view.*
import android.widget.TextView
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.lifecycle.ViewModelProvider
import java.time.Duration
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.*
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class RenderNoteTest {
    private fun find(v: View): TextView? {
        if (v is TextView && v.text.toString().contains("Second paragraph")) return v
        if (v is ViewGroup)
            for (i in 0 until v.childCount) find(v.getChildAt(i))?.let {
                return it
            }
        return null
    }

    @Test fun phoneNote() = exercise()

    @Test @Config(qualifiers = "w960dp-h720dp-land") fun tabletNote() = exercise()

    private fun exercise() {
        val controller = Robolectric.buildActivity(ComponentActivity::class.java).setup()
        try {
            val activity = controller.get()
            val vm = ViewModelProvider(activity)[ReaderModel::class.java]
            val id = "46626c1a-6035-41e8-8be5-a8b50fc12345"
            val target = Paper("lib:$id", "lib", "Test", notes = "Target")
            val cite = "[Chen](papertree://paper/$id)"
            val source =
                Paper(
                    "lib:source",
                    "lib",
                    "Notes",
                    notes =
                        "First $cite\n\n" +
                            ("Body line.\n\n".repeat(100)) +
                            "Second paragraph $cite",
                )
            val link = backlinksFor(listOf(source, target)).getValue(target.key).last()
            vm.showNote(source.key, link)
            activity.setContent { NoteTabs(vm, listOf(source, target).associateBy { it.key }) }
            Shadows.shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(650))
            val view = requireNotNull(find(activity.window.decorView))
            val text = view.text as Spanned
            val mark = text.getSpans(0, text.length, BackgroundColorSpan::class.java).single()
            assertTrue(
                text
                    .substring(text.getSpanStart(mark), text.getSpanEnd(mark))
                    .contains("Second paragraph")
            )
            val coords = IntArray(2)
            view.getLocationInWindow(coords)
            val y =
                coords[1] +
                    view.layout.getLineTop(view.layout.getLineForOffset(text.getSpanStart(mark)))
            assertTrue(
                "Paragraph y=$y, screen height=${activity.window.decorView.height}",
                y in 0 until activity.window.decorView.height,
            )
            text.citations().last().onClick(view)
            assertEquals(target.key, vm.previewKey)
            vm.showNote(target.key)
            Shadows.shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(300))
            assertEquals(2, vm.noteTabs.size)
            vm.closeNote()
            assertEquals(source.key, vm.noteTabs.single().key)
        } finally {
            controller.pause().stop().destroy()
        }
    }
}
