package io.github.x7qiu.papertree

import android.graphics.Matrix
import android.graphics.RectF
import com.tom_roush.pdfbox.io.MemoryUsageSetting
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDPage
import com.tom_roush.pdfbox.pdmodel.interactive.annotation.PDAnnotationTextMarkup
import com.tom_roush.pdfbox.text.PDFTextStripperByArea
import java.io.File

// Both search and the reader use the top-left origin of the rotated crop box.
internal fun PDPage.displayMatrix(): Matrix {
    val box = cropBox
    return Matrix().apply {
        setScale(1f, -1f)
        postTranslate(-box.lowerLeftX, box.upperRightY)
        postRotate(rotation.toFloat())
        when (rotation) {
            90 -> postTranslate(box.height, 0f)
            180 -> postTranslate(box.width, box.height)
            270 -> postTranslate(0f, box.width)
        }
    }
}

internal fun PDAnnotationTextMarkup.quads(): List<List<Float>> {
    val quads =
        quadPoints
            ?.toList()
            ?.chunked(8)
            ?.filter { it.size == 8 && it.all(Float::isFinite) }
            .orEmpty()
    if (quads.isNotEmpty()) return quads
    val r = rectangle ?: return emptyList()
    return listOf(
        listOf(
            r.lowerLeftX,
            r.upperRightY,
            r.upperRightX,
            r.upperRightY,
            r.lowerLeftX,
            r.lowerLeftY,
            r.upperRightX,
            r.lowerLeftY,
        )
    )
}

private fun Matrix.region(points: List<Float>): RectF {
    val coords = points.chunked(2)
    return RectF(
            coords.minOf { it[0] },
            coords.minOf { it[1] },
            coords.maxOf { it[0] },
            coords.maxOf { it[1] },
        )
        .apply {
            mapRect(this)
            inset(-0.5f, -0.5f)
        }
}

fun extractPages(
    file: File,
    key: String,
    permitted: () -> Boolean = { true },
): Pair<Int, List<Passage>> {
    val rows = mutableListOf<Passage>()
    val memory = MemoryUsageSetting.setupMixed(32L * 1024 * 1024).setTempDir(file.parentFile)
    PDDocument.load(file, memory).use { doc ->
        require(doc.numberOfPages > 0 && !doc.isEncrypted) { "This PDF is empty or locked." }
        doc.pages.forEachIndexed { i, page ->
            if (!permitted()) throw Paused()
            val stripper =
                PDFTextStripperByArea().apply {
                    sortByPosition = true
                    // Each highlighted glyph also belongs to the full-page search region.
                    suppressDuplicateOverlappingText = false
                    addRegion("page", RectF(-1f, -1f, Float.MAX_VALUE, Float.MAX_VALUE))
                }
            val boxes = mutableListOf<String>()
            val comments = mutableSetOf<String>()
            val transform = page.displayMatrix()
            for (annotation in page.annotations) {
                if (annotation.isHidden || annotation.isNoView) continue
                if (annotation is PDAnnotationTextMarkup) {
                    for (quad in annotation.quads()) {
                        val id = "mark${boxes.size}"
                        stripper.addRegion(id, transform.region(quad))
                        boxes += id
                    }
                }
                if (
                    annotation.subtype in
                        listOf("Text", "FreeText", "Highlight", "Underline", "StrikeOut")
                )
                    annotation.contents?.trim()?.takeIf { it.isNotEmpty() }?.let(comments::add)
            }
            stripper.extractRegions(page)
            val body = stripper.getTextForRegion("page").trim()
            if (body.isNotEmpty()) rows += Passage(key, i + 1, "PDF", body)
            val marks =
                (boxes.map { stripper.getTextForRegion(it).trim() } + comments)
                    .filter { it.isNotEmpty() }
                    .distinct()
                    .joinToString(" ")
            if (marks.isNotEmpty()) rows += Passage(key, i + 1, "Highlights", marks)
        }
        return doc.numberOfPages to rows
    }
}
