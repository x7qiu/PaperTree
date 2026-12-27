package io.github.x7qiu.papertree

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import org.junit.Assert.assertTrue
import org.junit.Test

class PaletteTest {
    private fun checkPair(ink: Color, fill: Color) {
        val a = ink.luminance()
        val b = fill.luminance()
        val ratio = (maxOf(a, b) + .05f) / (minOf(a, b) + .05f)
        assertTrue("Contrast ratio $ratio for $ink on $fill", ratio >= 4.5f)
    }

    @Test
    fun lightAndDarkLabelsStayReadable() {
        for (palette in listOf(light, dark)) {
            with(palette) {
                checkPair(onSurface, surface)
                checkPair(onSurfaceVariant, surface)
                checkPair(onSurfaceVariant, background)
                checkPair(onPrimaryContainer, primaryContainer)
                checkPair(secondary, primaryContainer)
                checkPair(secondary, surface)
                checkPair(onSecondary, secondary)
                checkPair(onPrimary, primary)
                checkPair(onTertiaryContainer, tertiaryContainer)
                checkPair(onSecondaryContainer, secondaryContainer)
                checkPair(primary, surfaceContainer)
            }
        }
        (lightTags + darkTags).forEach { checkPair(it.ink, it.fill) }
    }
}
