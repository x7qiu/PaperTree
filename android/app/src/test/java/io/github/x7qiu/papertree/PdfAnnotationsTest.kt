package io.github.x7qiu.papertree

import android.graphics.Bitmap
import android.graphics.Color
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import java.io.File
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class PdfAnnotationsTest {
    private lateinit var file: File

    @Before
    fun prepare() {
        val app = RuntimeEnvironment.getApplication()
        PDFBoxResourceLoader.init(app)
        file = File(app.filesDir, "marks.pdf")
    }

    private fun blank(w: Int, h: Int) =
        Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).apply { eraseColor(Color.WHITE) }

    @Test
    fun croppedRotatedHighlightAtDoubleZoomPreservesTextAndFile() {
        // Center of mark at (100,645) is (80,55) in the 400 x 600 crop.
        for ((rotation, x, y) in
            listOf(
                Triple(0, 80, 55),
                Triple(90, 545, 80),
                Triple(180, 320, 545),
                Triple(270, 55, 320),
            )) {
            val bytes = samplePDF("Greenfield", "/CropBox [20 100 420 700] /Rotate $rotation")
            file.writeBytes(bytes)
            val image = if (rotation % 180 == 0) blank(800, 1200) else blank(1200, 800)
            image.setPixel(x * 2 + 2, y * 2, Color.BLACK)
            PdfAnnotations(file).use {
                it.draw(0, image)
                assertEquals(Color.WHITE, image.getPixel(x * 2, y * 2))
                it.draw(6, image)
            }
            val pixel = image.getPixel(x * 2, y * 2)
            assertEquals(255, Color.red(pixel))
            assertEquals(255, Color.green(pixel))
            assertTrue("rotation $rotation", Color.blue(pixel) < 160)
            assertEquals(Color.BLACK, image.getPixel(x * 2 + 2, y * 2))
            assertArrayEquals(bytes, file.readBytes())
        }
    }

    @Test
    fun multipleQuadsInkCommentsAndHiddenAnnotations() {
        file.writeBytes(
            samplePDF(
                "Sample",
                marks =
                    listOf(
                        "/Subtype /Highlight /C [0 1 0] /Rect [10 700 100 750] /QuadPoints [10 750 100 750 10 740 100 740 10 700 45 700 45 710 10 710]",
                        "/Subtype /Highlight /F 2 /Rect [10 670 100 680]",
                        "/Subtype /Text /Rect [120 700 140 720] /Contents (Important comment)",
                        "/Subtype /Text /F 32 /Rect [160 700 180 720] /Contents (Hidden comment)",
                        "/Subtype /Ink /C [1 0 0] /InkList [[10 620 100 620]] /BS << /W 3 >>",
                        "/Subtype /Underline /Rect [10 570 100 580]",
                        "/Subtype /StrikeOut /Rect [10 540 100 550]",
                    ),
            )
        )
        val image = blank(612, 792)
        PdfAnnotations(file).use { it.draw(6, image) }
        fun pixel(x: Int, y: Int) = image.getPixel(x, 792 - y)
        assertTrue(Color.red(pixel(20, 745)) < 160)
        assertEquals(255, Color.green(pixel(20, 705)))
        assertTrue(Color.red(pixel(20, 705)) < 160)
        assertEquals(Color.WHITE, pixel(20, 720))
        assertEquals(Color.WHITE, pixel(80, 705))
        assertEquals(Color.WHITE, pixel(20, 675))
        assertNotEquals(Color.WHITE, pixel(126, 714))
        assertEquals(Color.WHITE, pixel(166, 714))
        assertEquals(Color.RED, pixel(30, 620))
        assertNotEquals(Color.WHITE, pixel(30, 571))
        assertNotEquals(Color.WHITE, pixel(30, 545))
        val body = extractPages(file, "test").second.single { it.kind == "Highlights" }.body
        assertEquals("Important comment", body)
    }
}
