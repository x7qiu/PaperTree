@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package io.github.x7qiu.papertree

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.*
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.*
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.text.DateFormat
import java.util.Date

@Composable
fun PaperTree(
    vm: ReaderModel,
    checkUpdates: () -> Unit,
    fullRefresh: () -> Unit,
    connect: (Boolean) -> Unit,
) {
    val root by vm.rootId.collectAsStateWithLifecycle()
    val records by vm.papers.collectAsStateWithLifecycle()
    val papers = remember(records, root) { records.filter { it.root == root } }
    val saved by vm.downloads.collectAsStateWithLifecycle(emptyList())
    val recent by vm.recent.collectAsStateWithLifecycle(emptyList())
    val index by vm.browse.collectAsStateWithLifecycle()
    val useDark =
        when (vm.appearance) {
            Appearance.System -> isSystemInDarkTheme()
            Appearance.Light -> false
            Appearance.Dark -> true
        }
    val byKey = remember(papers) { papers.associateBy { it.key } }
    val downloads = remember(saved) { saved.associateBy { it.paperKey } }
    val progress = remember(recent) { recent.associateBy { it.paperKey } }
    MaterialTheme(colorScheme = if (useDark) dark else light) {
        UpdateDialog(vm.updater, checkUpdates)
        CompositionLocalProvider(LocalBrowse provides index) {
            key(root) {
                Surface(Modifier.fillMaxSize()) {
                    Column(Modifier.safeDrawingPadding().imePadding()) {
                        val batch = vm.batch
                        if (batch != null) BatchBanner(batch, vm::cancelDownloads)
                        else if (vm.busy.isNotEmpty() || vm.refreshLabel.isNotEmpty()) {
                            LinearProgressIndicator(Modifier.fillMaxWidth())
                            Text(
                                vm.busy.ifBlank { vm.refreshLabel },
                                Modifier.padding(horizontal = 16.dp, vertical = 4.dp),
                                maxLines = 1,
                                style = MaterialTheme.typography.labelMedium,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                        if (vm.message.isNotBlank()) {
                            Row(
                                Modifier.fillMaxWidth()
                                    .background(MaterialTheme.colorScheme.secondaryContainer)
                                    .padding(start = 16.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text(
                                    vm.message,
                                    Modifier.weight(1f).padding(vertical = 8.dp),
                                    color = MaterialTheme.colorScheme.onSecondaryContainer,
                                    style = MaterialTheme.typography.bodySmall,
                                )
                                if (vm.needsLogin)
                                    TextButton({ connect(root.isEmpty()) }) { Text("Reconnect") }
                                IconButton({ vm.message = "" }) {
                                    Icon(Icons.Outlined.Close, "Dismiss")
                                }
                            }
                        }
                        val reader = vm.open
                        val folders = vm.folder
                        Box(Modifier.fillMaxSize()) {
                            when {
                                reader != null ->
                                    key(reader.paper.key, reader.download.path) {
                                        PdfScreen(vm, reader)
                                    }
                                folders != null -> ChooseFolder(vm, folders)
                                root.isEmpty() -> Welcome(checkUpdates) { connect(true) }
                                else ->
                                    LibraryScreen(
                                        vm,
                                        papers,
                                        downloads,
                                        progress,
                                        index,
                                        checkUpdates,
                                        fullRefresh,
                                        connect,
                                    )
                            }
                            if (vm.noteTabs.isNotEmpty()) NoteTabs(vm, byKey)
                            val target = vm.previewKey
                            if (target != null)
                                CitationPreview(
                                    vm,
                                    byKey[target],
                                    downloads[target],
                                    progress[target],
                                )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun Welcome(checkUpdates: () -> Unit, connect: () -> Unit) {
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        Column(
            Modifier.widthIn(max = 460.dp).verticalScroll(rememberScrollState()).padding(30.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            Icon(
                Icons.Outlined.Forest,
                null,
                Modifier.size(56.dp),
                tint = MaterialTheme.colorScheme.primary,
            )
            Text(
                "PaperTree",
                style = MaterialTheme.typography.displaySmall,
                fontWeight = FontWeight.Bold,
            )
            Text("Read your library on the go.", style = MaterialTheme.typography.titleLarge)
            Text(
                "Choose the folder you use on your Mac. Search your notes offline and keep a copy of every paper you open."
            )
            Button(connect, Modifier.fillMaxWidth()) { Text("Connect Google Drive") }
            Text(
                "Google grants read access across Drive. PaperTree reads your selected library and checks PaperTree Updates only when asked. Reading progress stays on this device.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            TextButton(onClick = checkUpdates) { Text("Check for Updates") }
        }
    }
}

@Composable
private fun ChooseFolder(vm: ReaderModel, screen: FolderScreen) {
    fun up() {
        if (screen.path.size == 1) vm.folder = null else vm.browse(screen.path.dropLast(1))
    }
    BackHandler { up() }
    TopAppBar(
        title = { Text("Choose library") },
        navigationIcon = {
            IconButton(::up) { Icon(Icons.AutoMirrored.Outlined.ArrowBack, "Back") }
        },
        actions = { TextButton({ vm.folder = null }) { Text("Cancel") } },
    )
    Column(Modifier.fillMaxSize().padding(horizontal = 18.dp)) {
        Text(
            screen.path.joinToString("  /  ") { it.name },
            style = MaterialTheme.typography.titleMedium,
        )
        Text("Select the folder containing Papers.", Modifier.padding(vertical = 10.dp))
        LazyColumn(Modifier.weight(1f)) {
            items(screen.folders, key = { it.id }) { f ->
                ListItem(
                    headlineContent = { Text(f.name) },
                    leadingContent = { Icon(Icons.Outlined.Folder, null) },
                    modifier = Modifier.clickable(vm.busy.isEmpty()) { vm.browse(screen.path + f) },
                )
            }
            if (screen.folders.isEmpty())
                item { Text("No subfolders", Modifier.padding(vertical = 24.dp)) }
        }
        Button(
            vm::choose,
            Modifier.fillMaxWidth().padding(vertical = 12.dp),
            enabled = vm.busy.isBlank(),
        ) {
            Text("Use this folder")
        }
    }
}

@Composable
private fun LibraryScreen(
    vm: ReaderModel,
    papers: List<Paper>,
    saved: Map<String, Download>,
    recent: Map<String, Progress>,
    index: BrowseIndex,
    checkUpdates: () -> Unit,
    fullRefresh: () -> Unit,
    connect: (Boolean) -> Unit,
) {
    val facet = index.byId[vm.filter]
    LaunchedEffect(index, vm.filter, vm.refreshing) {
        if (index !== BrowseIndex.empty && !vm.refreshing && facet == null) vm.filter = ""
    }
    val query = vm.query
    val scope = vm.scope
    val matches by
        remember(query, scope) { vm.search(query, scope) }.collectAsStateWithLifecycle(emptyList())
    val hits = remember(matches) { matches.groupBy { it.paperKey } }
    val filtered =
        remember(papers, vm.tab, query, facet, hits, saved, recent) {
            val rows =
                papers.filter { p ->
                    (query.isBlank() || p.key in hits) &&
                        (facet == null || facet.id.isEmpty() || p.key in facet.members) &&
                        when (vm.tab) {
                            1 -> p.key in recent
                            2 -> p.key in saved
                            else -> true
                        }
                }
            if (vm.tab == 1) rows.sortedByDescending { recent[it.key]?.opened } else rows
        }
    var menu by remember { mutableStateOf(false) }
    var filters by rememberSaveable { mutableStateOf(false) }
    var appearanceDialog by rememberSaveable { mutableStateOf(false) }
    val listState = rememberLazyListState()
    LaunchedEffect(query, vm.tab, vm.filter, scope) { listState.scrollToItem(0) }
    val selected = papers.find { it.key == vm.selected }
    BackHandler(selected != null) { vm.selected = null }
    if (filters)
        BrowseSheet(index, vm.filter, onClose = { filters = false }) { id ->
            vm.filter = id
            vm.selected = null
            vm.tab = 0
            filters = false
        }
    if (appearanceDialog) AppearanceDialog(vm) { appearanceDialog = false }
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val wide = maxWidth >= 800.dp
        Row {
            if (wide || selected == null)
                Column(
                    (if (wide) Modifier.fillMaxHeight().width(365.dp) else Modifier.fillMaxSize())
                        .background(MaterialTheme.colorScheme.background)
                ) {
                    val colors = MaterialTheme.colorScheme
                    TopAppBar(
                        windowInsets = WindowInsets(0),
                        colors =
                            TopAppBarDefaults.topAppBarColors(
                                containerColor = Color(0xFF103E35),
                                titleContentColor = Color.White,
                                navigationIconContentColor = Color.White,
                                actionIconContentColor = Color.White,
                            ),
                        title = { Text("PaperTree", fontWeight = FontWeight.Bold, maxLines = 1) },
                        navigationIcon = {
                            IconButton({ filters = true }) {
                                Icon(Icons.Outlined.Menu, "Browse library")
                            }
                        },
                        actions = {
                            IconButton(
                                { connect(false) },
                                enabled = vm.busy.isEmpty() && !vm.refreshing,
                            ) {
                                if (vm.refreshing)
                                    CircularProgressIndicator(
                                        Modifier.size(20.dp),
                                        color = Color.White,
                                        strokeWidth = 2.dp,
                                    )
                                else Icon(Icons.Outlined.Refresh, "Check for library changes")
                            }
                            Box {
                                IconButton({ menu = true }) {
                                    Icon(Icons.Outlined.MoreVert, "Library settings")
                                }
                                DropdownMenu(menu, { menu = false }) {
                                    Text(
                                        "PaperTree · Read only",
                                        Modifier.padding(horizontal = 16.dp, vertical = 6.dp),
                                        style = MaterialTheme.typography.labelLarge,
                                        color = MaterialTheme.colorScheme.primary,
                                    )
                                    if (vm.lastSync > 0)
                                        Text(
                                            "Synced " +
                                                DateFormat.getDateTimeInstance(
                                                        DateFormat.SHORT,
                                                        DateFormat.SHORT,
                                                    )
                                                    .format(Date(vm.lastSync)),
                                            Modifier.padding(16.dp),
                                            style = MaterialTheme.typography.bodySmall,
                                        )
                                    DropdownMenuItem(
                                        { Text("Full Refresh") },
                                        {
                                            menu = false
                                            fullRefresh()
                                        },
                                        enabled = vm.busy.isEmpty() && !vm.refreshing,
                                        leadingIcon = { Icon(Icons.Outlined.Sync, null) },
                                    )
                                    DropdownMenuItem(
                                        { Text("Appearance · ${vm.appearance.name}") },
                                        {
                                            menu = false
                                            appearanceDialog = true
                                        },
                                    )
                                    DropdownMenuItem(
                                        { Text("Check for Updates") },
                                        {
                                            menu = false
                                            checkUpdates()
                                        },
                                        leadingIcon = { Icon(Icons.Outlined.SystemUpdate, null) },
                                    )
                                    DropdownMenuItem(
                                        { Text("Choose another library") },
                                        {
                                            menu = false
                                            connect(true)
                                        },
                                        enabled = !vm.refreshing && vm.busy.isEmpty(),
                                    )
                                    DropdownMenuItem(
                                        { Text("Reconnect Google Drive") },
                                        {
                                            menu = false
                                            connect(false)
                                        },
                                        enabled = !vm.refreshing && vm.busy.isEmpty(),
                                    )
                                }
                            }
                        },
                    )
                    Spacer(Modifier.height(12.dp))
                    OutlinedTextField(
                        query,
                        {
                            vm.query = it
                            vm.selected = null
                        },
                        Modifier.fillMaxWidth().padding(horizontal = 14.dp),
                        singleLine = true,
                        shape = RoundedCornerShape(16.dp),
                        colors =
                            OutlinedTextFieldDefaults.colors(
                                unfocusedContainerColor = colors.surface,
                                focusedContainerColor = colors.surface,
                                focusedBorderColor = colors.primary,
                            ),
                        placeholder = { Text("Search papers and notes", maxLines = 1) },
                        leadingIcon = { Icon(Icons.Outlined.Search, null) },
                        trailingIcon = {
                            if (query.isNotEmpty())
                                IconButton({ vm.query = "" }) {
                                    Icon(Icons.Outlined.Close, "Clear")
                                }
                            else
                                IconButton({ filters = true }) {
                                    Icon(Icons.Outlined.Tune, "Filter")
                                }
                        },
                    )
                    Row(
                        Modifier.horizontalScroll(rememberScrollState())
                            .padding(horizontal = 14.dp),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        FilterChip(
                            vm.filter.isNotEmpty(),
                            { filters = true },
                            {
                                Text(
                                    if (vm.filter.isEmpty()) "Collections & filters"
                                    else facet?.name ?: "Unavailable",
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.widthIn(max = 195.dp),
                                )
                            },
                            trailingIcon = { Icon(Icons.Outlined.ExpandMore, null) },
                        )
                        if (vm.filter.isNotEmpty()) TextButton({ vm.filter = "" }) { Text("Clear") }
                        if (query.isNotBlank() || scope.isNotEmpty()) {
                            listOf("", "Details", "Notes", "PDF", "Highlights").forEach { label ->
                                FilterChip(
                                    scope == label,
                                    { vm.scope = label },
                                    { Text(label.ifEmpty { "All" }) },
                                )
                            }
                        }
                    }
                    DownloadSummary(vm, papers, saved, filtered.size)
                    PullToRefreshBox(
                        vm.refreshing && vm.refreshLabel.isNotEmpty(),
                        { connect(false) },
                        Modifier.weight(1f),
                    ) {
                        LazyColumn(
                            Modifier.fillMaxSize(),
                            state = listState,
                            contentPadding =
                                PaddingValues(start = 10.dp, end = 10.dp, bottom = 12.dp),
                            verticalArrangement = Arrangement.spacedBy(7.dp),
                        ) {
                            if (filtered.isEmpty())
                                item {
                                    Text(
                                        when {
                                            papers.isEmpty() && vm.refreshing ->
                                                "Loading your library…"
                                            facet?.id == FAVORITES &&
                                                query.isBlank() &&
                                                vm.tab == 0 ->
                                                if (papers.any { it.favorite == null })
                                                    "Refresh your library to load favourites from your Mac."
                                                else
                                                    "Star a paper on your Mac and refresh to see it here."
                                            query.isNotBlank() || vm.filter.isNotBlank() ->
                                                "No matches. Try a different search or filter."
                                            vm.tab == 1 ->
                                                "Papers you open here will appear in Recents."
                                            vm.tab == 2 -> "Open a paper to keep it offline."
                                            else -> "No papers yet. Pull down to refresh."
                                        },
                                        Modifier.padding(24.dp),
                                    )
                                }
                            items(filtered, key = { it.key }) { p ->
                                val hit = hits[p.key]?.firstOrNull()
                                val active = p.key == selected?.key
                                val shape = RoundedCornerShape(14.dp)
                                Column(
                                    Modifier.fillMaxWidth()
                                        .background(
                                            if (active) colors.primaryContainer else colors.surface,
                                            shape,
                                        )
                                        .border(
                                            if (active) 2.dp else 1.dp,
                                            if (active) colors.primary else colors.outlineVariant,
                                            shape,
                                        )
                                        .clickable { vm.selected = p.key }
                                        .padding(horizontal = 14.dp, vertical = 12.dp),
                                    verticalArrangement = Arrangement.spacedBy(7.dp),
                                ) {
                                    Row(
                                        verticalAlignment = Alignment.Top,
                                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                                    ) {
                                        Text(
                                            p.title,
                                            Modifier.weight(1f),
                                            style = MaterialTheme.typography.titleMedium,
                                            color =
                                                if (active) colors.onPrimaryContainer
                                                else colors.onSurface,
                                            fontWeight = FontWeight.Bold,
                                        )
                                        if (p.favorite == true) FavouriteStar()
                                        if (p.notes.isNotBlank())
                                            Icon(
                                                Icons.Outlined.Description,
                                                "Has notes",
                                                Modifier.size(19.dp),
                                                tint = colors.tertiary,
                                            )
                                        if (p.key in saved)
                                            Icon(
                                                Icons.Outlined.OfflinePin,
                                                "Saved offline",
                                                Modifier.size(20.dp),
                                                tint = colors.secondary,
                                            )
                                    }
                                    val byline =
                                        listOf(p.authors.substringBefore(";"), p.year)
                                            .filter { it.isNotBlank() }
                                            .joinToString("  ·  ")
                                    if (byline.isNotBlank() || p.displayVenue.isNotBlank())
                                        Row(
                                            Modifier.fillMaxWidth(),
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                                        ) {
                                            if (byline.isNotBlank())
                                                Text(
                                                    byline,
                                                    Modifier.weight(1f),
                                                    maxLines = 2,
                                                    overflow = TextOverflow.Ellipsis,
                                                    style = MaterialTheme.typography.bodySmall,
                                                    color = colors.onSurfaceVariant,
                                                )
                                            if (p.displayVenue.isNotBlank())
                                                Text(
                                                    p.displayVenue,
                                                    Modifier.widthIn(
                                                        max =
                                                            if (byline.isBlank()) 280.dp else 138.dp
                                                    ),
                                                    maxLines = 2,
                                                    overflow = TextOverflow.Ellipsis,
                                                    style = MaterialTheme.typography.labelMedium,
                                                    fontWeight = FontWeight.Bold,
                                                    color = colors.secondary,
                                                )
                                        }
                                    if (p.tags.isNotBlank()) TagChips(p.tags)
                                    if (hit != null)
                                        Text(
                                            hit.kind +
                                                (if (hit.position > 0) " · p. ${hit.position}"
                                                else "") +
                                                "  " +
                                                hit.body,
                                            style = MaterialTheme.typography.bodySmall,
                                            maxLines = 2,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                }
                            }
                        }
                    }
                    NavigationBar(windowInsets = WindowInsets(0)) {
                        listOf("Library", "Recents", "Downloads").forEachIndexed { n, label ->
                            NavigationBarItem(
                                vm.tab == n,
                                {
                                    vm.tab = n
                                    vm.selected = null
                                },
                                icon = {
                                    Icon(
                                        listOf(
                                            Icons.Outlined.LocalLibrary,
                                            Icons.Outlined.History,
                                            Icons.Outlined.Download,
                                        )[n],
                                        null,
                                    )
                                },
                                colors =
                                    NavigationBarItemDefaults.colors(
                                        indicatorColor = colors.primary,
                                        selectedIconColor = colors.onPrimary,
                                        selectedTextColor = colors.primary,
                                        unselectedIconColor = colors.onSurfaceVariant,
                                        unselectedTextColor = colors.onSurfaceVariant,
                                    ),
                                label = { Text(label) },
                            )
                        }
                    }
                }
            if (wide) VerticalDivider()
            if (selected != null)
                key(selected.key) {
                    Details(
                        vm,
                        selected,
                        saved[selected.key],
                        recent[selected.key],
                        hits[selected.key].orEmpty(),
                        index.backlinks[selected.key].orEmpty(),
                        papers.associateBy { it.key },
                    )
                }
            else if (wide)
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    Text(
                        "Select a paper to read",
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
        }
    }
}

@Composable
private fun Details(
    vm: ReaderModel,
    p: Paper,
    d: Download?,
    progress: Progress?,
    hits: List<Hit>,
    links: List<Backlink>,
    papers: Map<String, Paper>,
) {
    var remove by remember { mutableStateOf(false) }

    if (remove)
        AlertDialog(
            onDismissRequest = { remove = false },
            title = { Text("Remove this download?") },
            text = {
                Text("The PDF will stay on Drive. Notes and reading progress stay on this device.")
            },
            confirmButton = {
                TextButton({
                    remove = false
                    vm.remove(p)
                }) {
                    Text("Remove download", color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = { TextButton({ remove = false }) { Text("Cancel") } },
        )
    Column(Modifier.fillMaxSize()) {
        TopAppBar(
            title = { Text("Paper details", fontWeight = FontWeight.Bold) },
            actions = { if (p.favorite == true) FavouriteStar(Modifier.padding(end = 16.dp)) },
            windowInsets = WindowInsets(0),
            colors =
                TopAppBarDefaults.topAppBarColors(
                    containerColor = MaterialTheme.colorScheme.surfaceContainer
                ),
            navigationIcon = {
                IconButton({ vm.selected = null }) {
                    Icon(Icons.AutoMirrored.Outlined.ArrowBack, "Back")
                }
            },
        )
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(20.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Text(
                p.title,
                style = MaterialTheme.typography.headlineSmall,
                fontWeight = FontWeight.Bold,
            )
            Text(
                listOf(p.authors, p.year).filter { it.isNotBlank() }.joinToString("  ·  "),
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            if (p.displayVenue.isNotBlank())
                Text(
                    p.displayVenue,
                    fontWeight = FontWeight.SemiBold,
                    color = MaterialTheme.colorScheme.secondary,
                )
            if (p.tags.isNotBlank()) TagChips(p.tags)
            if (p.pdfId.isNotEmpty() || d != null) {
                Button(
                    { if (d != null) vm.readSaved(p, d, progress?.page ?: 1) else vm.read(p) },
                    Modifier.fillMaxWidth(),
                    colors =
                        if (d == null)
                            ButtonDefaults.buttonColors(
                                containerColor = MaterialTheme.colorScheme.secondary,
                                contentColor = MaterialTheme.colorScheme.onSecondary,
                            )
                        else ButtonDefaults.buttonColors(),
                    enabled =
                        vm.busy.isBlank() ||
                            (d != null &&
                                vm.updatingKey != p.key &&
                                (vm.refreshing || vm.batch != null)),
                ) {
                    Text(
                        if (d == null) "Download and read"
                        else if (progress != null)
                            "Continue on page ${progress.page.coerceAtMost(d.count)}"
                        else "Read PDF"
                    )
                }
            } else Text(if (p.pdfName.isBlank()) "No PDF attached" else "PDF unavailable")
            if (p.notes.isNotBlank())
                FilledTonalButton(
                    { vm.showNote(p.key) },
                    Modifier.fillMaxWidth(),
                    colors =
                        ButtonDefaults.filledTonalButtonColors(
                            containerColor = MaterialTheme.colorScheme.tertiaryContainer,
                            contentColor = MaterialTheme.colorScheme.onTertiaryContainer,
                        ),
                ) {
                    Text("View notes")
                }
            if (d != null && p.pdfId.isNotEmpty() && d.version != p.version()) {
                TextButton({ vm.read(p, update = true) }, enabled = vm.busy.isBlank()) {
                    Text("Update available · Download now")
                }
            }
            BacklinkCards(vm, links, papers)
            val pages = hits.filter { it.position > 0 }.distinctBy { it.position }
            if (pages.isNotEmpty()) {
                Text("Matching pages", style = MaterialTheme.typography.titleMedium)
                Row(
                    Modifier.horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    pages.forEach { hit ->
                        AssistChip(
                            { vm.read(p, hit.position) },
                            { Text("p. ${hit.position}") },
                            enabled = vm.busy.isBlank(),
                        )
                    }
                }
            }
            listOf("Abstract" to p.summary, "Collections" to p.collections).forEach { (label, value)
                ->
                if (value.isNotBlank()) {
                    Text(
                        label,
                        style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.Bold,
                    )
                    Text(value.replace("\n", "  ·  "))
                }
            }
            if (d != null)
                TextButton({ remove = true }, enabled = vm.busy.isBlank()) {
                    Text("Remove download", color = MaterialTheme.colorScheme.error)
                }
        }
    }
}

@Composable
private fun FavouriteStar(modifier: Modifier = Modifier) {
    Icon(
        Icons.Filled.Star,
        "Favourite",
        modifier.size(20.dp),
        tint = MaterialTheme.colorScheme.tertiary,
    )
}
