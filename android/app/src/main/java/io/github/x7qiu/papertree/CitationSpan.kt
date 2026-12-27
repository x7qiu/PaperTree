package io.github.x7qiu.papertree

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.text.Spanned
import android.text.style.ReplacementSpan
import io.noties.markwon.core.spans.LinkSpan
import kotlin.math.ceil

internal class NoteBlock

internal fun Spanned.citations() =
    getSpans(0, length, LinkSpan::class.java)
        .filter { linkedID(it.link) != null }
        .sortedBy { getSpanStart(it) }

internal fun Spanned.paragraphFor(link: Backlink): IntRange? {
    val span =
        citations()
            .filter { linkedID(it.link) == link.target.substringAfter(':') }
            .getOrNull(link.occurrence) ?: return null
    val block =
        getSpans(getSpanStart(span), getSpanEnd(span), NoteBlock::class.java).firstOrNull()
            ?: return null
    return getSpanStart(block) until getSpanEnd(block)
}

// Keep Markwon's original clickable link and label for TalkBack and text selection.
internal class CitationPill(private val background: Int, private val ink: Int) : ReplacementSpan() {
    override fun getSize(
        paint: Paint,
        text: CharSequence,
        start: Int,
        end: Int,
        fm: Paint.FontMetricsInt?,
    ): Int {
        if (fm != null) paint.getFontMetricsInt(fm)
        return ceil(paint.measureText(text, start, end) + paint.textSize * .54f).toInt()
    }

    override fun draw(
        canvas: Canvas,
        text: CharSequence,
        start: Int,
        end: Int,
        x: Float,
        top: Int,
        y: Int,
        bottom: Int,
        paint: Paint,
    ) {
        val brush = Paint(paint)
        val radius = paint.textSize * .30f
        val width = getSize(paint, text, start, end, null)
        brush.color = background
        brush.isUnderlineText = false
        brush.style = Paint.Style.FILL
        canvas.drawRoundRect(
            RectF(x, y + paint.ascent(), x + width, y + paint.descent()),
            radius,
            radius,
            brush,
        )
        brush.color = ink
        canvas.drawText(text, start, end, x + paint.textSize * .27f, y.toFloat(), brush)
    }
}
