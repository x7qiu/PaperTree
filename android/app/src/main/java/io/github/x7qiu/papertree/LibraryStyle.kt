@file:OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)

package io.github.x7qiu.papertree

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.*
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp

internal val light =
    lightColorScheme(
        primary = Color(0xFF075C43),
        onPrimary = Color.White,
        primaryContainer = Color(0xFFCCEFDE),
        onPrimaryContainer = Color(0xFF073E30),
        secondary = Color(0xFF174FAD),
        onSecondary = Color.White,
        secondaryContainer = Color(0xFFDFEBFF),
        onSecondaryContainer = Color(0xFF103878),
        tertiary = Color(0xFF8E4100),
        onTertiary = Color.White,
        tertiaryContainer = Color(0xFFFFE8BE),
        onTertiaryContainer = Color(0xFF693200),
        background = Color(0xFFF3F4EF),
        surface = Color.White,
        surfaceContainerLowest = Color.White,
        surfaceContainerLow = Color(0xFFF5F6F2),
        surfaceContainer = Color(0xFFEEF1ED),
        surfaceContainerHigh = Color(0xFFE6EAE6),
        surfaceContainerHighest = Color(0xFFDEE4E2),
        surfaceVariant = Color(0xFFE7ECE9),
        onSurface = Color(0xFF122032),
        onBackground = Color(0xFF122032),
        onSurfaceVariant = Color(0xFF435365),
        outline = Color(0xFF657483),
        outlineVariant = Color(0xFFCBD4D7),
    )
internal val dark =
    darkColorScheme(
        primary = Color(0xFF71E9B6),
        onPrimary = Color(0xFF003C29),
        primaryContainer = Color(0xFF104D40),
        onPrimaryContainer = Color(0xFFD5FFEB),
        secondary = Color(0xFF9AC6FF),
        onSecondary = Color(0xFF082B58),
        secondaryContainer = Color(0xFF203F69),
        onSecondaryContainer = Color(0xFFDFEDFF),
        tertiary = Color(0xFFFFBE68),
        onTertiary = Color(0xFF462300),
        tertiaryContainer = Color(0xFF56360E),
        onTertiaryContainer = Color(0xFFFFE6BB),
        background = Color(0xFF0B1118),
        surface = Color(0xFF17212C),
        surfaceContainerLowest = Color(0xFF0C121B),
        surfaceContainerLow = Color(0xFF111B26),
        surfaceContainer = Color(0xFF1C2836),
        surfaceContainerHigh = Color(0xFF233244),
        surfaceContainerHighest = Color(0xFF2D3D50),
        surfaceVariant = Color(0xFF28394A),
        onSurface = Color(0xFFF6FAFF),
        onBackground = Color(0xFFF6FAFF),
        onSurfaceVariant = Color(0xFFCAD5E3),
        outline = Color(0xFF94A8C0),
        outlineVariant = Color(0xFF445569),
    )

// Keep the Mac palette's slot order. Each pair has a legible text color in both themes.
internal data class TagTone(val ink: Color, val fill: Color)

internal val lightTags =
    listOf(
        TagTone(Color(0xFF07543B), Color(0xFFD2F4E3)),
        TagTone(Color(0xFF462998), Color(0xFFECE5FF)),
        TagTone(Color(0xFF793D00), Color(0xFFFFE9BB)),
        TagTone(Color(0xFF962049), Color(0xFFFFE0EA)),
        TagTone(Color(0xFF104D97), Color(0xFFDDEEFF)),
        TagTone(Color(0xFF76266F), Color(0xFFF8E1F7)),
        TagTone(Color(0xFF03565A), Color(0xFFCBF1F4)),
        TagTone(Color(0xFF78331F), Color(0xFFFFE2D2)),
    )
internal val darkTags =
    listOf(
        TagTone(Color(0xFF82F2BC), Color(0xFF103F33)),
        TagTone(Color(0xFFD3C3FF), Color(0xFF392B63)),
        TagTone(Color(0xFFFFCE76), Color(0xFF513709)),
        TagTone(Color(0xFFFFB5CB), Color(0xFF5B2037)),
        TagTone(Color(0xFFACD6FF), Color(0xFF12375E)),
        TagTone(Color(0xFFF6BCF2), Color(0xFF49264D)),
        TagTone(Color(0xFF8CEEF0), Color(0xFF073D46)),
        TagTone(Color(0xFFFFBD9C), Color(0xFF512E23)),
    )
internal val LocalBrowse = compositionLocalOf { BrowseIndex.empty }

