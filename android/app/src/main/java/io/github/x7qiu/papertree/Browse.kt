package io.github.x7qiu.papertree

import java.text.Normalizer
import org.json.JSONObject

data class CollectionNode(
    val id: String,
    val name: String,
    val parent: String?,
    val rule: SmartRule? = null,
)

private val accents = Regex("\\p{M}+")

private fun String.folded() =
    Normalizer.normalize(trim().lowercase(), Normalizer.Form.NFD).replace(accents, "")

private fun String.entries() = lines().filter { it.isNotBlank() }

// Mac filters quote individual tags and venues that contain commas.
private fun String.choices(): List<String> {
    val result = mutableListOf<String>()
    val word = StringBuilder()
    var quoted = false
    var i = 0
    while (i < length) {
        val ch = this[i++]
        if (ch == '"') {
            if (quoted && getOrNull(i) == '"') {
                word.append(ch)
                i++
            } else quoted = !quoted
        } else if (!quoted && ch == ',') {
            result.add(word.toString())
            word.clear()
        } else word.append(ch)
    }
    return (result + word.toString()).map { it.folded() }.filter { it.isNotEmpty() }
}

data class SmartRule(
    val query: String,
    val scope: String,
    val tags: List<String>,
    val venues: List<String>,
    val from: Int?,
    val to: Int?,
) {
    companion object {
        fun from(json: JSONObject) =
            SmartRule(
                json.optString("query"),
                json.optString("searchScope"),
                json.optString("tags").choices(),
                json.optString("venue").choices(),
                json.optString("from").toIntOrNull(),
                json.optString("to").toIntOrNull(),
            )
    }

    fun matches(p: Paper): Boolean {
        val year = p.year.toIntOrNull() ?: -1
        return (from == null || year >= from) &&
            (to == null || year <= to) &&
            (venues.isEmpty() ||
                venues.any { it in p.venue.folded() || it in p.displayVenue.folded() }) &&
            p.tags.entries().map { it.folded() }.containsAll(tags)
    }

    // Evaluate saved terms against the Android index, independent of the current search.
    // PDF and highlight coverage is deliberately limited to indexed downloads.
    fun members(papers: List<Paper>, lookup: (String, List<String>) -> Set<String>): Set<String> {
        var rows = papers.filter(::matches)
        for (match in Regex("""(?:(\w+):)?(?:"([^"]+)"|(\S+))""").findAll(query)) {
            val field = match.groupValues[1].lowercase().ifBlank { scope }
            val phrase = match.groupValues[2]
            val term = phrase.ifBlank { match.groupValues[3] }
            val value = term.folded()
            val kinds =
                when (field) {
                    "pdf" -> listOf("PDF")
                    "notes" -> listOf("Notes", "Highlights")
                    "highlight",
                    "comment" -> listOf("Highlights")
                    "metadata" -> listOf("Details")
                    else -> listOf("Details", "Notes", "PDF", "Highlights")
                }
            val expression = if (phrase.isNotBlank()) "\"$phrase\"" else searchExpression(term)
            val select: ((Paper) -> String)? =
                when (field) {
                    "titles" -> { p -> p.title + " " + p.authors }
                    "title" -> { p -> p.title }
                    "author" -> { p -> p.authors }
                    "year" -> { p -> p.year }
                    "abstract" -> { p -> p.summary }
                    "tag" -> { p -> p.tags }
                    "venue" -> { p -> p.displayVenue + " " + p.venue }
                    else -> null
                }
            rows =
                if (select != null) rows.filter { value in select(it).folded() }
                else {
                    val hits = if (expression.isBlank()) emptySet() else lookup(expression, kinds)
                    rows.filter { it.key in hits }
                }
            if (rows.isEmpty()) break
        }
        return rows.mapTo(mutableSetOf()) { it.key }
    }
}

internal const val FAVORITES = "favorites"

enum class Group(val title: String) {
    LIBRARY("Library"),
    COLLECTIONS("Collections"),
    SMART("Smart Collections"),
    TAGS("Tags"),
    VENUES("Venues"),
    YEARS("Years"),
}

data class BrowseRow(
    val id: String,
    val name: String,
    val group: Group,
    val members: Set<String>,
    val depth: Int = 0,
    val parents: List<String> = emptyList(),
    val hasChildren: Boolean = false,
    val color: Int? = null,
)

class BrowseIndex(val rows: List<BrowseRow>, val backlinks: Map<String, List<Backlink>>) {
    val byId = rows.associateBy { it.id }

    fun tagSlot(name: String) =
        byId["TAGS:" + name.folded()]?.color ?: (name.toByteArray().sumOf { it.toInt() } and 255)

    fun visible(collapsed: Set<String>, query: String): List<BrowseRow> {
        if (query.isBlank()) return rows.filter { row -> row.parents.none { it in collapsed } }
        val show = mutableSetOf<String>()
        val term = query.folded()
        for (row in rows) if (
            term in row.name.folded() || (row.id == FAVORITES && term in FAVORITES)
        ) {
            show += row.id
            show += row.parents
        }
        return rows.filter { it.id in show }
    }

