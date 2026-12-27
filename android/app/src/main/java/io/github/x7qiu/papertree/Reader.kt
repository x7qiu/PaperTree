@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package io.github.x7qiu.papertree

import android.graphics.Bitmap
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.text.Spannable
import android.text.Spanned
import android.text.style.BackgroundColorSpan
import android.widget.ScrollView
import android.widget.TextView
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.*
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.noties.markwon.*
import io.noties.markwon.ext.tables.TablePlugin
import io.noties.markwon.image.*
import io.noties.markwon.image.destination.ImageDestinationProcessor
import java.io.File
import kotlin.math.roundToInt
import kotlinx.coroutines.*
import org.commonmark.node.Heading
import org.commonmark.node.Paragraph

// Rewrite every image destination, including external URLs, to a strictly local scheme.
internal fun notePlugin(preview: (String) -> Unit) =
    object : AbstractMarkwonPlugin() {
        override fun configureSpansFactory(builder: MarkwonSpansFactory.Builder) {
            builder.appendFactory(Paragraph::class.java) { _, _ -> NoteBlock() }
            builder.appendFactory(Heading::class.java) { _, _ -> NoteBlock() }
        }

        override fun configureConfiguration(builder: MarkwonConfiguration.Builder) {
            builder.imageDestinationProcessor(
                object : ImageDestinationProcessor() {
                    override fun process(destination: String) =
                        if (destination.matches(Regex("Images/[A-Za-z0-9_-]+[.]png")))
                            "paper://local/$destination"
                        else "paper://local/unsupported"
                }
            )
            builder.linkResolver { view, link ->
                val uri = Uri.parse(link)
                val id = linkedID(link)
                if (id != null) preview(id)
                else if (uri.scheme == "https" || uri.scheme == "http")
                    runCatching {
                        view.context.startActivity(
                            android.content.Intent(android.content.Intent.ACTION_VIEW, uri)
                        )
                    }
            }
        }
    }

