package io.github.x7qiu.papertree

import android.graphics.*
import androidx.core.graphics.ColorUtils
import com.tom_roush.pdfbox.io.MemoryUsageSetting
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.interactive.annotation.PDAnnotationMarkup
import com.tom_roush.pdfbox.pdmodel.interactive.annotation.PDAnnotationTextMarkup
import java.io.File
import kotlin.math.atan2

// Pages serializes calls on the reader's IO thread. Only inspect the visible pages,
// including PDFs downloaded before the annotation layer was added.
internal class PdfAnnotations(file: File) : AutoCloseable {
    private val document = lazy {
        try {
            PDDocument.load(
                file,
                MemoryUsageSetting.setupMixed(16L * 1024 * 1024).setTempDir(file.parentFile),
            )
        } catch (_: Exception) {
            null
        }
    }

    fun draw(index: Int, bitmap: Bitmap) {
        try {
            val page = document.value?.getPage(index) ?: return
            val marks = page.annotations.filterIsInstance<PDAnnotationMarkup>()
            if (marks.isEmpty()) return
            val box = page.cropBox
            val rotated = page.rotation == 90 || page.rotation == 270
            val canvas = Canvas(bitmap)
            canvas.scale(
                bitmap.width / (if (rotated) box.height else box.width),
                bitmap.height / (if (rotated) box.width else box.height),
            )
            canvas.concat(page.displayMatrix())
            for (mark in marks) {
                try {
                    if (!mark.isHidden && !mark.isNoView) canvas.drawMark(mark)
                } catch (_: Exception) {
                    // A damaged mark must not hide the others.
                }
            }
        } catch (_: Exception) {
            // Keep the platform-rendered page if PDFBox cannot read its annotations.
        }
    }

    override fun close() {
        if (document.isInitialized()) document.value?.close()
    }
}

private fun Canvas.drawMark(mark: PDAnnotationMarkup) {
    val opacity = mark.constantOpacity.coerceIn(0f, 1f)
    if (opacity == 0f) return
    val paint =
        Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = mark.color?.toRGB()?.or(Color.BLACK) ?: Color.rgb(255, 198, 49)
            alpha = (255 * opacity).toInt()
            strokeWidth = mark.borderStyle?.width ?: 1f
        }
    when {
        mark is PDAnnotationTextMarkup -> {
            if (mark.subtype == "Highlight") {
                // Multiply a light tint into the opaque page, preserving dark glyphs.
                paint.color =
                    ColorUtils.blendARGB(Color.WHITE, paint.color or Color.BLACK, opacity * 0.65f)
                paint.xfermode = PorterDuffXfermode(PorterDuff.Mode.MULTIPLY)
            }
            for (quad in mark.quads()) {
                val points = quad.chunked(2)
                val cx = points.sumOf { it[0].toDouble() }.toFloat() / 4
                val cy = points.sumOf { it[1].toDouble() }.toFloat() / 4
                // PDF writers use both perimeter order and two rows of endpoints.
                val ring = points.sortedBy { atan2(it[1] - cy, it[0] - cx) }
                if (mark.subtype == "Highlight") {
                    val path = Path()
                    path.moveTo(ring.first()[0], ring.first()[1])
                    for (p in ring.drop(1)) path.lineTo(p[0], p[1])
                    path.close()
                    drawPath(path, paint)
                } else {
                    val y = if (mark.subtype == "StrikeOut") cy else points.minOf { it[1] } + 1f
                    drawLine(points.minOf { it[0] }, y, points.maxOf { it[0] }, y, paint)
                }
            }
        }
        mark.subtype == "Ink" -> {
            paint.style = Paint.Style.STROKE
            paint.strokeJoin = Paint.Join.ROUND
            paint.strokeCap = Paint.Cap.ROUND
            for (stroke in mark.inkList.orEmpty()) {
                if (stroke.size < 4) continue
                val path = Path()
                path.moveTo(stroke[0], stroke[1])
                for (i in 2 until stroke.lastIndex step 2) path.lineTo(stroke[i], stroke[i + 1])
                drawPath(path, paint)
            }
        }
        mark.subtype == "Text" || mark.subtype == "FreeText" -> {
            // Keep text readable in the page picker instead of covering the paper.
            val r = mark.rectangle ?: return
            val x = r.lowerLeftX + 6
            val y = r.upperRightY - 6
            drawRoundRect(x - 6, y - 5, x + 6, y + 5, 2f, 2f, paint)
            paint.color = Color.DKGRAY
            drawLine(x - 4, y + 1, x + 4, y + 1, paint)
            drawLine(x - 4, y - 2, x + 1, y - 2, paint)
        }
    }
}