    companion object {
        val empty = BrowseIndex(emptyList(), emptyMap())

        fun build(
            catalog: Catalog,
            records: List<Paper>,
            lookup: (String, List<String>) -> Set<String>,
        ): BrowseIndex {
            val active = records.filterNot { it.hidden }
            val rows = mutableListOf<BrowseRow>()
            rows +=
                BrowseRow("", "All papers", Group.LIBRARY, active.mapTo(mutableSetOf()) { it.key })
            rows +=
                BrowseRow(
                    FAVORITES,
                    "Favourites",
                    Group.LIBRARY,
                    active.filter { it.favorite == true }.mapTo(mutableSetOf()) { it.key },
                )
            rows +=
                BrowseRow(
                    "untagged",
                    "Untagged",
                    Group.LIBRARY,
                    active.filter { it.tags.isBlank() }.mapTo(mutableSetOf()) { it.key },
                )
            fun tree(
                group: Group,
                nodes: List<CollectionNode>,
                assignments: (Paper) -> List<String>,
            ) {
                val index = nodes.associateBy { it.id }
                val children = nodes.groupBy { it.parent?.takeIf(index::containsKey) }
                val members = mutableMapOf<String, MutableSet<String>>()
                fun key(id: String) = "$group:$id"
                fun colorFor(node: CollectionNode): Int? {
                    if (group != Group.TAGS) return null
                    val seen = mutableSetOf<String>()
                    var current: CollectionNode? = node
                    var top = node.name
                    while (current != null && seen.add(current.id)) {
                        catalog.colors[current.id]?.let {
                            return it
                        }
                        top = current.name
                        current = current.parent?.let(index::get)
                    }
                    // Same wrapping UTF-8 sum as Catalog.colorSlot on macOS.
                    return top.toByteArray().sumOf { it.toInt() } and 255
                }
                for (paper in active) {
                    for (id in assignments(paper)) {
                        var node = index[id]
                        while (
                            node != null &&
                                members.getOrPut(node.id) { mutableSetOf() }.add(paper.key)
                        ) node = node.parent?.let(index::get)
                    }
                }
                val visited = mutableSetOf<String>()
                fun append(node: CollectionNode, path: List<String>) {
                    if (!visited.add(node.id)) return
                    val id = key(node.id)
                    val nested = children[node.id].orEmpty()
                    rows +=
                        BrowseRow(
                            id,
                            node.name,
                            group,
                            members[node.id].orEmpty(),
                            path.size,
                            path,
                            nested.isNotEmpty(),
                            colorFor(node),
                        )
                    for (child in nested) append(child, path + id)
                }
                children[null].orEmpty().forEach { append(it, emptyList()) }
                // Orphans and malformed cycles remain browsable without looping.
                nodes.forEach { append(it, emptyList()) }
            }
            if (catalog.tree.isEmpty()) {
                // A 1.0 install can still browse its cached names before its first 1.1 sync.
                val names = active.flatMap { it.collections.entries() }.distinct().sorted()
                tree(Group.COLLECTIONS, names.map { CollectionNode(it, it, null) }) {
                    it.collections.entries()
                }
            } else {
                tree(Group.COLLECTIONS, catalog.tree.filter { it.rule == null }) {
                    it.collectionIds.entries()
                }
                for (node in catalog.tree) node.rule?.let {
                    rows +=
                        BrowseRow(
                            "smart:" + node.id,
                            node.name,
                            Group.SMART,
                            it.members(active, lookup),
                        )
                }
            }
            val tagNames =
                (catalog.tagNames + active.flatMap { it.tags.entries() + it.ancestors.entries() })
                    .distinctBy { it.folded() }
                    .sortedBy { it.folded() }
            val parents = catalog.parents.mapKeys { it.key.folded() }
            tree(
                Group.TAGS,
                tagNames.map { CollectionNode(it.folded(), it, parents[it.folded()]?.folded()) },
            ) {
                (it.tags.entries() + it.ancestors.entries()).map { name -> name.folded() }
            }
            for ((venue, papers) in
                active.groupBy { it.displayVenue.trim().folded() }.toSortedMap()) {
                rows +=
                    BrowseRow(
                        "venue:$venue",
                        papers.first().displayVenue.trim().ifBlank { "No venue" },
                        Group.VENUES,
                        papers.mapTo(mutableSetOf()) { it.key },
                    )
            }
            for ((year, papers) in
                active.groupBy { it.year.ifBlank { "Unknown year" } }.toSortedMap(reverseOrder())) {
                rows +=
                    BrowseRow(
                        "year:$year",
                        year,
                        Group.YEARS,
                        papers.mapTo(mutableSetOf()) { it.key },
                    )
            }
            return BrowseIndex(rows, backlinksFor(active))
        }
    }
}