@Composable
fun Markdown(vm: ReaderModel, paper: Paper, jump: Backlink? = null) {
    val savedPosition = rememberSaveable(paper.key) { mutableIntStateOf(0) }
    val background = MaterialTheme.colorScheme.primaryContainer.toArgb()
    val flash = MaterialTheme.colorScheme.primary.copy(alpha = .23f).toArgb()
    val context = LocalContext.current
    val ink = MaterialTheme.colorScheme.onSurface.toArgb()
    val accent = MaterialTheme.colorScheme.primary.toArgb()
    val renderer =
        remember(paper.key, context) {
            Markwon.builder(context)
                .usePlugin(TablePlugin.create(context))
                .usePlugin(
                    ImagesPlugin.create { plugin ->
                        plugin.addSchemeHandler(
                            object : SchemeHandler() {
                                override fun supportedSchemes() = listOf("paper")

                                override fun handle(raw: String, uri: Uri): ImageItem {
                                    val name = requireNotNull(uri.lastPathSegment)
                                    require(name.matches(Regex("[a-zA-Z0-9_-]+[.]png")))
                                    return ImageItem.withDecodingNeeded(
                                        "image/png",
                                        File(File(vm.files, paper.key), name).inputStream(),
                                    )
                                }
                            }
                        )
                    }
                )
                .usePlugin(notePlugin { id -> vm.previewKey = paper.root + ":" + id })
                .build()
        }
    AndroidView(
        factory = {
            NoteScroller(it).apply {
                setOnScrollChangeListener { _, _, y, _, _ -> savedPosition.intValue = y }
            }
        },
        modifier = Modifier.fillMaxSize(),
        update = { scroller ->
            val text = scroller.note
            text.setTextColor(ink)
            text.setLinkTextColor(accent)
            val signature = Triple(paper.notes, background, jump)
            if (text.tag != signature) {
                renderer.setMarkdown(text, paper.notes)
                val body = text.text as? Spannable
                body?.citations()?.forEach { link ->
                    val start = body.getSpanStart(link)
                    val end = body.getSpanEnd(link)
                    // Very long custom labels must be able to wrap on phones.
                    val style =
                        if (end - start <= 24) CitationPill(background, accent)
                        else BackgroundColorSpan(background)
                    body.setSpan(style, start, end, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                }
                text.tag = signature
                scroller.positionAfterLayout(jump, flash, savedPosition.intValue)
            }
        },
    )
}

// Scroll only once the native text layout knows the real line heights. A
// Compose frame can arrive before a new AndroidView has been measured.
private class NoteScroller(context: android.content.Context) : ScrollView(context) {
    val note =
        TextView(context).apply {
            textSize = 18f
            setLineSpacing(0f, 1.2f)
            val gap = (18 * resources.displayMetrics.density).roundToInt()
            setPadding(gap, gap, gap, gap)
        }
    private var pending: (() -> Unit)? = null

    init {
        addView(note, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT))
    }

    fun positionAfterLayout(jump: Backlink?, flash: Int, saved: Int) {
        pending = {
            val body = note.text as? Spannable
            val range = jump?.let { body?.paragraphFor(it) }
            if (range == null || body == null) scrollTo(0, saved)
            else {
                val marker = BackgroundColorSpan(flash)
                body.setSpan(marker, range.first, range.last + 1, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                val y =
                    note.paddingTop +
                        note.layout.getLineTop(note.layout.getLineForOffset(range.first))
                scrollTo(0, (y - height / 4).coerceAtLeast(0))
                postDelayed({ body.removeSpan(marker) }, 2200)
            }
        }
        requestLayout()
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        super.onLayout(changed, l, t, r, b)
        if (note.layout == null || height == 0) return
        val action = pending
        pending = null
        action?.invoke()
    }
}

private class Pages(file: File) : AutoCloseable {
    private val renderer =
        PdfRenderer(ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY))
    private val annotations = PdfAnnotations(file)
    private var closed = false

    @Synchronized
    fun draw(index: Int, width: Int): Bitmap {
        check(!closed)
        return renderer.openPage(index).use { page ->
            val ratio = page.height.toDouble() / page.width
            val w = minOf(width, (kotlin.math.sqrt(5_000_000 / ratio)).toInt()).coerceAtLeast(1)
            Bitmap.createBitmap(
                    w,
                    (w * ratio).roundToInt().coerceAtLeast(1),
                    Bitmap.Config.ARGB_8888,
                )
                .also {
                    it.eraseColor(android.graphics.Color.WHITE)
                    page.render(it, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                    annotations.draw(index, it)
                }
        }
    }

    @Synchronized
    override fun close() {
        closed = true
        try {
            renderer.close()
        } finally {
            annotations.close()
        }
    }
}

@Composable
fun PdfScreen(vm: ReaderModel, book: OpenPaper) {
    val paper = book.paper
    var notes by rememberSaveable { mutableStateOf(false) }
    var zoom by rememberSaveable { mutableFloatStateOf(1f) }
    var chrome by rememberSaveable { mutableStateOf(true) }
    val state = rememberLazyListState(book.page - 1)
    var navigate by rememberSaveable { mutableStateOf(false) }
    val current by remember { derivedStateOf { state.firstVisibleItemIndex + 1 } }
    val scope = rememberCoroutineScope()
    if (navigate) {
        val highlights by
            remember(paper.key) { vm.highlights(paper.key) }
                .collectAsStateWithLifecycle(emptyList())
        PagePicker(current, book.download.count, highlights, { navigate = false }) { page ->
            navigate = false
            scope.launch { state.scrollToItem(page - 1) }
        }
    }
    val horizontal = rememberScrollState()
    var pages by remember { mutableStateOf<Pages?>(null) }
    var failed by remember { mutableStateOf(false) }
    var anchor by remember { mutableStateOf<Pair<Int, Float>?>(null) }
    LaunchedEffect(book) {
        withContext(Dispatchers.IO) {
            try {
                Pages(File(vm.files, book.download.path)).use {
                    pages = it
                    awaitCancellation()
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                failed = true
            }
        }
    }
    LaunchedEffect(state) {
        snapshotFlow { state.firstVisibleItemIndex }.collect { vm.rememberPage(paper.key, it + 1) }
    }
    fun toggleNotes() {
        val first = state.layoutInfo.visibleItemsInfo.firstOrNull()
        if (first != null)
            anchor = first.index to (-first.offset.toFloat() / first.size.coerceAtLeast(1))
        notes = !notes
        chrome = true
    }
    BackHandler { if (notes) toggleNotes() else vm.closeReader() }
    Column(Modifier.fillMaxSize()) {
        if (chrome)
            TopAppBar(
                navigationIcon = {
                    IconButton({ vm.closeReader() }) {
                        Icon(Icons.AutoMirrored.Outlined.ArrowBack, "Close PDF")
                    }
                },
                title = {
                    Text(
                        paper.title,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        style = MaterialTheme.typography.titleMedium,
                    )
                },
                actions = {
                    TextButton({ navigate = true }) { Text("$current / ${book.download.count}") }
                    if (paper.notes.isNotBlank())
                        IconButton(::toggleNotes) {
                            Icon(
                                if (notes) Icons.Outlined.Close else Icons.Outlined.Description,
                                if (notes) "Hide notes" else "Notes",
                            )
                        }
                    IconButton({
                        chrome = false
                        notes = false
                    }) {
                        Icon(Icons.Outlined.Fullscreen, "Full screen")
                    }
                },
            )
        BoxWithConstraints(Modifier.fillMaxSize()) {
            val side = maxWidth >= 700.dp
            val width = if (side && notes) maxWidth * 0.62f else maxWidth
            val density = LocalDensity.current
            val pixels = with(density) { (width * zoom).roundToPx().coerceIn(480, 2600) }
            LaunchedEffect(width, notes) {
                val (index, fraction) = anchor ?: return@LaunchedEffect
                withFrameNanos {}
                val page = state.layoutInfo.visibleItemsInfo.firstOrNull { it.index == index }
                if (page != null)
                    state.scrollToItem(index, (fraction * page.size).roundToInt().coerceAtLeast(0))
                anchor = null
            }
            Row(Modifier.fillMaxSize()) {
                Box(Modifier.width(width).fillMaxHeight().background(Color(0xFFDCDED9))) {
                    val renderer = pages
                    when {
                        failed ->
                            Text(
                                "Unable to display this PDF.",
                                Modifier.align(Alignment.Center),
                                color = Color.Black,
                            )
                        renderer == null ->
                            CircularProgressIndicator(Modifier.align(Alignment.Center))
                        else ->
                            Box(
                                Modifier.fillMaxSize()
                                    .pointerInput(Unit) {
                                        awaitEachGesture {
                                            awaitFirstDown(requireUnconsumed = false)
                                            do {
                                                val event = awaitPointerEvent()
                                                if (event.changes.count { it.pressed } >= 2) {
                                                    zoom =
                                                        (zoom * event.calculateZoom()).coerceIn(
                                                            1f,
                                                            4f,
                                                        )
                                                    event.changes.forEach { it.consume() }
                                                }
                                            } while (event.changes.any { it.pressed })
                                        }
                                    }
                                    .horizontalScroll(horizontal)
                            ) {
                                LazyColumn(
                                    Modifier.width(width * zoom).fillMaxHeight(),
                                    state = state,
                                    verticalArrangement = Arrangement.spacedBy(6.dp),
                                ) {
                                    items(book.download.count) { index ->
                                        var image by remember { mutableStateOf<Bitmap?>(null) }
                                        var error by remember { mutableStateOf(false) }
                                        LaunchedEffect(pixels, renderer) {
                                            if (image != null) delay(150)
                                            try {
                                                image =
                                                    withContext(Dispatchers.IO) {
                                                        renderer.draw(index, pixels)
                                                    }
                                            } catch (e: CancellationException) {
                                                throw e
                                            } catch (_: Exception) {
                                                error = true
                                            }
                                        }
                                        val current = image
                                        val ratio =
                                            if (current == null) 0.74f
                                            else current.width.toFloat() / current.height
                                        Box(
                                            Modifier.fillMaxWidth()
                                                .aspectRatio(ratio)
                                                .background(Color.White)
                                                .pointerInput(Unit) {
                                                    detectTapGestures(
                                                        onTap = { chrome = !chrome },
                                                        onDoubleTap = {
                                                            zoom = if (zoom > 1f) 1f else 2f
                                                        },
                                                    )
                                                },
                                            contentAlignment = Alignment.Center,
                                        ) {
                                            if (current != null)
                                                Image(
                                                    current.asImageBitmap(),
                                                    "Page ${index+1}",
                                                    Modifier.fillMaxSize(),
                                                    contentScale = ContentScale.FillBounds,
                                                )
                                            else if (error)
                                                Text(
                                                    "Could not display page ${index+1}",
                                                    color = Color.Black,
                                                )
                                            else CircularProgressIndicator()
                                        }
                                    }
                                }
                            }
                    }
                }
                if (side && notes) Markdown(vm, paper)
            }
            if (!side && notes) Surface(Modifier.fillMaxSize()) { Markdown(vm, paper) }
        }
    }
}
