package io.github.x7qiu.papertree

import android.graphics.RectF
import com.tom_roush.pdfbox.io.MemoryUsageSetting
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDPage
import com.tom_roush.pdfbox.pdmodel.interactive.annotation.PDAnnotationTextMarkup
import com.tom_roush.pdfbox.text.PDFTextStripperByArea
import java.io.File

// Extract text and annotation geometry independently of the OS PDF API level.
// PDF coordinates start at the lower left. Text regions use the rotated top left.
internal fun PDPage.region(points: List<Float>): RectF {
    val box = cropBox
    val xy =
        points.chunked(2).map { (px, py) ->
            val x = px - box.lowerLeftX
            val y = py - box.lowerLeftY
            when (rotation) {
                90 -> y to x
                180 -> box.width - x to y
                270 -> box.height - y to box.width - x
                else -> x to box.height - y
            }
        }
    return RectF(
            xy.minOf { it.first },
            xy.minOf { it.second },
            xy.maxOf { it.first },
            xy.maxOf { it.second },
        )
        .apply { inset(-0.5f, -0.5f) }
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
            for (annotation in page.annotations) {
                if (annotation is PDAnnotationTextMarkup) {
                    val quads =
                        annotation.quadPoints
                            ?.toList()
                            ?.chunked(8)
                            ?.filter { it.size == 8 }
                            .orEmpty()
                    val areas =
                        if (quads.isNotEmpty()) quads
                        else {
                            val r = annotation.rectangle ?: continue
                            listOf(listOf(r.lowerLeftX, r.lowerLeftY, r.upperRightX, r.upperRightY))
                        }
                    for (quad in areas) {
                        val id = "mark${boxes.size}"
                        stripper.addRegion(id, page.region(quad))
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
