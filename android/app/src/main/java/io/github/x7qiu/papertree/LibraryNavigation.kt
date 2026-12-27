@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package io.github.x7qiu.papertree

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.outlined.LabelOff
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp

@Composable
fun BrowseSheet(
    index: BrowseIndex,
    selected: String,
    onClose: () -> Unit,
    choose: (String) -> Unit,
) {
    var query by rememberSaveable { mutableStateOf("") }
    var collapsed by rememberSaveable { mutableStateOf(listOf<String>()) }
    val state = rememberLazyListState()
    val sections =
        remember(index, query, collapsed) {
            index.visible(collapsed.toSet(), query).groupBy { it.group }
        }
    LaunchedEffect(query) { state.scrollToItem(0) }
    ModalBottomSheet(
        onDismissRequest = onClose,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
    ) {
        Column(
            Modifier.fillMaxWidth().fillMaxHeight(.9f).imePadding().padding(horizontal = 16.dp)
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    "Browse library",
                    Modifier.weight(1f),
                    style = MaterialTheme.typography.headlineSmall,
                )
                IconButton(onClose) { Icon(Icons.Outlined.Close, "Close") }
            }
            OutlinedTextField(
                query,
                { query = it },
                Modifier.fillMaxWidth().padding(vertical = 8.dp),
                singleLine = true,
                shape = RoundedCornerShape(16.dp),
                leadingIcon = { Icon(Icons.Outlined.Search, null) },
                placeholder = {
                    Text(
                        "Find a collection, tag, venue or year",
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                },
            )
            LazyColumn(state = state, modifier = Modifier.weight(1f)) {
                if (sections.isEmpty())
                    item { Text("No matching filters", Modifier.padding(16.dp)) }
                for ((group, items) in sections) {
                    item(key = "group-" + group.name) {
                        Row(
                            Modifier.fillMaxWidth().padding(8.dp, 10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(
                                group.title,
                                Modifier.weight(1f),
                                color = MaterialTheme.colorScheme.primary,
                                style = MaterialTheme.typography.titleSmall,
                                fontWeight = FontWeight.Bold,
                            )
                            if (group == Group.LIBRARY)
                                Text("Papers", style = MaterialTheme.typography.labelMedium)
                        }
                        if (group == Group.SMART)
                            Text(
                                "Full-text matches cover downloaded PDFs.",
                                Modifier.padding(horizontal = 8.dp),
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                    }
                    items(items, key = { it.id }) { row ->
                        val active = row.id == selected
                        val hidden = row.id in collapsed && query.isBlank()
                        Row(
                            Modifier.fillMaxWidth()
                                .background(
                                    if (active) MaterialTheme.colorScheme.primaryContainer
                                    else androidx.compose.ui.graphics.Color.Transparent,
                                    RoundedCornerShape(12.dp),
                                )
                                .clickable { choose(row.id) }
                                .heightIn(min = 48.dp)
                                .padding(start = (row.depth.coerceAtMost(6) * 14).dp, end = 12.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            if (row.hasChildren && query.isBlank()) {
                                IconButton({
                                    collapsed =
                                        if (hidden) collapsed - row.id else collapsed + row.id
                                }) {
                                    Icon(
                                        if (hidden) Icons.AutoMirrored.Outlined.KeyboardArrowRight
                                        else Icons.Outlined.ExpandMore,
                                        (if (hidden) "Expand " else "Collapse ") + row.name,
                                    )
                                }
                            } else
                                Spacer(
                                    Modifier.width(
                                        if (group == Group.COLLECTIONS || group == Group.TAGS) 48.dp
                                        else 12.dp
                                    )
                                )
                            val icon =
                                when (group) {
                                    Group.COLLECTIONS ->
                                        if (row.hasChildren && !hidden) Icons.Outlined.FolderOpen
                                        else Icons.Outlined.Folder
                                    Group.SMART -> Icons.Outlined.AutoAwesomeMotion
                                    Group.TAGS -> Icons.Outlined.Sell
                                    Group.YEARS -> Icons.Outlined.CalendarMonth
                                    Group.VENUES -> Icons.Outlined.AccountBalance
                                    Group.LIBRARY ->
                                        when (row.id) {
                                            "" -> Icons.Outlined.LocalLibrary
                                            FAVORITES -> Icons.Filled.Star
                                            else -> Icons.AutoMirrored.Outlined.LabelOff
                                        }
                                }
                            if (row.color != null)
                                Box(Modifier.size(19.dp), contentAlignment = Alignment.Center) {
                                    Box(
                                        Modifier.size(12.dp)
                                            .background(
                                                tagTone(row.color).ink,
                                                androidx.compose.foundation.shape.CircleShape,
                                            )
                                    )
                                }
                            else
                                Icon(
                                    icon,
                                    null,
                                    Modifier.size(19.dp),
                                    tint =
                                        when (group) {
                                            Group.COLLECTIONS,
                                            Group.VENUES -> MaterialTheme.colorScheme.secondary
                                            Group.SMART,
                                            Group.YEARS -> MaterialTheme.colorScheme.tertiary
                                            Group.LIBRARY ->
                                                if (row.id == FAVORITES)
                                                    MaterialTheme.colorScheme.tertiary
                                                else MaterialTheme.colorScheme.primary
                                            Group.TAGS -> MaterialTheme.colorScheme.primary
                                        },
                                )
                            Text(
                                row.name,
                                Modifier.weight(1f).padding(10.dp, 6.dp),
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                            )
                            if (active) Icon(Icons.Outlined.Check, "Selected", Modifier.size(18.dp))
                            Text(
                                row.members.size.toString(),
                                Modifier.padding(start = 10.dp),
                                style = MaterialTheme.typography.labelLarge,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun AppearanceDialog(vm: ReaderModel, close: () -> Unit) {
    AlertDialog(
        onDismissRequest = close,
        title = { Text("Appearance") },
        text = {
            Column {
                for (value in Appearance.entries) Row(
                    Modifier.fillMaxWidth()
                        .clickable {
                            vm.chooseAppearance(value)
                            close()
                        }
                        .padding(vertical = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    RadioButton(vm.appearance == value, onClick = null)
                    Text(value.name, Modifier.padding(start = 12.dp))
                }
            }
        },
        confirmButton = { TextButton(close) { Text("Done") } },
    )
}

@Composable
fun BacklinkCards(vm: ReaderModel, links: List<Backlink>, papers: Map<String, Paper>) {
    if (links.isEmpty()) return
    HorizontalDivider()
    Text(
        "Referenced in Notes · ${links.size}",
        style = MaterialTheme.typography.titleMedium,
        fontWeight = FontWeight.SemiBold,
    )
    for ((source, mentions) in links.groupBy { it.source }) {
        val paper = papers[source] ?: continue
        Text(paper.title, style = MaterialTheme.typography.titleSmall)
        for ((i, link) in mentions.withIndex()) {
            Surface(
                onClick = { vm.showNote(source, link) },
                shape = RoundedCornerShape(14.dp),
                color = MaterialTheme.colorScheme.primaryContainer.copy(alpha = .55f),
            ) {
                Column(
                    Modifier.fillMaxWidth().padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            link.heading.ifBlank { "Mention ${i+1}" },
                            Modifier.weight(1f),
                            style = MaterialTheme.typography.labelLarge,
                            color = MaterialTheme.colorScheme.primary,
                        )
                        Icon(Icons.Outlined.NorthEast, "Go to paragraph", Modifier.size(17.dp))
                    }
                    Text(
                        link.excerpt,
                        style = MaterialTheme.typography.bodyMedium,
                        maxLines = 4,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
    }
}

@Composable
fun NoteTabs(vm: ReaderModel, papers: Map<String, Paper>) {
    val visit = vm.noteTabs.lastOrNull() ?: return
    val note = papers[visit.key]
    val holder = rememberSaveableStateHolder()
    val tabsScroll = rememberScrollState()
    LaunchedEffect(visit.key, tabsScroll.maxValue) {
        if (tabsScroll.maxValue != Int.MAX_VALUE) tabsScroll.scrollTo(tabsScroll.maxValue)
    }
    BackHandler { vm.closeNote() }
    Surface(Modifier.fillMaxSize()) {
        Column {
            TopAppBar(
                title = {
                    Text(
                        note?.title ?: "Note unavailable",
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                        style = MaterialTheme.typography.titleMedium,
                    )
                },
                navigationIcon = {
                    IconButton(vm::closeNote) {
                        Icon(Icons.AutoMirrored.Outlined.ArrowBack, "Back")
                    }
                },
                actions = {
                    Icon(
                        Icons.Outlined.Lock,
                        "Read only",
                        Modifier.padding(end = 16.dp).size(18.dp),
                    )
                },
            )
            if (vm.noteTabs.size > 1)
                Row(
                    Modifier.horizontalScroll(tabsScroll).padding(horizontal = 12.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    for (tab in vm.noteTabs) {
                        InputChip(
                            selected = visit.key == tab.key,
                            onClick = { vm.showNote(tab.key) },
                            label = {
                                Text(
                                    papers[tab.key]?.title ?: "Unavailable",
                                    Modifier.widthIn(max = 168.dp),
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            },
                            trailingIcon = {
                                IconButton(
                                    {
                                        vm.noteTabs.remove(tab)
                                        holder.removeState(tab.key)
                                    },
                                    Modifier.size(24.dp),
                                ) {
                                    Icon(Icons.Outlined.Close, "Close note", Modifier.size(16.dp))
                                }
                            },
                        )
                    }
                }
            HorizontalDivider()
            if (note != null)
                holder.SaveableStateProvider(note.key) { Markdown(vm, note, visit.jump) }
            else Text("This note is no longer in the library.", Modifier.padding(16.dp))
        }
    }
}

@Composable
fun CitationPreview(vm: ReaderModel, paper: Paper?, saved: Download?, progress: Progress?) {
    ModalBottomSheet(onDismissRequest = { vm.previewKey = null }) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(22.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            if (paper == null) Text("This reference is unavailable in this library.")
            else {
                Text(
                    listOf(paper.displayVenue, paper.year)
                        .filter { it.isNotBlank() }
                        .joinToString(" · "),
                    color = MaterialTheme.colorScheme.primary,
                )
                Text(
                    paper.title,
                    style = MaterialTheme.typography.headlineSmall,
                    fontWeight = FontWeight.Bold,
                )
                if (paper.authors.isNotBlank()) Text(paper.authors)
                if (paper.summary.isNotBlank())
                    Text(paper.summary, maxLines = 7, overflow = TextOverflow.Ellipsis)
                if (paper.tags.isNotBlank()) TagChips(paper.tags)
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    if (paper.pdfId.isNotEmpty() || saved != null)
                        Button(
                            { vm.showPDF(paper, saved, progress) },
                            enabled = vm.busy.isBlank(),
                        ) {
                            Text("Open PDF")
                        }
                    if (paper.notes.isNotBlank())
                        OutlinedButton({ vm.showNote(paper.key) }) { Text("Open notes") }
                }
            }
            TextButton({ vm.previewKey = null }) { Text("Close") }
        }
    }
}

@Composable
fun PagePicker(
    page: Int,
    count: Int,
    highlights: List<Hit>,
    dismiss: () -> Unit,
    jump: (Int) -> Unit,
) {
    var input by rememberSaveable { mutableStateOf(page.toString()) }
    val number = input.toIntOrNull()?.takeIf { it in 1..count }
    ModalBottomSheet(onDismissRequest = dismiss) {
        Column(
            Modifier.fillMaxWidth().imePadding().padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                OutlinedTextField(
                    input,
                    { value -> input = value.filter { it.isDigit() }.take(6) },
                    Modifier.weight(1f),
                    singleLine = true,
                    label = { Text("Page 1 to $count") },
                    keyboardOptions =
                        androidx.compose.foundation.text.KeyboardOptions(
                            keyboardType = androidx.compose.ui.text.input.KeyboardType.Number
                        ),
                )
                Button({ number?.let(jump) }, enabled = number != null) { Text("Go to page") }
            }
            Text("Highlights and comments by page", style = MaterialTheme.typography.titleMedium)
            if (highlights.isEmpty())
                Text(
                    "No indexed highlights or comments in this PDF.",
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            LazyColumn(Modifier.heightIn(max = 430.dp)) {
                items(highlights) { hit ->
                    ListItem(
                        headlineContent = { Text(hit.body) },
                        overlineContent = { Text("Page ${hit.position}") },
                        modifier = Modifier.clickable { jump(hit.position) },
                    )
                }
            }
        }
    }
}