@Composable
internal fun tagTone(slot: Int): TagTone {
    val palette = if (MaterialTheme.colorScheme.surface.luminance() < 0.5f) darkTags else lightTags
    return palette[slot.coerceAtLeast(0) % palette.size]
}

@Composable
internal fun TagChips(tags: String) {
    val index = LocalBrowse.current
    FlowRow(
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalArrangement = Arrangement.spacedBy(5.dp),
    ) {
        for (tag in tags.lineSequence().filter { it.isNotBlank() }) {
            val tone = tagTone(index.tagSlot(tag))
            Text(
                tag,
                color = tone.ink,
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.SemiBold,
                modifier =
                    Modifier.background(tone.fill, RoundedCornerShape(7.dp))
                        .padding(horizontal = 8.dp, vertical = 3.dp),
            )
        }
    }
}

@Composable
internal fun DownloadSummary(
    vm: ReaderModel,
    papers: List<Paper>,
    saved: Map<String, Download>,
    shown: Int,
) {
    val colors = MaterialTheme.colorScheme
    val indexed = papers.count { it.key in saved }
    val files = papers.count { it.pdfId.isNotBlank() || it.key in saved }
    var confirm by rememberSaveable { mutableStateOf(false) }
    var wifiOnly by rememberSaveable { mutableStateOf(true) }
    Row(
        Modifier.fillMaxWidth().padding(start = 16.dp, end = 12.dp, bottom = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Column(Modifier.weight(1f)) {
            Text(
                if (shown == 1) "1 paper" else "$shown papers",
                style = MaterialTheme.typography.titleSmall,
                fontWeight = FontWeight.Bold,
            )
            Text(
                "$indexed of $files PDFs offline",
                style = MaterialTheme.typography.bodySmall,
                color = colors.onSurfaceVariant,
            )
        }
        FilledTonalButton(
            onClick = {
                wifiOnly = true
                confirm = true
            },
            enabled = vm.busy.isEmpty() && files > 0,
            contentPadding = PaddingValues(horizontal = 13.dp, vertical = 8.dp),
            colors =
                ButtonDefaults.filledTonalButtonColors(
                    containerColor = colors.secondary,
                    contentColor = colors.onSecondary,
                ),
        ) {
            Icon(Icons.Outlined.DownloadForOffline, null, Modifier.size(18.dp))
            Spacer(Modifier.width(6.dp))
            Text("Download All")
        }
    }
    if (confirm) {
        AlertDialog(
            onDismissRequest = { confirm = false },
            title = { Text("Download all PDFs?") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(
                        "Save missing PDFs from the entire library, including papers outside this view. Already saved PDFs are skipped."
                    )
                    Text(
                        "$indexed of $files already offline",
                        style = MaterialTheme.typography.titleSmall,
                        color = colors.secondary,
                    )
                    Row(
                        Modifier.fillMaxWidth()
                            .clickable { wifiOnly = !wifiOnly }
                            .heightIn(min = 48.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Checkbox(wifiOnly, null)
                        Text("Wi-Fi only", Modifier.padding(start = 10.dp))
                    }
                    if (!wifiOnly) Text("This may use mobile data.", color = colors.tertiary)
                }
            },
            confirmButton = {
                Button(
                    {
                        confirm = false
                        vm.downloadAll(wifiOnly)
                    },
                    enabled = vm.busy.isEmpty(),
                ) {
                    Text("Download All")
                }
            },
            dismissButton = { TextButton({ confirm = false }) { Text("Cancel") } },
        )
    }
}

@Composable
internal fun BatchBanner(status: BatchProgress, cancel: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    Surface(color = colors.secondaryContainer, contentColor = colors.onSecondaryContainer) {
        Column(Modifier.fillMaxWidth().padding(start = 16.dp, end = 10.dp, bottom = 10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(
                        "Downloading PDF ${status.completed+1} of ${status.total}",
                        style = MaterialTheme.typography.labelLarge,
                    )
                    Text(
                        status.title,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        style = MaterialTheme.typography.bodySmall,
                    )
                }
                TextButton(
                    cancel,
                    colors =
                        ButtonDefaults.textButtonColors(contentColor = colors.onSecondaryContainer),
                ) {
                    Text("Cancel")
                }
            }
            LinearProgressIndicator(
                progress = { status.completed.toFloat() / status.total },
                modifier = Modifier.fillMaxWidth(),
                color = colors.secondary,
                trackColor = colors.onSecondaryContainer.copy(alpha = .2f),
            )
        }
    }
}
