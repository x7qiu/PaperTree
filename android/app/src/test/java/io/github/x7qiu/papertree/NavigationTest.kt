package io.github.x7qiu.papertree

import org.junit.Assert.*
import org.junit.Test

class NavigationTest {
    private val root = "sample"

    private fun record(name: String, vararg ids: String) =
        Paper("$root:$name", root, name, collectionIds = ids.joinToString("\n"))

    @Test
    fun favouritesCountOnlyVisibleStarsAndSupportBothSpellings() {
        val starred = record("one", "a", "b").copy(favorite = true)
        val rows =
            listOf(
                starred,
                record("other").copy(favorite = false),
                record("unknown"),
                record("gone").copy(favorite = true, hidden = true),
            )
        val index =
            BrowseIndex.build(Catalog.from("{}"), rows) { _, _ -> error("unexpected lookup") }
        assertEquals(setOf(starred.key), index.byId.getValue(FAVORITES).members)
        for (query in listOf("Favourites", "favorites")) {
            assertEquals(FAVORITES, index.visible(emptySet(), query).single().id)
        }
    }

    @Test
    fun branchesAreDistinctByIdAndCountOnlyUniqueLivePapers() {
        val catalog =
            Catalog.from(
                """{"folders":[{"id":"p","name":"Parent"},
            {"id":"a","name":"Child","parent":"p"},{"id":"empty","name":"Empty"},
            {"id":"b","name":"Child","parent":"p"},{"id":"c","name":"Leaf","parent":"a"}],
            "colors":{"analysis":2},"tagNodes":{"analysis":{"name":"Analysis"},"dns":{"name":"DNS","parent":"analysis"}}}"""
            )
        val one = record("one", "a", "b", "p", "c").copy(tags = "DNS\nAnalysis")
        val two = record("two", "c").copy(tags = "DNS")
        val rows = listOf(one, two, record("gone", "a").copy(hidden = true), record("untagged"))
        val index = BrowseIndex.build(catalog, rows) { _, _ -> error("unexpected lookup") }
        assertEquals(setOf(one.key, two.key), index.byId.getValue("COLLECTIONS:p").members)
        assertEquals(setOf(one.key), index.byId.getValue("COLLECTIONS:b").members)
        assertEquals(0, index.byId.getValue("COLLECTIONS:empty").members.size)
        assertEquals(2, index.byId.getValue("COLLECTIONS:c").depth)
        assertEquals(2, index.byId.getValue("TAGS:analysis").members.size)
        assertEquals(2, index.byId.getValue("TAGS:dns").color)
        assertEquals(1, index.byId.getValue("untagged").members.size)
        assertEquals(3, index.byId.getValue("").members.size)
        assertEquals(
            listOf("Parent", "Empty"),
            index
                .visible(setOf("COLLECTIONS:p"), "")
                .filter { it.group == Group.COLLECTIONS }
                .map { it.name },
        )
        assertEquals(
            listOf("Parent", "Child", "Leaf"),
            index.visible(setOf("COLLECTIONS:p"), "Leaf").map { it.name },
        )
        val moved =
            Catalog.from("""{"folders":[{"id":"p","name":"Parent"},{"id":"c","name":"Leaf"}]}""")
        assertEquals(
            setOf(one.key),
            BrowseIndex.build(moved, rows) { _, _ -> emptySet() }
                .byId
                .getValue("COLLECTIONS:p")
                .members,
        )
    }

    @Test
    fun smartRulesMatchSavedYearVenueTagsAndTextScope() {
        val catalog =
            Catalog.from(
                """{"folders":[{"id":"s","name":"Smart","rule":{"query":"queue","searchScope":"pdf","tags":"DNS","from":"2024","venue":"NSDI"}}]}"""
            )
        val item = record("one").copy(tags = "DNS", displayVenue = "NSDI", year = "2025")
        val old = item.copy(key = "sample:old", year = "2017")
        val index =
            BrowseIndex.build(catalog, listOf(item, old)) { term, kinds ->
                assertEquals("\"queue*\"", term)
                assertEquals(listOf("PDF"), kinds)
                setOf(item.key, old.key)
            }
        assertEquals(setOf(item.key), index.byId.getValue("smart:s").members)
        assertEquals(Group.SMART, index.byId.getValue("smart:s").group)
    }

    @Test
    fun backlinksRespectParagraphBoundariesAndRoot() {
        val id = "46626c1a-6035-41e8-8be5-a8b50fc12345"
        val target = record(id)
        val cite = "[Chen, 2025](papertree://paper/${id.uppercase()})"
        val paper =
            record("source")
                .copy(
                    notes =
                        """
            # An **example**

            Soft line $cite
            repeated $cite.

            ## Evidence
            - Another $cite
            - Third $cite

            `$cite`

            ~~~markdown
            $cite
            ~~~

            !$cite
        """
                            .trimIndent()
                )
        val links = backlinksFor(listOf(paper, target)).getValue(target.key)
        assertEquals(listOf(0, 2, 3), links.map { it.occurrence })
        assertEquals(listOf("An example", "Evidence", "Evidence"), links.map { it.heading })
        assertEquals("Soft line Chen, 2025 repeated Chen, 2025.", links[0].excerpt)
        assertTrue(backlinksFor(listOf(paper.copy(hidden = true), target)).isEmpty())
        assertTrue(
            backlinksFor(listOf(paper, target.copy(key = "other:$id", root = "other"))).isEmpty()
        )
        assertTrue(backlinksFor(listOf(target.copy(notes = cite))).isEmpty())
        assertTrue(backlinksFor(listOf(paper.copy(notes = "Removed"), target)).isEmpty())
    }
}
